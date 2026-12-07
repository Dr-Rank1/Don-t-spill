/// Pure-Dart side-scrolling stage camera with look-ahead, slosh tension zoom-in,
/// and delivery framing pull-out.
library;

import 'dart:math' as math;

import '../core/config.dart';

/// Immutable camera transform state for rendering stage layers & waiter.
class StageCameraState {
  /// Creates a camera snapshot.
  const StageCameraState({
    required this.worldX,
    required this.zoom,
    required this.lookAheadPx,
    required this.sloshTension,
    required this.deliveryBlend,
  });

  /// Initial neutral camera state.
  static const StageCameraState initial = StageCameraState(
    worldX: StageConfig.cameraBaseLookAheadPx,
    zoom: StageConfig.cameraBaseZoom,
    lookAheadPx: StageConfig.cameraBaseLookAheadPx,
    sloshTension: 0.0,
    deliveryBlend: 0.0,
  );

  /// Camera center position in world coordinates (`+x` rightwards).
  final double worldX;

  /// Smooth camera zoom factor (`>1` tension close-up, `<1` delivery wide).
  final double zoom;

  /// Active horizontal look-ahead distance ahead of Baraka (world pixels).
  final double lookAheadPx;

  /// Smoothed normalized tension factor `[0, 1]`.
  final double sloshTension;

  /// Delivery mode framing blend `[0, 1]`.
  final double deliveryBlend;
}

/// Tracks smooth side-scrolling camera follow, cinematic slosh zoom, and delivery framing.
class StageCamera {
  /// Creates a stage camera positioned at optional [initialWorldX].
  StageCamera({double initialWorldX = StageConfig.cameraBaseLookAheadPx})
    : _worldX = initialWorldX;

  double _worldX;
  double _zoom = StageConfig.cameraBaseZoom;
  double _lookAheadPx = StageConfig.cameraBaseLookAheadPx;
  double _sloshTension = 0.0;
  double _deliveryBlend = 0.0;

  /// Current camera state snapshot.
  StageCameraState get state => StageCameraState(
    worldX: _worldX,
    zoom: _zoom,
    lookAheadPx: _lookAheadPx,
    sloshTension: _sloshTension,
    deliveryBlend: _deliveryBlend,
  );

  /// Resets camera smoothly to initial follow offset at [characterWorldX].
  void reset({double characterWorldX = 0.0}) {
    _lookAheadPx = StageConfig.cameraBaseLookAheadPx;
    _worldX = characterWorldX + _lookAheadPx;
    _zoom = StageConfig.cameraBaseZoom;
    _sloshTension = 0.0;
    _deliveryBlend = 0.0;
  }

  /// Advances camera follow & zoom over [dt] seconds.
  ///
  /// - [characterWorldX]: Baraka's current world horizontal position (px).
  /// - [paceMultiplier]: walking pace (`0.6..1.6`), increasing forward look-ahead.
  /// - [sloshEnergy]: current normalized wave energy `[0, 1]`, zooming in under tension.
  /// - [isDelivery]: `true` when framing the waiting customer & delivery table.
  StageCameraState step({
    required double dt,
    required double characterWorldX,
    required double paceMultiplier,
    required double sloshEnergy,
    bool isDelivery = false,
  }) {
    if (!dt.isFinite || dt <= 0.0) {
      return state;
    }

    final safeCharX = characterWorldX.isFinite ? characterWorldX : 0.0;
    final safePace = (paceMultiplier.isFinite ? paceMultiplier : 1.0).clamp(
      0.0,
      PaceConfig.maxPaceMultiplier * 1.2,
    );
    final safeSlosh = (sloshEnergy.isFinite ? sloshEnergy : 0.0).clamp(
      0.0,
      1.0,
    );

    final blend = 1.0 - math.exp(-dt * StageConfig.cameraSmoothingRate);

    // Smooth delivery transition & tension envelope.
    final targetDelivery = isDelivery ? 1.0 : 0.0;
    _deliveryBlend += (targetDelivery - _deliveryBlend) * blend;
    _sloshTension += (safeSlosh - _sloshTension) * blend;

    // Look ahead further when hustling; center more evenly at delivery table.
    final walkLookAhead =
        StageConfig.cameraBaseLookAheadPx +
        (safePace - PaceConfig.neutralPaceMultiplier) *
            StageConfig.cameraSpeedLookAheadPx;
    const deliveryLookAhead = StageConfig.cameraBaseLookAheadPx * 1.45;
    final targetLookAhead =
        walkLookAhead * (1.0 - _deliveryBlend) +
        deliveryLookAhead * _deliveryBlend;
    _lookAheadPx += (targetLookAhead - _lookAheadPx) * blend;

    final targetWorldX = safeCharX + _lookAheadPx;
    _worldX += (targetWorldX - _worldX) * blend;

    // Zoom in gently as sloshEnergy rises (tension); pull out smoothly at delivery.
    final tensionZoom =
        StageConfig.cameraBaseZoom +
        _sloshTension *
            (StageConfig.cameraMaxTensionZoom - StageConfig.cameraBaseZoom);
    final targetZoom =
        tensionZoom * (1.0 - _deliveryBlend) +
        StageConfig.cameraDeliveryZoom * _deliveryBlend;
    _zoom += (targetZoom - _zoom) * blend;

    return state;
  }
}
