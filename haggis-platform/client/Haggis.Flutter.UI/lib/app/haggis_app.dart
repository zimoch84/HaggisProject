import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../utils/ws_uri.dart';

import '../controllers/app_flow_controller.dart';
import '../models/lobby_models.dart';
import '../models/single_player_models.dart';
import '../view_models/app_flow_view_model.dart';
import '../view_models/connect_view_model.dart';
import '../pages/game_page.dart';
import '../pages/intro/wintergames_intro.dart';
import '../pages/haggis_name_menu_page.dart';
import '../pages/lobby_page.dart';
import '../pages/single_player_setup_page.dart';
import 'app_build_info.dart';
import 'app_settings.dart';
import 'player_preferences.dart';

class HaggisFlutterApp extends StatefulWidget {
  const HaggisFlutterApp({super.key, required this.appSettings});

  final AppSettings appSettings;

  @override
  State<HaggisFlutterApp> createState() => _HaggisFlutterAppState();
}

class _HaggisFlutterAppState extends State<HaggisFlutterApp> {
  bool _introFinished = false;

  AppSettings get appSettings => widget.appSettings;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'haggis',
      debugShowCheckedModeBanner: false,
      builder: (BuildContext context, Widget? child) {
        return Stack(
          children: [
            ?child,
            if (_introFinished)
              Positioned(
                right: 8,
                bottom: 8,
                child: _AppVersionBadges(appSettings: appSettings),
              ),
          ],
        );
      },
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFB54A2E),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF5EFE4),
        useMaterial3: true,
      ),
      home: Builder(
        builder: (context) => WintergamesIntro(
          onFinished: () {
            setState(() => _introFinished = true);
            Navigator.of(context).pushReplacement(
              PageRouteBuilder<void>(
                pageBuilder: (_, _, _) =>
                    HaggisHomePage(appSettings: appSettings),
                transitionDuration: const Duration(milliseconds: 450),
                transitionsBuilder: (_, animation, _, child) =>
                    FadeTransition(opacity: animation, child: child),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _AppVersionBadges extends StatefulWidget {
  const _AppVersionBadges({required this.appSettings});

  final AppSettings appSettings;

  @override
  State<_AppVersionBadges> createState() => _AppVersionBadgesState();
}

class _AppVersionBadgesState extends State<_AppVersionBadges> {
  String _backendLabel = 'backend-loading';
  Timer? _timer;
  WebSocketChannel? _channel;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshVersion());
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      unawaited(_refreshVersion());
    });
  }

  Future<void> _refreshVersion() async {
    if (_loading) return;
    _loading = true;
    var label = 'backend-unavailable';
    try {
      for (final baseUrl
          in widget.appSettings.resolveCandidateServerBaseUrls()) {
        if (!mounted) break;
        WebSocketChannel? channel;
        try {
          channel = WebSocketChannel.connect(
            buildWsUri(baseUrl, '/ws/version'),
          );
          _channel = channel;
          await channel.ready.timeout(const Duration(seconds: 5));
          final message = await channel.stream.first.timeout(
            const Duration(seconds: 5),
          );
          final data = jsonDecode(message as String) as Map<String, dynamic>;
          final version = data['version'];
          if (version is String &&
              RegExp(r'^backend-\d{8}-\d{3,}$').hasMatch(version)) {
            label = version;
            break;
          }
        } catch (_) {
          // Version lookup must never prevent local play or navigation.
        } finally {
          unawaited(channel?.sink.close());
          _channel = null;
        }
      }
      if (mounted) setState(() => _backendLabel = label);
    } finally {
      _loading = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_channel?.sink.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _AppBuildBadge(label: _backendLabel),
        const SizedBox(height: 4),
        _AppBuildBadge(label: AppBuildInfo.displayLabel),
      ],
    );
  }
}

class _AppBuildBadge extends StatelessWidget {
  const _AppBuildBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xCC162A2E),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0x6656B891)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    );
  }
}

