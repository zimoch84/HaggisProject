import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class WintergamesIntro extends StatefulWidget {
  const WintergamesIntro({
    super.key,
    this.nextScreen,
    this.onFinished,
    this.duration = const Duration(milliseconds: 2800),
    this.allowSkip = false,
    this.showOncePerSession = false,
  }) : assert(nextScreen == null || onFinished == null);

  final Widget? nextScreen;
  final VoidCallback? onFinished;
  final Duration duration;
  final bool allowSkip;
  final bool showOncePerSession;

  static bool _playedThisSession = false;

  @override
  State<WintergamesIntro> createState() => _WintergamesIntroState();
}

class _WintergamesIntroState extends State<WintergamesIntro>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _finished = false;

  Animation<double> _curve(double begin, double end, Curve curve) {
    return CurvedAnimation(
      parent: _controller,
      curve: Interval(begin, end, curve: curve),
    );
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _finish();
      });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.showOncePerSession && WintergamesIntro._playedThisSession) {
        _finish();
      } else {
        WintergamesIntro._playedThisSession = true;
        _controller.forward();
      }
    });
  }

  void _finish() {
    if (_finished || !mounted) return;
    _finished = true;
    _controller.stop();
    if (widget.onFinished case final callback?) {
      callback();
    } else if (widget.nextScreen case final screen?) {
      Navigator.of(context).pushReplacement(
        PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => screen,
          transitionDuration: const Duration(milliseconds: 450),
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
        ),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glow = _curve(0.00, 0.34, Curves.easeOut);
    final snow = _curve(0.08, 0.48, Curves.easeOutBack);
    final emblem = _curve(0.30, 0.62, Curves.easeOutBack);
    final controller = _curve(0.46, 0.70, Curves.easeOut);
    final wordmark = _curve(0.58, 0.86, Curves.easeOutCubic);
    final flash = TweenSequence<double>([
      TweenSequenceItem(tween: ConstantTween(0), weight: 69),
      TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 6),
      TweenSequenceItem(tween: Tween(begin: 1, end: 0), weight: 25),
    ]).animate(_controller);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.allowSkip ? _finish : null,
      child: Scaffold(
        backgroundColor: const Color(0xFF020D1B),
        body: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Stack(
              fit: StackFit.expand,
              children: [
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0, -0.15),
                      radius: 1.05,
                      colors: [Color(0xFF0A2848), Color(0xFF020D1B)],
                    ),
                  ),
                ),
                IgnorePointer(
                  child: CustomPaint(
                    painter: _IceParticlePainter(_controller.value),
                  ),
                ),
                Center(
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: SizedBox(
                      width: 720,
                      height: 720,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Opacity(
                            opacity: glow.value * .85,
                            child: Transform.scale(
                              scale: .7 + glow.value * .45,
                              child: SvgPicture.asset(
                                'assets/wintergames/glow.svg',
                              ),
                            ),
                          ),
                          Positioned(
                            width: 330,
                            height: 330,
                            top: 70,
                            child: Opacity(
                              opacity: snow.value.clamp(0.0, 1.0),
                              child: Transform.rotate(
                                angle: (1 - snow.value) * math.pi / 5,
                                child: Transform.scale(
                                  scale: .35 + snow.value * .65,
                                  child: SvgPicture.asset(
                                    'assets/wintergames/snowflake.svg',
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            width: 310,
                            top: 183 + (1 - emblem.value) * 34,
                            child: Opacity(
                              opacity: emblem.value.clamp(0.0, 1.0),
                              child: Transform.scale(
                                scale: .65 + emblem.value * .35,
                                child: SvgPicture.asset(
                                  'assets/wintergames/letter_w.svg',
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            width: 132,
                            top: 322,
                            child: Opacity(
                              opacity: controller.value,
                              child: Transform.scale(
                                scale: .45 + controller.value * .55,
                                child: SvgPicture.asset(
                                  'assets/wintergames/controller.svg',
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 32,
                            right: 32,
                            bottom: 90,
                            child: ClipRect(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                widthFactor: wordmark.value,
                                child: Opacity(
                                  opacity: wordmark.value,
                                  child: SvgPicture.asset(
                                    'assets/wintergames/wordmark.svg',
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: ColoredBox(
                    color: const Color(
                      0xFF9CEBFF,
                    ).withValues(alpha: flash.value * .25),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _IceParticlePainter extends CustomPainter {
  const _IceParticlePainter(this.progress);
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(103);
    final paint = Paint()..color = const Color(0xFF8DE6FF);
    for (var i = 0; i < 32; i++) {
      final phase = (progress * 1.35 + random.nextDouble()) % 1;
      final x = random.nextDouble() * size.width;
      final y = size.height * (1.1 - phase * 1.25);
      final radius = 1 + random.nextDouble() * 2.2;
      paint.color = const Color(
        0xFF8DE6FF,
      ).withValues(alpha: math.sin(phase * math.pi) * .55);
      canvas.drawCircle(Offset(x, y), radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _IceParticlePainter oldDelegate) =>
      oldDelegate.progress != progress;
}
