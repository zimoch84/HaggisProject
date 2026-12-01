using Haggis.Infrastructure.Services.Interfaces;
using Haggis.Infrastructure.Services.Models;

namespace Haggis.Infrastructure.Services.Infrastructure;

public sealed class GameSession : IGameSession
{
    private readonly object _gate = new();
    private readonly IGameEngine _engine;
    // Session-scoped: no eviction that could allow an old command to execute again.
    private readonly Dictionary<(string Player, string Id), (string Fingerprint, GameApplyResult? Result, string? Error)> _commands = new();

    public GameSession(string gameId, IGameEngine engine)
    {
        GameId = gameId;
        _engine = engine;
        CurrentState = _engine.CreateInitialState(gameId);
    }

    public string GameId { get; }

    public long OrderPointer { get; private set; }

    public GameStateSnapshot CurrentState { get; private set; }

    public GameApplyResult Apply(GameClientMessage message)
    {
        lock (_gate)
        {
            var command = message.Command;
            var key = (command.PlayerId, command.CommandId ?? "");
            var fingerprint = command.Type + "\n" + command.Payload.GetRawText();
            if (command.CommandId is not null)
            {
                if (string.IsNullOrWhiteSpace(command.CommandId) || command.CommandId.Length > 128)
                    throw new InvalidOperationException("commandId must contain 1–128 characters.");
                if (_commands.TryGetValue(key, out var previous))
                {
                    if (previous.Fingerprint != fingerprint)
                        throw new InvalidOperationException("commandId was already used with different content.");
                    if (previous.Error is not null) throw new InvalidOperationException(previous.Error);
                    return previous.Result! with { IsReplay = true };
                }
                if (_commands.Count >= 10000)
                    throw new InvalidOperationException("Session command limit reached.");
            }
            // A network client must not roll back a live game using an old snapshot.
            var baseState = command.Type.Equals("Play", StringComparison.OrdinalIgnoreCase) ||
                            command.Type.Equals("Pass", StringComparison.OrdinalIgnoreCase)
                ? CurrentState : message.State ?? CurrentState;
            try
            {
            var nextState = _engine.SimulateNext(GameId, baseState, message.Command);

            CurrentState = nextState;
            OrderPointer++;

            var result = new GameApplyResult(OrderPointer, nextState);
            if (command.CommandId is not null) _commands[key] = (fingerprint, result, null);
            return result;
            }
            catch (InvalidOperationException error)
            {
                if (command.CommandId is not null) _commands[key] = (fingerprint, null, error.Message);
                throw;
            }
        }
    }
}
