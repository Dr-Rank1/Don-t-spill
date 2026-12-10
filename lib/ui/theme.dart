import 'package:flutter/material.dart';

import '../core/config.dart';

/// Bright flat daylight color palette for Don't Spill.
abstract final class AppColors {
  /// Sunlit warm cream main backdrop.
  static const Color sunlitCream = Color(0xFFFFF7E6);

  /// Warm sand surface for recessed panels and badges.
  static const Color warmSand = Color(0xFFF6E7C8);

  /// Crisp off-white card surface.
  static const Color cardWhite = Color(0xFFFFFDF7);

  /// Nairobi chai gold primary accent.
  static const Color chaiGold = Color(0xFFF4A922);

  /// Darker gold lip for tactile button depth.
  static const Color chaiGoldDark = Color(0xFFC97B09);

  /// Soft amber highlight for liquid rim and glows.
  static const Color amberGlow = Color(0xFFFFD87D);

  /// Coastal teal secondary accent and safe balance zone.
  static const Color coastalTeal = Color(0xFF169E8E);

  /// Darker teal lip for secondary buttons.
  static const Color coastalTealDark = Color(0xFF0E6F64);

  /// Soft teal tint for safe-zone badges.
  static const Color tealMist = Color(0xFFD7F2EE);

  /// Coral alert for steep tilt caution and spill highlights.
  static const Color coralAlert = Color(0xFFE85D3F);

  /// Darker coral lip for danger buttons.
  static const Color coralAlertDark = Color(0xFFB53B21);

  /// Soft warm espresso ink used instead of harsh pure black.
  static const Color ink = Color(0xFF26211D);

  /// Muted espresso for labels and helper hints.
  static const Color inkMuted = Color(0xFF6B5E53);

  /// Soft sand border for dividers and protractor arcs.
  static const Color outlineMuted = Color(0xFFE2D1B3);
}

/// Consistent layout spacing scale.
abstract final class AppSpacing {
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 24.0;
}

/// Corner radii tokens.
abstract final class AppRadii {
  static const double chip = 12.0;
  static const double button = 16.0;
  static const double card = 20.0;
  static const double pill = 999.0;
}

/// System-font typography hierarchy (no downloaded or bundled fonts).
abstract final class AppTypography {
  static const TextStyle displayTitle = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w900,
    letterSpacing: 0.4,
    color: AppColors.ink,
    height: 1.1,
  );

  static const TextStyle cardTitle = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w800,
    color: AppColors.ink,
    height: 1.2,
  );

  static const TextStyle label = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.6,
    color: AppColors.inkMuted,
    height: 1.2,
  );

  static const TextStyle body = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: AppColors.ink,
    height: 1.35,
  );

  static const TextStyle button = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.2,
    color: AppColors.ink,
    height: 1.1,
  );

  static const TextStyle telemetryValue = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w800,
    color: AppColors.ink,
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
    height: 1.15,
  );

  static const TextStyle telemetrySub = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
    color: AppColors.inkMuted,
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
    height: 1.2,
  );
}

/// Global Material theme factory using system typography and daylight palette.
abstract final class AppTheme {
  static ThemeData build() {
    const colorScheme = ColorScheme.light(
      primary: AppColors.chaiGold,
      onPrimary: AppColors.ink,
      secondary: AppColors.coastalTeal,
      onSecondary: AppColors.cardWhite,
      error: AppColors.coralAlert,
      onError: AppColors.cardWhite,
      surface: AppColors.cardWhite,
      onSurface: AppColors.ink,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.sunlitCream,
      splashFactory: NoSplash.splashFactory,
      sliderTheme: SliderThemeData(
        activeTrackColor: AppColors.coastalTeal,
        inactiveTrackColor: AppColors.outlineMuted,
        thumbColor: AppColors.chaiGold,
        overlayColor: AppColors.chaiGold.withValues(alpha: 0.2),
        trackHeight: 8.0,
      ),
    );
  }
}

/// Visual color variant for [PressableButton].
enum PressableButtonVariant { primary, secondary, neutral, danger }

