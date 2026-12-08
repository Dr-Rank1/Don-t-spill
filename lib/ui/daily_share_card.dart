/// RepaintBoundary Daily Delivery Share Card + PNG capture via `share_plus`.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../core/config.dart';
import '../data/save_store.dart';
import '../render/glass_painter.dart';
import '../render/liquid_painter.dart';
import '../sim/liquid_sim.dart';
import '../sim/liquid_spec.dart';
import 'theme.dart';

/// Signature for testable Share Card delivery overrides.
typedef DailyPngShareCallback =
    Future<void> Function(Uint8List pngBytes, String summaryText);

/// Utilities for formatting Daily Delivery emoji summaries & capturing PNGs.
abstract final class DailyShareService {
  /// Builds an emoji summary strip reflecting remaining %, spills & streak.
  static String buildEmojiSummary({
    required double remainingFraction,
    required double steadiness,
    required int streak,
    required int stars,
    required bool didSpillFail,
    int spillMarks = 0,
  }) {
    final blocks = StringBuffer();
    if (didSpillFail) {
      blocks.write('🟥🟥🟥💦💥');
    } else {
      for (var i = 0; i < 5; i++) {
        final thresh = 0.96 - i * 0.14;
        if (i < spillMarks) {
          blocks.write('🟨');
        } else if (remainingFraction >= thresh && steadiness >= 0.68) {
          blocks.write('🟩');
        } else if (remainingFraction >= 0.50) {
          blocks.write('🟨');
        } else {
          blocks.write('🟥');
        }
      }
      if (remainingFraction >= 0.995 && spillMarks == 0) {
        blocks.write('✨');
      }
    }
    final pct = (remainingFraction.clamp(0.0, 1.0) * 100).round();
    final starText = List<String>.filled(stars.clamp(0, 3), '⭐').join();
    return '🥃 $blocks $pct% ${starText.isEmpty ? '' : '$starText '}🔥$streak';
  }

  /// Captures [boundaryKey] into PNG bytes via [RenderRepaintBoundary.toImage].
  static Future<Uint8List> capturePngBytes(
    GlobalKey boundaryKey, {
    double pixelRatio = 2.0,
  }) async {
    final ctx = boundaryKey.currentContext;
    if (ctx == null) {
      throw StateError('Daily Share Card boundary is not mounted.');
    }
    final boundary = ctx.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('Failed to encode Daily Share Card to PNG bytes.');
      }
      return byteData.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  /// Captures PNG bytes from [boundaryKey] and invokes `share_plus`
  /// (or [shareOverride] in unit/widget tests).
  static Future<Uint8List> captureAndShare({
    required GlobalKey boundaryKey,
    required int utcDayKey,
    required String summaryText,
    double pixelRatio = 2.0,
    DailyPngShareCallback? shareOverride,
  }) async {
    final pngBytes = await capturePngBytes(boundaryKey, pixelRatio: pixelRatio);
    if (shareOverride != null) {
      await shareOverride(pngBytes, summaryText);
      return pngBytes;
    }
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[
          XFile.fromData(
            pngBytes,
            mimeType: 'image/png',
            name: 'dont_spill_daily_$utcDayKey.png',
          ),
        ],
        text: summaryText,
      ),
    );
    return pngBytes;
  }
}

/// Shareable PNG card widget showing Daily Delivery title, UTC date, procedural
/// glass fill graphic, remaining %, steadiness, streak, and emoji summary line.
class DailyShareCard extends StatelessWidget {
  /// Creates a share card renderable inside a [RepaintBoundary].
  const DailyShareCard({
    super.key,
    required this.utcDayKey,
    required this.remainingFraction,
    required this.steadiness,
    required this.streak,
    required this.stars,
    required this.emojiSummary,
    this.drink = LiquidSpec.chai,
    this.cup = GlassShape.tumbler,
    this.isPractice = false,
  });

  /// Canonical `YYYYMMDD` UTC seed key.
  final int utcDayKey;

  /// Remaining liquid ratio `[0, 1]`.
  final double remainingFraction;

  /// Smoothness metric `[0, 1]`.
  final double steadiness;

  /// Current consecutive UTC Daily streak.
  final int streak;

  /// Earned stars `0..3`.
  final int stars;

  /// Emoji strip summarized for social text sharing.
  final String emojiSummary;

