using System.Collections.Concurrent;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;

sealed class FaultProxy(Uri target, string reportDir)
{
    private readonly ConcurrentDictionary<string, Link> _links = new();
    private readonly ConcurrentDictionary<string, int> _hits = new();
    private readonly object _traceGate = new();

    private void Trace(string client, string direction, string text)
    {
        lock (_traceGate)
            File.AppendAllText(Path.Combine(reportDir, "wire.jsonl"), JsonSerializer.Serialize(new { at = DateTime.UtcNow, client, direction, text }) + "\n");
    }

    public async Task Handle(HttpContext context)
    {
        if (!context.WebSockets.IsWebSocketRequest) { context.Response.StatusCode = 400; return; }
        var client = context.Request.Query["client"].ToString();
        if (string.IsNullOrEmpty(client)) { context.Response.StatusCode = 400; return; }
        using var downstream = await context.WebSockets.AcceptWebSocketAsync();
        using var upstream = new ClientWebSocket();
        var uri = new UriBuilder(target) { Scheme = target.Scheme == "https" ? "wss" : "ws", Path = context.Request.Path, Query = "" }.Uri;
        await upstream.ConnectAsync(uri, context.RequestAborted);
        var link = new Link(downstream, upstream);
        _links[client] = link;
        Trace(client, "connect", uri.ToString());
        using var stop = CancellationTokenSource.CreateLinkedTokenSource(context.RequestAborted);
        var input = Pump(client, link, downstream, upstream, true, stop.Token);
        var output = Pump(client, link, upstream, downstream, false, stop.Token);
        try { await Task.WhenAny(input, output); }
        finally
        {
            stop.Cancel(); upstream.Abort(); downstream.Abort();
            try { await Task.WhenAll(input, output); }
            catch (Exception e) when (e is WebSocketException or OperationCanceledException or IOException or ObjectDisposedException) { }
            Trace(client, "disconnect", "closed");
        }
    }

    public async Task Control(HttpContext context)
    {
        var client = context.Request.RouteValues["client"]!.ToString()!;
        if (!_links.TryGetValue(client, out var link)) { context.Response.StatusCode = 404; return; }
        using var body = await JsonDocument.ParseAsync(context.Request.Body);
        var rule = body.RootElement.GetProperty("rule").GetString()!;
        if (rule == "abort") { link.Downstream.Abort(); link.Upstream.Abort(); Hit(client, rule); }
        else if (rule == "close")
        {
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(2));
            await link.Downstream.CloseOutputAsync(WebSocketCloseStatus.NormalClosure, "test close", timeout.Token);
            Hit(client, rule);
        }
        else if (rule == "release")
        {
            List<string> held;
            lock (link) { link.Rule = ""; held = [..link.Held]; link.Held.Clear(); }
            foreach (var frame in held) await Send(link, link.Downstream, frame, context.RequestAborted);
        }
        else if (rule is "drop-before-command" or "drop-after-command" or "duplicate-command" or "duplicate-state" or "stale-state" or "hold")
        {
            lock (link) link.Rule = rule;
        }
        else { context.Response.StatusCode = 400; return; }
        await context.Response.WriteAsJsonAsync(new { ok = true });
    }

    public Task Status(HttpContext context)
    {
        var client = context.Request.RouteValues["client"]!.ToString()!;
        return context.Response.WriteAsJsonAsync(new { hits = _hits.GetValueOrDefault(client), connected = _links.ContainsKey(client) });
    }

    private void Hit(string client, string rule)
    {
        _hits.AddOrUpdate(client, 1, (_, n) => n + 1);
        Trace(client, "fault", rule);
    }

    private async Task Pump(string client, Link link, WebSocket source, WebSocket destination, bool inbound, CancellationToken token)
    {
        while (!token.IsCancellationRequested)
        {
            var text = await Receive(source, token);
            if (text == null) return;
            Trace(client, inbound ? "client->server" : "server->client", text);
            using var json = JsonDocument.Parse(text);
            var isCommand = inbound && json.RootElement.TryGetProperty("operation", out var op) && op.GetString() == "command";
            var isState = !inbound && json.RootElement.TryGetProperty("type", out var type) && type.GetString() == "CommandApplied";
            var response = isState && json.RootElement.TryGetProperty("messageKind", out var kind) && kind.GetString() == "response";
            string rule;
            string? previous;
            lock (link)
            {
                rule = link.Rule;
                previous = link.LastState;
                if (isState) link.LastState = text;
                if ((isCommand && rule is "drop-before-command" or "duplicate-command") ||
                    (response && rule == "drop-after-command") ||
                    (isState && rule is "duplicate-state" or "stale-state")) link.Rule = "";
            }
            if ((isCommand && rule == "drop-before-command") || (response && rule == "drop-after-command"))
            {
                Hit(client, rule);
                link.Downstream.Abort(); link.Upstream.Abort(); return;
            }
            if (!inbound && rule == "hold")
            {
                lock (link) link.Held.Add(text);
                Hit(client, rule); continue;
            }
            await Send(link, destination, text, token);
            if ((isCommand && rule == "duplicate-command") || (isState && rule == "duplicate-state"))
            {
                Hit(client, rule); await Send(link, destination, text, token);
            }
            if (isState && rule == "stale-state" && previous != null)
            {
                Hit(client, rule); await Send(link, destination, previous, token);
            }
        }
    }

    private static async Task Send(Link link, WebSocket socket, string text, CancellationToken token)
    {
        var gate = ReferenceEquals(socket, link.Downstream) ? link.DownGate : link.UpGate;
        await gate.WaitAsync(token);
        try { await socket.SendAsync(Encoding.UTF8.GetBytes(text), WebSocketMessageType.Text, true, token); }
        finally { gate.Release(); }
    }

    private static async Task<string?> Receive(WebSocket socket, CancellationToken token)
    {
        var buffer = new byte[16384];
        using var message = new MemoryStream();
        WebSocketReceiveResult frame;
        do
        {
            frame = await socket.ReceiveAsync(new ArraySegment<byte>(buffer), token);
            if (frame.MessageType == WebSocketMessageType.Close) return null;
            message.Write(buffer, 0, frame.Count);
            if (message.Length > 8 * 1024 * 1024) throw new IOException("Test frame limit exceeded");
        } while (!frame.EndOfMessage);
        return Encoding.UTF8.GetString(message.ToArray());
    }

    private sealed class Link(WebSocket downstream, WebSocket upstream)
    {
        public WebSocket Downstream { get; } = downstream;
        public WebSocket Upstream { get; } = upstream;
        public SemaphoreSlim DownGate { get; } = new(1);
        public SemaphoreSlim UpGate { get; } = new(1);
        public string Rule { get; set; } = "";
        public string? LastState { get; set; }
        public List<string> Held { get; } = [];
    }
}