/// Chunky arcade button with thick soft ink outlines and spring-scale feedback.
class PressableButton extends StatefulWidget {
  /// Creates a tactile spring-feedback button.
  const PressableButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = PressableButtonVariant.primary,
    this.compact = false,
    this.expand = false,
    this.semanticLabel,
  });

  /// Button text label.
  final String label;

  /// Callback invoked on tap release; `null` renders a disabled state.
  final VoidCallback? onPressed;

  /// Optional leading icon.
  final IconData? icon;

  /// Color styling variant.
  final PressableButtonVariant variant;

  /// Uses tighter padding for compact HUD controls.
  final bool compact;

  /// Stretches button horizontally to fill available width.
  final bool expand;

  /// Optional accessibility label override.
  final String? semanticLabel;

  @override
  State<PressableButton> createState() => _PressableButtonState();
}

class _PressableButtonState extends State<PressableButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: UiConfig.buttonPressDuration,
      reverseDuration: UiConfig.buttonReleaseDuration,
    );
    _scaleAnimation =
        Tween<double>(begin: 1.0, end: UiConfig.buttonPressScale).animate(
          CurvedAnimation(
            parent: _controller,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInBack,
          ),
        );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setPressed(bool pressed) {
    if (widget.onPressed == null || _isPressed == pressed) {
      return;
    }
    setState(() {
      _isPressed = pressed;
    });
    if (pressed) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  ({Color fill, Color lip, Color foreground}) _paletteForVariant() {
    if (widget.onPressed == null) {
      return (
        fill: AppColors.warmSand,
        lip: AppColors.outlineMuted,
        foreground: AppColors.inkMuted,
      );
    }
    return switch (widget.variant) {
      PressableButtonVariant.primary => (
        fill: AppColors.chaiGold,
        lip: AppColors.chaiGoldDark,
        foreground: AppColors.ink,
      ),
      PressableButtonVariant.secondary => (
        fill: AppColors.coastalTeal,
        lip: AppColors.coastalTealDark,
        foreground: AppColors.cardWhite,
      ),
      PressableButtonVariant.neutral => (
        fill: AppColors.cardWhite,
        lip: AppColors.outlineMuted,
        foreground: AppColors.ink,
      ),
      PressableButtonVariant.danger => (
        fill: AppColors.coralAlert,
        lip: AppColors.coralAlertDark,
        foreground: AppColors.cardWhite,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = _paletteForVariant();
    final lipHeight = _isPressed ? 1.0 : UiConfig.buttonLipDepth;
    final topInset = UiConfig.buttonLipDepth - lipHeight;

    final horizontalPad = widget.compact ? AppSpacing.md : AppSpacing.lg;
    final verticalPad = widget.compact ? AppSpacing.sm : AppSpacing.md;

    return Semantics(
      button: true,
      enabled: widget.onPressed != null,
      label: widget.semanticLabel ?? widget.label,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: UiConfig.minTapTargetDp,
          minHeight: UiConfig.minTapTargetDp,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _setPressed(true),
          onTapUp: (_) {
            _setPressed(false);
            widget.onPressed?.call();
          },
          onTapCancel: () => _setPressed(false),
          child: Align(
            alignment: Alignment.center,
            widthFactor: widget.expand ? null : 1.0,
            heightFactor: 1.0,
            child: AnimatedBuilder(
              animation: _scaleAnimation,
              builder: (context, child) {
                return Transform.scale(scale: _scaleAnimation.value, child: child);
              },
              child: Padding(
                padding: EdgeInsets.only(top: topInset),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.fill,
                    borderRadius: BorderRadius.circular(AppRadii.button),
                    border: Border.all(color: AppColors.ink, width: 2.5),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: colors.lip,
                        offset: Offset(0, lipHeight),
                        blurRadius: 0,
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: horizontalPad,
                      vertical: verticalPad,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: widget.expand
                            ? MainAxisSize.max
                            : MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          if (widget.icon != null) ...<Widget>[
                            Icon(
                              widget.icon,
                              size: widget.compact ? 16 : 18,
                              color: colors.foreground,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                          ],
                          Text(
                            widget.label,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: AppTypography.button.copyWith(
                              color: colors.foreground,
                              fontSize: widget.compact ? 13 : 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
