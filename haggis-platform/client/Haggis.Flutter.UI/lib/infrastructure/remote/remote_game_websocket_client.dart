import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../logging/app_logger.dart';
import '../../utils/ws_uri.dart';

class RemoteGameWebSocketClient {
  RemoteGameWebSocketClient({
    required this.serverBaseUrl,
    required this.gameId,
    WebSocketChannel Function(Uri)? connector,
    this.responseTimeout = const Duration(seconds: 5),
    this.reconnectDelay = const Duration(milliseconds: 500),
  }) : _connector = connector ?? WebSocketChannel.connect;

  final String serverBaseUrl;
  final String gameId;
  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();

  final WebSocketChannel Function(Uri) _connector;
  final Duration responseTimeout;
  final Duration reconnectDelay;
  WebSocketChannel? _channel;
  String? _playerId;
  bool _disposed = false;
  bool _recovering = false;
  int _generation = 0;
  int _retries = 0;
  Timer? _responseTimer;
  final Map<String, Map<String, Object?>> _pending = {};
  final String _sessionId = List.generate(
    16,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  int _sequence = 0;
  StreamSubscription<dynamic>? _subscription;

  Stream<Map<String, dynamic>> get messages => _messages.stream;

  Future<void> connect() async {
    if (_disposed) throw StateError('Client disposed');
    final generation = ++_generation;
    final uri = buildWsUri(serverBaseUrl, '/ws/games/$gameId');
    final channel = _connector(uri);
    _channel = channel;
    await channel.ready.timeout(responseTimeout);
    _subscription = channel.stream.listen(
      (dynamic event) {
        if (_disposed || generation != _generation) return;
        final message = jsonDecode(event as String) as Map<String, dynamic>;
        final command = message['command'];
        if (command is Map && command['commandId'] is String) {
          _pending.remove(command['commandId']);
          if (_pending.isEmpty) {
            _responseTimer?.cancel();
            _retries = 0;
          }
        }
        _messages.add(message);
      },
      onError: (Object error, StackTrace stack) {
        if (generation == _generation) unawaited(_recover());
      },
      onDone: () {
        if (generation == _generation) unawaited(_recover());
      },
    );
  }

  void _watchResponse() {
    _responseTimer?.cancel();
    if (_pending.isNotEmpty && !_disposed) {
      _responseTimer = Timer(responseTimeout, () => unawaited(_recover()));
    }
  }

  Future<void> _recover() async {
    if (_disposed || _recovering || _playerId == null) return;
    _recovering = true;
    _responseTimer?.cancel();
    try {
      while (!_disposed && _retries < 3) {
        _retries++;
        try {
          ++_generation;
          await _subscription?.cancel();
          unawaited(_channel?.sink.close());
          await Future<void>.delayed(reconnectDelay);
          if (_disposed) return;
          await connect();
          join(_playerId!);
          requestSnapshot(_playerId!);
          for (final command in _pending.values.toList()) {
            send(command);
          }
          _watchResponse();
          return;
        } catch (_) {
          // Bounded reconnect attempts. Pending commands keep their original IDs.
        }
      }
      if (!_disposed) {
        _messages.addError(
          StateError(
            'Connection recovery failed; reconnect to resume the game.',
          ),
        );
      }
    } finally {
      _recovering = false;
    }
  }

  Future<void> reconnect() async {
    _retries = 0;
    await _recover();
  }

  void join(String playerId) {
    _playerId = playerId;
    send({
      'operation': 'join',
      'payload': {'playerId': playerId},
    });
  }

  void requestSnapshot(String playerId) {
    send({
      'operation': 'snapshot',
      'payload': {'playerId': playerId},
    });
  }

  void createGame(
    String playerId,
    int playerCount, {
    int? seed,
    List<Map<String, Object?>>? players,
  }) {
    final createPayload = <String, Object?>{
      'playerCount': playerCount,
      'seed': seed,
    };
    if (players != null) {
      createPayload['players'] = players;
    }

    send({
      'operation': 'create',
      'payload': {'playerId': playerId, 'payload': createPayload},
    });
  }

  void sendPass(String playerId) {
    _sendCommand({
      'operation': 'command',
      'payload': {
        'command': {
          'type': 'Pass',
          'playerId': playerId,
          'payload': <String, Object?>{},
        },
      },
    });
  }

  void sendPlay(String playerId, String action) {
    _sendCommand({
      'operation': 'command',
      'payload': {
        'command': {
          'type': 'Play',
          'playerId': playerId,
          'payload': {'action': action},
        },
      },
    });
  }

  void _sendCommand(Map<String, Object?> payload) {
    final envelope = payload['payload'] as Map<String, Object?>;
    final command = envelope['command'] as Map<String, Object?>;
    final id = '$_sessionId-${++_sequence}';
    command['commandId'] = id;
    _pending[id] = payload;
    try {
      send(payload);
    } catch (_) {
      unawaited(_recover());
    }
    _watchResponse();
  }

  void send(Map<String, Object?> payload) {
    AppLogger.info('GameWs', 'Sending payload: ${jsonEncode(payload)}');
    _channel!.sink.add(jsonEncode(payload));
  }

  Future<void> dispose() async {
    _disposed = true;
    ++_generation;
    _responseTimer?.cancel();
    AppLogger.info('GameWs', 'Disposing websocket client for $gameId.');
    await _subscription?.cancel();
    await _channel?.sink.close();
    await _messages.close();
  }
}
