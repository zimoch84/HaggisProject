using System.Net.WebSockets;
using Haggis.Infrastructure.Services.Application;
using Haggis.Infrastructure.Services.Engine;
using Haggis.Infrastructure.Services.Engine.Haggis;
using Haggis.Infrastructure.Services.Engine.Loop;
using Haggis.Infrastructure.Services.Interfaces;
using Haggis.Infrastructure.Services.Infrastructure;
using Haggis.Infrastructure.Services.Models;
using Haggis.Infrastructure.Services.WebSocketHandlers;
using Haggis.Domain.Model;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddSingleton<IAiMoveStrategy<RoundState, HaggisAction>, HaggisAiMoveStrategy>();
builder.Services.AddSingleton<IMoveRuleValidator<RoundState, HaggisAction, GameCommand>, HaggisMoveRuleValidator>();
builder.Services.AddSingleton<HaggisServerGameLoop>();
builder.Services.AddSingleton<IGameEngine, HaggisGameEngine>();
builder.Services.AddSingleton<IGameSessionStore, GameSessionStore>();
builder.Services.AddSingleton<IGameCommandAuditLogger, FileGameCommandAuditLogger>();
builder.Services.AddSingleton<IGameWebSocketAuditLogger, FileGameWebSocketAuditLogger>();
builder.Services.AddSingleton<IGameCommandApplicationService, GameCommandApplicationService>();
builder.Services.AddSingleton<GameWebSocketHandler>();
builder.Services.AddSingleton<IGameConnectionManager, GameConnectionManager>();
builder.Services.AddSingleton<IGameRoomStore, GameRoomStore>();
builder.Services.AddSingleton<IGlobalChatHistoryStore, InMemoryGlobalChatHistoryStore>();
builder.Services.AddSingleton<GlobalChatHub>();
builder.Services.AddSingleton<ChatWebSocketHandler>();
builder.Services.AddSingleton<IPlayerSocketRegistry, PlayerSocketRegistry>();

var app = builder.Build();

app.UseWebSockets(new WebSocketOptions
{
    KeepAliveInterval = TimeSpan.FromSeconds(30)
});

app.MapGet("/", () => "Haggis.Infrastructure is running.");

app.Map("/ws/version", async (HttpContext context) =>
{
    if (!context.WebSockets.IsWebSocketRequest)
    {
        context.Response.StatusCode = StatusCodes.Status400BadRequest;
        return;
    }

    using var socket = await context.WebSockets.AcceptWebSocketAsync();
    var version = typeof(Program).Assembly
        .GetCustomAttributes(typeof(System.Reflection.AssemblyInformationalVersionAttribute), false)
        .Cast<System.Reflection.AssemblyInformationalVersionAttribute>().Single().InformationalVersion;
    var bytes = System.Text.Json.JsonSerializer.SerializeToUtf8Bytes(new { version });
    await socket.SendAsync(bytes, WebSocketMessageType.Text, true, context.RequestAborted);
    await socket.CloseOutputAsync(WebSocketCloseStatus.NormalClosure, "Version sent", context.RequestAborted);
});

app.Map("/ws/global/chat", (HttpContext context, ChatWebSocketHandler handler) =>
    handler.HandleGlobalChatAsync(context));

app.Map("/ws/games/{gameId}", async (HttpContext context, GameWebSocketHandler hub, string gameId) =>
{
    if (!context.WebSockets.IsWebSocketRequest)
    {
        context.Response.StatusCode = StatusCodes.Status400BadRequest;
        await context.Response.WriteAsync("WebSocket connection expected.");
        return;
    }

    try
    {
        using var socket = await context.WebSockets.AcceptWebSocketAsync();
        await hub.HandleClientAsync(gameId, socket, context.RequestAborted);
    }
    catch (OperationCanceledException) when (context.RequestAborted.IsCancellationRequested)
    {
    }
    catch (ObjectDisposedException)
    {
    }
    catch (IOException)
    {
    }
});

app.Run();

public partial class Program;
