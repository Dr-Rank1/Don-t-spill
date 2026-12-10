import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/config.dart';
import '../../core/frame_governor.dart';

/// Compact non-interactive debug overlay (`--dart-define=PERF_OVERLAY=true`)
/// showing live FPS, avg/p95 frame work ms, active [QualityTier], live particle
/// pool occupancy, and resident memory (RSS MB).
class PerfOverlay extends StatelessWidget {
  /// Creates the performance telemetry overlay.
  const PerfOverlay({
    super.key,
    required this.child,
    this.enabledOverride,
  });

  /// Wrapped application child.
  final Widget child;

  /// Optional override allowing widget tests to verify overlay output directly.
  final bool? enabledOverride;

  @override
  Widget build(BuildContext context) {
    final enabled = enabledOverride ?? AppConfig.perfOverlayEnabled;
    if (!enabled) {
      return child;
    }

    final governor = context.watch<FrameGovernor?>();
    if (governor == null) {
      return child;
    }

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          child,
          Positioned(
            top: 4.0,
            right: 4.0,
            child: SafeArea(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: _PerfBadge(governor: governor),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PerfBadge extends StatelessWidget {
  const _PerfBadge({required this.governor});

  final FrameGovernor governor;

  @override
  Widget build(BuildContext context) {
    final rssMb = governor.currentRssMb;
    final rssText = rssMb != null ? '${rssMb.toStringAsFixed(1)} MB' : 'Web N/A';
    final tierLabel = governor.activeTier.name.toUpperCase();
    final isHot = governor.p95FrameWorkMs > FrameGovernorConfig.targetWorkBudgetMs;

    return Container(
      key: const Key('perf_overlay_badge'),
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 5.0),
      decoration: BoxDecoration(
        color: isHot
            ? const Color(0xD88F1D0E)
            : const Color(0xD81B1815),
        borderRadius: BorderRadius.circular(8.0),
        border: Border.all(
          color: isHot ? const Color(0xFFFFB4A2) : const Color(0xFFF4A922),
          width: 1.2,
        ),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(
          fontFamily: 'monospace',
          fontSize: 10.5,
          height: 1.25,
          color: Color(0xFFFFF7E6),
          fontWeight: FontWeight.w600,
          decoration: TextDecoration.none,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              'FPS ${governor.estimatedFps.toStringAsFixed(0)} • $tierLabel${governor.manualOverride ? " (MAN)" : ""}',
            ),
            Text(
              'Frame ${governor.avgFrameWorkMs.toStringAsFixed(1)} / p95 ${governor.p95FrameWorkMs.toStringAsFixed(1)} ms',
            ),
            Text(
              'Particles ${governor.liveParticles}/${governor.particleCap} • RSS $rssText',
            ),
          ],
        ),
      ),
    );
  }
}
