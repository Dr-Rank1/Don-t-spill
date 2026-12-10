import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../game/player_progress.dart';
import '../game/player_settings.dart';
import '../render/glass_painter.dart';
import '../render/liquid_title_painter.dart';
import '../sim/liquid_spec.dart';
import '../sim/tray_spec.dart';
import 'theme.dart';

/// 1.5-second animated Splash screen filling a glass with a gentle slosh while
/// data catalogs warm silently without any loading spinner.
class SplashScreen extends StatefulWidget {
  /// Creates the splash screen calling [onComplete] after [duration].
  const SplashScreen({
    super.key,
    required this.onComplete,
    this.duration = UiConfig.splashDuration,
  });

  /// Invoked when the 1.5 s intro animation finishes (or is tapped to skip).
  final VoidCallback onComplete;

  /// Intro animation duration (`1.5 s` default).
  final Duration duration;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _finish();
        }
      });
    unawaited(_controller.forward());
  }

  void _finish() {
    if (_completed || !mounted) {
      return;
    }
    _completed = true;
    widget.onComplete();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<PlayerSettings>();
    final strings = settings.strings;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _finish,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: UiConfig.maxPortraitStageWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final t = _controller.value;
                    final fill = Curves.easeOutCubic.transform(t) * 0.84;
                    final sloshEnv = (1.0 - t * 0.65);
                    final tilt = math.sin(t * math.pi * 4.5) * 0.14 * sloshEnv;

                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        SizedBox(
                          key: const Key('splash_title_glyphs'),
                          width: 280,
                          height: 112,
                          child: CustomPaint(
                            painter: LiquidTitlePainter(
                              rollRad: tilt,
                              phaseSeconds: t * 3.0,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        SizedBox(
                          key: const Key('splash_glass_canvas'),
                          width: 210,
                          height: 220,
                          child: CustomPaint(
                            painter: _SplashPourPainter(
                              fillFraction: fill,
                              tiltRad: tilt,
                              phaseSeconds: t * 3.5,
                              worldCountReady:
                                  context.read<PlayerProgress?>()?.worlds.length ?? 0,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Text(
                          strings.t('splash_tagline'),
                          key: const Key('splash_tagline'),
                          style: AppTypography.cardTitle,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SplashPourPainter extends CustomPainter {
  _SplashPourPainter({
    required this.fillFraction,
    required this.tiltRad,
    required this.phaseSeconds,
    required this.worldCountReady,
  });

  final double fillFraction;
  final double tiltRad;
  final double phaseSeconds;
  final int worldCountReady;

  static final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _liquidPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _strokePaint = Paint()..style = PaintingStyle.stroke;
  static final Path _liquidPath = Path();
  static Rect? _cachedGradientRect;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.50;
    final glassGeom = GlassPainter.buildGeometryCached(
      canvasSize: const Size(156.0, 176.0),
      shape: GlassShape.tumbler,
      heightOccupancy: 0.68,
    );
    final bodyHeight = glassGeom.interiorHeightPx;
    final bodyWidth = glassGeom.topHalfWidthPx * 2.0;

    canvas.save();
    canvas.translate(cx, cy + bodyHeight * 0.45);
    canvas.rotate(tiltRad * 0.55);
    canvas.translate(-cx, -(cy + bodyHeight * 0.45));

    // Tray bar underneath glass.
    const trayW = 148.0;
    final trayRRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(cx, cy + bodyHeight * 0.48),
        width: trayW,
        height: 14.0,
      ),
      const Radius.circular(7.0),
    );
    _fillPaint.color = Color(TraySpec.standard.colorArgb);
    canvas.drawRRect(trayRRect, _fillPaint);
    _strokePaint
      ..color = AppColors.ink
      ..strokeWidth = 3.0;
    canvas.drawRRect(trayRRect, _strokePaint);

    // Glass body centered above tray.
    final gRect = Rect.fromCenter(
      center: Offset(cx, cy),
      width: bodyWidth,
      height: bodyHeight,
    );
    final outline = RRect.fromRectAndCorners(
      gRect,
      topLeft: const Radius.circular(6.0),
      topRight: const Radius.circular(6.0),
      bottomLeft: const Radius.circular(18.0),
      bottomRight: const Radius.circular(18.0),
    );

    _fillPaint.color = AppColors.cardWhite.withValues(alpha: 0.85);
    canvas.drawRRect(outline, _fillPaint);

    if (fillFraction > 0.01) {
      canvas.save();
      canvas.clipRRect(outline);
      final surfY = gRect.bottom - gRect.height * fillFraction.clamp(0.0, 0.92);
      final slope = math.tan(-tiltRad * 0.85);
      _liquidPath.reset();
      const n = 12;
      for (var i = 0; i <= n; i++) {
        final fx = i / n;
        final x = gRect.left + gRect.width * fx;
        final wave = math.sin(fx * math.pi * 2.0 + phaseSeconds * 5.0) * 3.0;
        final y = surfY + (x - gRect.center.dx) * slope + wave;
        if (i == 0) {
          _liquidPath.moveTo(x, y);
        } else {
          _liquidPath.lineTo(x, y);
        }
      }
      _liquidPath
        ..lineTo(gRect.right + 4.0, gRect.bottom + 4.0)
        ..lineTo(gRect.left - 4.0, gRect.bottom + 4.0)
        ..close();

      if (_cachedGradientRect != gRect || _liquidPaint.shader == null) {
        _liquidPaint.shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(LiquidSpec.chai.colorStops.last),
            Color(LiquidSpec.chai.colorStops.first),
          ],
        ).createShader(gRect);
        _cachedGradientRect = gRect;
      }

      canvas.drawPath(_liquidPath, _liquidPaint);
      canvas.restore();
    }

    _strokePaint
      ..color = AppColors.ink
      ..strokeWidth = 3.5;
    canvas.drawRRect(outline, _strokePaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SplashPourPainter oldDelegate) =>
      (oldDelegate.fillFraction - fillFraction).abs() > 0.002 ||
      (oldDelegate.tiltRad - tiltRad).abs() > 0.002;
}
