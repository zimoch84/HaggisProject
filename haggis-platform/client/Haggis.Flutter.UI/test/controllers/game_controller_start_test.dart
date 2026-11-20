import 'package:flutter_test/flutter_test.dart';
import 'package:haggis_flutter/controllers/game_controller.dart';
import 'package:haggis_flutter/models/lobby_models.dart';

void main() {
  GameController controller(String player, List<String> players) => GameController(
    serverBaseUrl: 'http://localhost',
    playerId: player,
    room: LobbyRoom(roomId: 'test', gameId: 'test', roomName: 'Test', players: players),
  );

  test('guest waits for host instead of offering a no-op StartGame', () {
    final game = controller('Zimoch2', ['Zimoch', 'Zimoch2']);
    addTearDown(game.dispose);
    expect(game.canStartGame, isFalse);
    expect(game.startGameLabel, 'Waiting for host');
    game.startGame(); // Must not attempt to send through an unconnected client.
  });

  test('host can start with two or three players', () {
    for (final players in [['Zimoch', 'Zimoch2'], ['Zimoch', 'Zimoch2', 'Third']]) {
      final game = controller('Zimoch', players);
      addTearDown(game.dispose);
      expect(game.canStartGame, isTrue);
      expect(game.startGameLabel, 'StartGame');
    }
  });

  test('host comparison matches case-insensitive backend', () {
    final game = controller('zimoch', ['Zimoch', 'Zimoch2']);
    addTearDown(game.dispose);
    expect(game.canStartGame, isTrue);
  });

  test('host alone waits for players', () {
    final game = controller('Zimoch', ['Zimoch']);
    addTearDown(game.dispose);
    expect(game.canStartGame, isFalse);
    expect(game.startGameLabel, 'Waiting for players');
  });
}