  /// Drink served in this run.
  final LiquidSpec drink;

  /// Vessel carried in this run.
  final GlassShape cup;

  /// Whether this run was a post-official practice attempt.
  final bool isPractice;

  @override
  Widget build(BuildContext context) {
    final pct = (remainingFraction.clamp(0.0, 1.0) * 100).round();
    final steadyPct = (steadiness.clamp(0.0, 1.0) * 100).round();
    final dateText = DailyCalendar.formatIsoDate(utcDayKey);

    return Container(
      width: 316,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.sunlitCream,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.ink, width: 3.0),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      "Don't Spill — Daily",
                      style: AppTypography.cardTitle.copyWith(fontSize: 16),
                    ),
                    Text(
                      '$dateText  •  Seed #$utcDayKey',
                      style: AppTypography.label.copyWith(fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isPractice ? AppColors.warmSand : AppColors.chaiGold,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  border: Border.all(color: AppColors.ink, width: 1.8),
                ),
                child: Text(
                  isPractice ? 'PRACTICE' : '$streak🔥 STREAK',
                  style: AppTypography.label.copyWith(
                    fontSize: 10,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: AppColors.cardWhite,
              borderRadius: BorderRadius.circular(AppRadii.button),
              border: Border.all(color: AppColors.ink, width: 2.0),
            ),
            child: Row(
              children: <Widget>[
                SizedBox(
                  key: const Key('daily_share_glass_graphic'),
                  width: 84,
                  height: 92,
                  child: CustomPaint(
                    painter: _ShareGlassPainter(
                      drink: drink,
                      cup: cup,
                      fillFraction: remainingFraction.clamp(0.0, 1.0),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '$pct%',
                        style: AppTypography.displayTitle.copyWith(
                          fontSize: 30,
                          color: pct >= 80
                              ? AppColors.coastalTealDark
                              : (pct >= 50
                                    ? AppColors.ink
                                    : AppColors.coralAlert),
                        ),
                      ),
                      Text(
                        'Steadiness $steadyPct%',
                        style: AppTypography.body.copyWith(fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: <Widget>[
                          for (var i = 1; i <= 3; i++)
                            Icon(
                              i <= stars
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              color: i <= stars
                                  ? AppColors.chaiGold
                                  : AppColors.outlineMuted,
                              size: 20,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.warmSand,
              borderRadius: BorderRadius.circular(AppRadii.chip),
              border: Border.all(color: AppColors.ink, width: 1.6),
            ),
            child: Text(
              emojiSummary,
              key: const Key('daily_share_emoji_line'),
              style: AppTypography.body.copyWith(fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class _ShareGlassPainter extends CustomPainter {
  _ShareGlassPainter({
    required this.drink,
    required this.cup,
    required this.fillFraction,
  });

  final LiquidSpec drink;
  final GlassShape cup;
  final double fillFraction;

  final GlassPainter _glass = const GlassPainter();
  final LiquidPainter _liquid = LiquidPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final sim = LiquidSim.fromShape(
      shape: cup,
      spec: drink,
      columns: 16,
      initialFillFraction: fillFraction,
    );
    final geometry = GlassPainter.buildGeometry(
      canvasSize: size,
      shape: cup,
      heightOccupancy: 0.62,
      trayPaddingPx: 14.0,
    );

    canvas.save();
    canvas.translate(size.width * 0.5, size.height * 0.88);
    _glass.paintBackWall(canvas, geometry);
    if (fillFraction > 0.01) {
      canvas.save();
      canvas.clipPath(geometry.interiorClipPath);
      _liquid.paint(
        canvas: canvas,
        interiorBounds: geometry.interiorBounds,
        heights: sim.heights,
        foam: sim.foam,
        spec: drink,
        rimHeightMeters: geometry.spec.rimHeightMeters,
        sloshEnergy: 0.08,
        timeSeconds: 0.0,
        qualityTier: QualityTier.medium,
        forceTierA: true,
      );
      canvas.restore();
    }
    _glass.paintFrontGlass(
      canvas,
      geometry,
      nearRimRatio: fillFraction,
      liquidSpec: drink,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShareGlassPainter oldDelegate) =>
      oldDelegate.fillFraction != fillFraction ||
      oldDelegate.drink.id != drink.id ||
      oldDelegate.cup != cup;
}