class HaggisHomePage extends StatefulWidget {
  const HaggisHomePage({super.key, required this.appSettings});

  final AppSettings appSettings;

  @override
  State<HaggisHomePage> createState() => _HaggisHomePageState();
}

class _HaggisHomePageState extends State<HaggisHomePage> {
  late final AppFlowController _appFlowController;
  bool _bootstrapping = true;
  bool _connecting = false;
  String? _connectError;

  @override
  void initState() {
    super.initState();
    _appFlowController = AppFlowController(
      appSettings: widget.appSettings,
      playerPreferences: PlayerPreferences(),
    );
    _appFlowController.addListener(_refresh);
    _bootstrap();
  }

  @override
  void dispose() {
    _appFlowController.removeListener(_refresh);
    _appFlowController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_bootstrapping) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final flow = _appFlowController.viewModel;

    switch (flow.screen) {
      case AppScreen.connect:
        return HaggisNameMenuPage(
          viewModel: ConnectViewModel(
            playerId: flow.playerId,
            serverBaseUrl: flow.serverBaseUrl,
            isConnecting: _connecting,
            error: _connectError,
          ),
          onSinglePlayer: _openSinglePlayerFromNameMenu,
          onMultiplayer: _openMultiplayerFromNameMenu,
        );
      case AppScreen.modeSelect:
        return HaggisNameMenuPage(
          viewModel: ConnectViewModel(
            playerId: flow.playerId,
            serverBaseUrl: flow.serverBaseUrl,
            isConnecting: _connecting,
            error: _connectError,
          ),
          onSinglePlayer: _openSinglePlayerFromNameMenu,
          onMultiplayer: _openMultiplayerFromNameMenu,
        );
      case AppScreen.singlePlayerSetup:
        return SinglePlayerSetupPage(
          playerId: flow.playerId,
          onStart: _openSinglePlayerGame,
          onBack: _appFlowController.backToModeSelect,
        );
      case AppScreen.lobby:
        final controller = _appFlowController.lobbyController;
        if (controller == null) {
          return const SizedBox.shrink();
        }
        return LobbyPage(
          controller: controller,
          onJoinRoom: _openGame,
          onDisconnect: _appFlowController.disconnectLobby,
        );
      case AppScreen.game:
        final controller = _appFlowController.gameController;
        if (controller == null) {
          return const SizedBox.shrink();
        }
        return GamePage(
          controller: controller,
          onLeave: _appFlowController.leaveGame,
        );
    }
  }

  Future<void> _enterModeSelect(String playerId) async {
    setState(() {
      _connecting = true;
      _connectError = null;
    });

    try {
      _appFlowController.updatePlayerId(playerId);
      await _appFlowController.enterModeSelect();
    } catch (error) {
      setState(() {
        _connectError = error.toString();
      });
      rethrow;
    } finally {
      if (mounted) {
        setState(() {
          _connecting = false;
        });
      }
    }
  }

  Future<void> _openSinglePlayerFromNameMenu(String playerId) async {
    await _enterModeSelect(playerId);
    _appFlowController.openSinglePlayerSetup();
  }

  Future<void> _openMultiplayerFromNameMenu(String playerId) async {
    await _enterModeSelect(playerId);
    await _appFlowController.connectToLobby();
  }

  Future<void> _bootstrap() async {
    setState(() {
      _bootstrapping = true;
      _connectError = null;
    });

    try {
      await _appFlowController.tryRestoreSession();
    } catch (error) {
      setState(() {
        _connectError = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _bootstrapping = false;
        });
      }
    }
  }

  Future<void> _openGame(LobbyRoom room) async {
    await _appFlowController.openGame(room);
  }

  Future<void> _openSinglePlayerGame(
    List<SinglePlayerAiConfig> aiPlayers,
  ) async {
    await _appFlowController.openSinglePlayerGame(aiPlayers);
  }

  void _refresh() {
    if (mounted) {
      setState(() {});
    }
  }
}
