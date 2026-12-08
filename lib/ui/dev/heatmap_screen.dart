import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/config.dart';
import '../../core/local_stats.dart';
import '../../game/player_progress.dart';
import '../theme.dart';

/// Developer tuning tool visualizing per-level spill & failure density across
/// normalized course distance (`0%..100%`) plus first-spill hazard attribution.
class HeatmapScreen extends StatelessWidget {
  /// Creates the developer spill heatmap screen.
  const HeatmapScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final stats = context.watch<LocalStats>();
    final progress = context.watch<PlayerProgress?>();
    final recorded = stats.statsByLevel;

    // Order campaign levels first, then any extra endless/daily entries.
    final orderedIds = <String>[
      if (progress != null) ...progress.levels.map((l) => l.id),
      for (final id in recorded.keys)
        if (progress == null || !progress.levels.any((l) => l.id == id)) id,
    ];
    final rows = orderedIds
        .map((id) => recorded[id] ?? LevelTuningStats(levelId: id))
        .toList(growable: false);

    return Scaffold(
      key: const Key('heatmap_screen'),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: UiConfig.maxPortraitStageWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      PressableButton(
                        key: const Key('heatmap_back_button'),
                        label: 'Back',
                        icon: Icons.arrow_back_rounded,
                        variant: PressableButtonVariant.neutral,
                        compact: true,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      const Expanded(
                        child: Text(
                          'Spill Heatmap (Local)',
                          style: AppTypography.displayTitle,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      PressableButton(
                        key: const Key('heatmap_clear_button'),
                        label: 'Clear',
                        variant: PressableButtonVariant.danger,
                        compact: true,
                        onPressed: stats.clear,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Bar height shows spill/fail concentration across course segments (0% start -> 100% customer).',
                    style: AppTypography.label.copyWith(fontSize: 11),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Expanded(
                    child: rows.isEmpty
                        ? Center(
                            child: Text(
                              'No local level runs recorded yet.',
                              style: AppTypography.body.copyWith(
                                color: AppColors.inkMuted,
                              ),
                            ),
                          )
                        : ListView.separated(
                            key: const Key('heatmap_list'),
                            itemCount: rows.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: AppSpacing.sm),
                            itemBuilder: (context, idx) {
                              final item = rows[idx];
                              final avgPct = (item.averageFinalPercent * 100)
                                  .toStringAsFixed(0);
                              final avgSteady = (item.averageSteadiness * 100)
                                  .toStringAsFixed(0);
                              final topHaz = item.topFirstSpillHazard ?? 'none';

                              return Container(
                                key: Key('heatmap_row_${item.levelId}'),
                                padding: const EdgeInsets.all(AppSpacing.sm + 2),
                                decoration: BoxDecoration(
                                  color: AppColors.cardWhite,
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.card,
                                  ),
                                  border: Border.all(
                                    color: AppColors.ink,
                                    width: 2.0,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        Text(
                                          item.levelId.toUpperCase(),
                                          style: AppTypography.cardTitle
                                              .copyWith(fontSize: 13.5),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Try ${item.attempts} • Fail ${item.fails} • Avg $avgPct%',
                                            style: AppTypography.label.copyWith(
                                              fontSize: 10.5,
                                              color: AppColors.ink,
                                            ),
                                            textAlign: TextAlign.right,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Steadiness: $avgSteady%  •  1st Spill Hazard: $topHaz',
                                      style: AppTypography.label.copyWith(
                                        fontSize: 10.5,
                                        color: topHaz == 'none'
                                            ? AppColors.inkMuted
                                            : AppColors.coralAlertDark,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    SizedBox(
                                      height: 36,
                                      child: CustomPaint(
                                        painter: _SpillBinBarPainter(
                                          bins: item.spillBins,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SpillBinBarPainter extends CustomPainter {
  const _SpillBinBarPainter({required this.bins});

  final List<int> bins;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = AppColors.warmSand;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6)),
      bgPaint,
    );

    if (bins.isEmpty) {
      return;
    }
    var peak = 1;
    for (final v in bins) {
      if (v > peak) {
        peak = v;
      }
    }

    final n = bins.length;
    const gap = 3.0;
    final barW = math.max(2.0, (size.width - gap * (n + 1)) / n);
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..color = AppColors.ink.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (var i = 0; i < n; i++) {
      final count = bins[i];
      final ratio = count <= 0 ? 0.0 : (count / peak).clamp(0.15, 1.0);
      final h = count <= 0 ? 3.0 : (size.height - 6.0) * ratio + 3.0;
      final left = gap + i * (barW + gap);
      final rect = Rect.fromLTWH(left, size.height - 3.0 - h, barW, h);
      fillPaint.color = count <= 0
          ? AppColors.outlineMuted
          : (ratio >= 0.65 ? AppColors.coralAlert : AppColors.chaiGold);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        fillPaint,
      );
      if (count > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(3)),
          borderPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SpillBinBarPainter oldDelegate) => true;
}
