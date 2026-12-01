using System.Diagnostics;
using System.Text.Json;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;

var options = new Dictionary<string, string>();
for (var i = 0; i < args.Length; i++)
{
    if (!args[i].StartsWith("--") || i + 1 == args.Length) throw new ArgumentException("Use --repeat N --seed N --scenario NAME [--server URL] [--docker docker|sudo]");
    options[args[i][2..]] = args[++i];
}
var repeat = int.Parse(options.GetValueOrDefault("repeat", "1"));
var seed = int.Parse(options.GetValueOrDefault("seed", "123"));
if (repeat < 1) throw new ArgumentException("repeat must be positive");
var root = new DirectoryInfo(Directory.GetCurrentDirectory());
while (root != null && !File.Exists(Path.Combine(root.FullName, "haggis-platform/backend/HaggisShareProject.sln"))) root = root.Parent;
if (root == null) throw new InvalidOperationException("Run from inside HaggisProject");
var platform = Path.Combine(root.FullName, "haggis-platform");
var reportDir = Path.Combine(root.FullName, ".tmp", "multiplayer", DateTime.UtcNow.ToString("yyyyMMdd-HHmmss") + "-" + Guid.NewGuid().ToString("N")[..6]);
Directory.CreateDirectory(reportDir);
var container = "haggis-integration-" + Guid.NewGuid().ToString("N")[..12];
var image = container + ":test";
var docker = options.GetValueOrDefault("docker", "docker");
if (docker is not ("docker" or "sudo")) throw new ArgumentException("--docker must be docker or sudo");
var containerCreated = false;
var imageBuilt = false;
WebApplication? proxy = null;
var exit = 1;
string? failure = null;
using var overall = new CancellationTokenSource(TimeSpan.FromMinutes(30 + repeat * 5));
Console.CancelKeyPress += (_, e) => { e.Cancel = true; overall.Cancel(); };

async Task<string> Run(string executable, IEnumerable<string> arguments, string directory, string log, CancellationToken token, bool required = true)
{
    var start = new ProcessStartInfo(executable) { WorkingDirectory = directory, RedirectStandardOutput = true, RedirectStandardError = true };
    foreach (var argument in arguments) start.ArgumentList.Add(argument);
    using var process = Process.Start(start) ?? throw new InvalidOperationException("Failed to start " + executable);
    var stdout = process.StandardOutput.ReadToEndAsync();
    var stderr = process.StandardError.ReadToEndAsync();
    try { await process.WaitForExitAsync(token); }
    catch { if (!process.HasExited) process.Kill(entireProcessTree: true); await process.WaitForExitAsync(); throw; }
    finally { await File.WriteAllTextAsync(Path.Combine(reportDir, log), await stdout + await stderr); }
    if (required && process.ExitCode != 0) throw new InvalidOperationException($"{executable} exited {process.ExitCode}; see {log}");
    return await stdout;
}
Task<string> Docker(string[] arguments, string log, CancellationToken token, bool required = true) =>
    Run(docker, docker == "sudo" ? new[] { "-n", "docker" }.Concat(arguments) : arguments, platform, log, token, required);

try
{
    var server = options.GetValueOrDefault("server");
    if (server == null)
    {
        Console.WriteLine("Building isolated backend image...");
        await Docker(["info", "--format", "{{.ServerVersion}}"], "docker-info.log", overall.Token);
        await Docker(["build", "-f", "backend/tools/Haggis.Multiplayer.Integration/Dockerfile", "-t", image, "."], "docker-build.log", overall.Token);
        imageBuilt = true;
        // Mark before run: cleanup also handles a partially successful docker invocation.
        containerCreated = true;
        await Docker(["run", "-d", "--name", container, "-p", "127.0.0.1::8080", image], "docker-run.log", overall.Token);
        var port = (await Docker(["port", container, "8080/tcp"], "docker-port.log", overall.Token)).Trim().Split(':').Last();
        server = "http://127.0.0.1:" + port;
    }
    using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(2) };
    using (var ready = CancellationTokenSource.CreateLinkedTokenSource(overall.Token))
    {
        ready.CancelAfter(TimeSpan.FromSeconds(60));
        while (true)
        {
            ready.Token.ThrowIfCancellationRequested();
            try { using var result = await http.GetAsync(server + "/", ready.Token); if (result.IsSuccessStatusCode) break; }
            catch (HttpRequestException) { }
            catch (TaskCanceledException) when (!ready.IsCancellationRequested) { }
            await Task.Delay(250, ready.Token);
        }
    }
    var builder = WebApplication.CreateBuilder();
    builder.Logging.ClearProviders();
    builder.WebHost.UseUrls("http://127.0.0.1:0");
    proxy = builder.Build();
    var faults = new FaultProxy(new Uri(server), reportDir);
    proxy.UseWebSockets();
    proxy.Map("/ws/games/{gameId}", faults.Handle);
    proxy.MapPost("/control/{client}", faults.Control);
    proxy.MapGet("/control/{client}", faults.Status);
    await proxy.StartAsync(overall.Token);
    var address = proxy.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses.Single();
    Console.WriteLine($"Backend ready. Running Flutter integration scenarios (repeat={repeat}, seed={seed}).");
    await Run("flutter", ["test", "--no-pub", "test/integration/multiplayer_consistency_test.dart", "--reporter", "expanded",
        "--dart-define=INTEGRATION_URL=" + address, "--dart-define=IT_REPEAT=" + repeat,
        "--dart-define=IT_SEED=" + seed, "--dart-define=IT_SCENARIO=" + options.GetValueOrDefault("scenario", "all")],
        Path.Combine(platform, "client/Haggis.Flutter.UI"), "flutter.log", overall.Token);
    exit = 0;
}
catch (Exception error) { failure = error.ToString(); Console.Error.WriteLine(error.Message); }
finally
{
    // Cleanup does not inherit cancellation from a failed/aborted test.
    using var cleanup = new CancellationTokenSource(TimeSpan.FromSeconds(60));
    try { if (proxy != null) await proxy.StopAsync(cleanup.Token); }
    catch (Exception e) { failure += "\nProxy cleanup: " + e.Message; exit = 1; }
    if (proxy != null) await proxy.DisposeAsync();
    if (containerCreated)
    {
        try { await Docker(["logs", container], "backend.log", cleanup.Token, false); }
        catch (Exception e) { failure += "\nLogs: " + e.Message; }
        try { await Docker(["rm", "-f", container], "docker-cleanup.log", cleanup.Token); }
        catch (Exception e) { failure += "\nContainer cleanup: " + e.Message; exit = 1; }
    }
    if (imageBuilt)
    {
        try { await Docker(["image", "rm", image], "image-cleanup.log", cleanup.Token); }
        catch (Exception e) { failure += "\nImage cleanup: " + e.Message; exit = 1; }
    }
    await File.WriteAllTextAsync(Path.Combine(reportDir, "report.json"), JsonSerializer.Serialize(new {
        passed = exit == 0, seed, repeat, scenario = options.GetValueOrDefault("scenario", "all"), failure,
        reproduction = "dotnet run --project haggis-platform/backend/tools/Haggis.Multiplayer.Integration -- " +
            string.Join(" ", args.Select(a => "\"" + a.Replace("\"", "\\\"") + "\""))
    }, new JsonSerializerOptions { WriteIndented = true }));
    Console.WriteLine($"{(exit == 0 ? "PASS" : "FAIL")} — reports: {reportDir}");
}
return exit;
