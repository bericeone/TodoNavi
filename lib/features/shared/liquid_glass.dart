import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/onetake_theme.dart';

/// Underdamped physical spring curves tuned for Apple-style Liquid Glass
/// droplet exuding and tactile button rebounds.
///
/// Analytically normalized so `transform(0) == 0` and `transform(1) == 1`,
/// ensuring deterministic settling in both interactive frames and widget tests.
class LiquidSpringCurve extends Curve {
  const LiquidSpringCurve({this.damping = 0.60, this.stiffness = 13.0});

  /// Damping ratio `zeta` in `(0, 1)`. Lower values produce livelier bounce.
  final double damping;

  /// Natural angular frequency `omega`. Higher values settle faster.
  final double stiffness;

  /// Primary axis Q-bounce spring for droplet-to-menu expansion (~10% lush pop).
  static const LiquidSpringCurve dropletPop = LiquidSpringCurve(
    damping: 0.56,
    stiffness: 10.8,
  );

  /// Cross-axis elastic bloom spring for visible liquid squash-and-stretch.
  static const LiquidSpringCurve dropletCross = LiquidSpringCurve(
    damping: 0.52,
    stiffness: 10.0,
  );

  /// Tactile jelly-glass rebound when releasing a pressed Liquid Glass button.
  static const LiquidSpringCurve buttonRebound = LiquidSpringCurve(
    damping: 0.50,
    stiffness: 13.5,
  );

  double _raw(double t) {
    final z = damping.clamp(0.15, 0.98);
    final root = math.sqrt(1.0 - z * z);
    final omegaD = stiffness * root;
    final decay = math.exp(-z * stiffness * t);
    return 1.0 -
        decay * (math.cos(omegaD * t) + (z / root) * math.sin(omegaD * t));
  }

  @override
  double transformInternal(double t) {
    final end = _raw(1.0);
    if (end.abs() < 1e-6) return t;
    return _raw(t) / end;
  }
}

/// Visual tone for an Apple-style ultra-clear Liquid Glass surface.
enum LiquidGlassTone {
  /// Crystal-clear translucent lens with chromatic specular Fresnel rim.
  clear,

  /// Luminous accent-infused liquid glass for primary actions.
  primary,

  /// Softly accent-tinted clear glass for active/selected indicators.
  tinted,

  /// Translucent crimson-tinted glass for destructive or alert controls.
  danger,
}

/// Shared optical Liquid Glass painting helpers reused by buttons, docks,
/// pills, and the droplet-exuding popup menu renderer.
abstract final class LiquidGlassPainter {
  static Color tintColorFor(LiquidGlassTone tone, OnetakeTheme ot) =>
      switch (tone) {
        LiquidGlassTone.clear => ot.accent,
        LiquidGlassTone.primary => ot.accent,
        LiquidGlassTone.tinted => ot.accent,
        LiquidGlassTone.danger => ot.error,
      };

  static Color foregroundFor(
    LiquidGlassTone tone,
    OnetakeTheme ot,
    bool isDark, {
    bool enabled = true,
  }) {
    final base = switch (tone) {
      LiquidGlassTone.clear => ot.ink,
      LiquidGlassTone.primary => OnetakeTheme.readableOn(ot.accent),
      LiquidGlassTone.tinted => ot.accent,
      LiquidGlassTone.danger => ot.error,
    };
    if (!enabled) {
      return (tone == LiquidGlassTone.primary ? ot.mute : base).withValues(
        alpha: isDark ? 0.42 : 0.45,
      );
    }
    return base;
  }

  /// Paints the outer ambient shadow and optional colored glass caustic glow.
  static void paintOuterShadows(
    Canvas canvas,
    RRect rrect, {
    required LiquidGlassTone tone,
    required OnetakeTheme ot,
    required bool isDark,
    double elevation = 1.0,
    bool hovered = false,
    bool pressed = false,
  }) {
    if (elevation <= 0.01) return;
    final lift = pressed ? 0.55 : (hovered ? 1.25 : 1.0);
    final e = elevation * lift;

    final ambientAlpha = (isDark ? 0.42 : 0.11) * e.clamp(0.0, 1.4);
    final ambientShadow = Paint()
      ..color = Colors.black.withValues(alpha: ambientAlpha.clamp(0.0, 0.65))
      ..maskFilter = ui.MaskFilter.blur(
        ui.BlurStyle.normal,
        (isDark ? 14.0 : 11.0) * e,
      );
    canvas.drawRRect(rrect.shift(Offset(0, 4.5 * e)), ambientShadow);

    final contactShadow = Paint()
      ..color = Colors.black.withValues(
        alpha: ((isDark ? 0.24 : 0.05) * e).clamp(0.0, 0.35),
      )
      ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 2.5);
    canvas.drawRRect(rrect.shift(const Offset(0, 1.0)), contactShadow);

    if (tone == LiquidGlassTone.primary ||
        (hovered && tone != LiquidGlassTone.clear)) {
      final causticColor = tintColorFor(tone, ot);
      final causticAlpha =
          (tone == LiquidGlassTone.primary
              ? (isDark ? 0.34 : 0.26)
              : (isDark ? 0.22 : 0.16)) *
          (pressed ? 0.7 : (hovered ? 1.2 : 1.0));
      final causticPaint = Paint()
        ..color = causticColor.withValues(alpha: causticAlpha.clamp(0.0, 0.45))
        ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, 12.0 * e);
      canvas.drawRRect(rrect.shift(Offset(0, 3.5 * e)), causticPaint);
    }
  }

  /// Paints the translucent liquid interior, curved top specular crown,
  /// interactive pointer caustic, and optional expansion ripple inside [rrect].
  static void paintGlassBody(
    Canvas canvas,
    RRect rrect, {
    required LiquidGlassTone tone,
    required OnetakeTheme ot,
    required bool isDark,
    bool hovered = false,
    bool pressed = false,
    bool enabled = true,
    Alignment? pointerAlignment,
    double rippleProgress = 0.0,
    double clearFactor = 1.0,
  }) {
    final rect = rrect.outerRect;
    if (rect.isEmpty) return;

    final List<Color> bodyColors;
    final List<double> bodyStops;
    final c = clearFactor.clamp(0.5, 1.2);

    if (!enabled) {
      bodyColors = isDark
          ? [
              Colors.white.withValues(alpha: 0.06),
              ot.cardSurface.withValues(alpha: 0.18),
              Colors.white.withValues(alpha: 0.03),
            ]
          : [
              Colors.white.withValues(alpha: 0.34),
              ot.cardSurface.withValues(alpha: 0.20),
              Colors.white.withValues(alpha: 0.22),
            ];
      bodyStops = const [0.0, 0.55, 1.0];
    } else {
      switch (tone) {
        case LiquidGlassTone.clear:
          final hoverBoost = hovered ? (isDark ? 0.06 : 0.10) : 0.0;
          final pressBoost = pressed ? (isDark ? 0.05 : 0.08) : 0.0;
          bodyColors = isDark
              ? [
                  Colors.white.withValues(
                    alpha: (0.17 + hoverBoost + pressBoost).clamp(0.0, 0.42),
                  ),
                  ot.cardSurface.withValues(alpha: (0.30 / c).clamp(0.16, 0.55)),
                  ot.accent.withValues(
                    alpha: hovered ? 0.10 : 0.05,
                  ),
                  Colors.white.withValues(
                    alpha: (0.09 + hoverBoost * 0.5).clamp(0.0, 0.24),
                  ),
                ]
              : [
                  Colors.white.withValues(
                    alpha: (0.62 + hoverBoost * 0.6).clamp(0.0, 0.86),
                  ),
                  ot.cardSurface.withValues(alpha: (0.28 / c).clamp(0.14, 0.52)),
                  ot.accent.withValues(
                    alpha: hovered ? 0.07 : 0.035,
                  ),
                  Colors.white.withValues(
                    alpha: (0.44 + hoverBoost * 0.5 + pressBoost * 0.4).clamp(
                      0.0,
                      0.78,
                    ),
                  ),
                ];
          bodyStops = const [0.0, 0.42, 0.78, 1.0];
        case LiquidGlassTone.primary:
          final bright = Color.lerp(ot.accent, Colors.white, isDark ? 0.24 : 0.28)!;
          final deep = Color.lerp(ot.accent, Colors.black, isDark ? 0.14 : 0.08)!;
          final alphaBoost = hovered ? 0.06 : (pressed ? 0.09 : 0.0);
          bodyColors = [
            bright.withValues(alpha: (0.84 + alphaBoost).clamp(0.0, 0.96)),
            ot.accent.withValues(alpha: (0.76 + alphaBoost).clamp(0.0, 0.92)),
            deep.withValues(alpha: (0.82 + alphaBoost).clamp(0.0, 0.95)),
          ];
          bodyStops = const [0.0, 0.48, 1.0];
        case LiquidGlassTone.tinted:
          final boost = hovered ? 0.07 : (pressed ? 0.09 : 0.0);
          bodyColors = isDark
              ? [
                  Colors.white.withValues(alpha: 0.14 + boost * 0.5),
                  ot.accent.withValues(alpha: 0.20 + boost),
                  ot.accent.withValues(alpha: 0.12 + boost * 0.5),
                ]
              : [
                  Colors.white.withValues(alpha: 0.56),
                  ot.accent.withValues(alpha: 0.14 + boost),
                  ot.accent.withValues(alpha: 0.20 + boost),
                ];
          bodyStops = const [0.0, 0.5, 1.0];
        case LiquidGlassTone.danger:
          final boost = hovered ? 0.07 : (pressed ? 0.09 : 0.0);
          bodyColors = isDark
              ? [
                  Colors.white.withValues(alpha: 0.12),
                  ot.error.withValues(alpha: 0.22 + boost),
                  ot.error.withValues(alpha: 0.14 + boost * 0.5),
                ]
              : [
                  Colors.white.withValues(alpha: 0.52),
                  ot.error.withValues(alpha: 0.12 + boost),
                  ot.error.withValues(alpha: 0.18 + boost),
                ];
          bodyStops = const [0.0, 0.5, 1.0];
      }
    }

    // 1. Translucent body fill.
    final bodyPaint = Paint()
      ..shader = ui.Gradient.linear(
        rect.topCenter,
        rect.bottomCenter,
        bodyColors,
        bodyStops,
      );
    canvas.drawRRect(rrect, bodyPaint);

    // 2. Curved top liquid specular crown (lens reflection band).
    final crownHeight = math.min(rect.height * 0.52, 26.0);
    final crownRect = Rect.fromLTWH(
      rect.left + 1.5,
      rect.top + 1.0,
      math.max(0.0, rect.width - 3.0),
      crownHeight,
    );
    if (crownRect.width > 4 && crownRect.height > 2) {
      final crownAlpha = switch (tone) {
        LiquidGlassTone.primary => isDark ? 0.34 : 0.42,
        _ => isDark ? (hovered ? 0.22 : 0.15) : (hovered ? 0.66 : 0.52),
      };
      final crownPaint = Paint()
        ..shader = ui.Gradient.linear(
          crownRect.topCenter,
          crownRect.bottomCenter,
          [
            Colors.white.withValues(alpha: enabled ? crownAlpha : crownAlpha * 0.4),
            Colors.white.withValues(alpha: enabled ? crownAlpha * 0.28 : 0.0),
            Colors.white.withValues(alpha: 0.0),
          ],
          const [0.0, 0.45, 1.0],
        );
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          crownRect,
          topLeft: rrect.tlRadius,
          topRight: rrect.trRadius,
          bottomLeft: Radius.circular(crownHeight * 0.6),
          bottomRight: Radius.circular(crownHeight * 0.6),
        ),
        crownPaint,
      );
    }

    // 3. Lower internal caustic bounce (subtle curved light pooling at bottom).
    final bottomGlowH = math.min(rect.height * 0.32, 16.0);
    final bottomRect = Rect.fromLTWH(
      rect.left,
      rect.bottom - bottomGlowH,
      rect.width,
      bottomGlowH,
    );
    final bounceColor = tone == LiquidGlassTone.primary
        ? Colors.white
        : Color.lerp(Colors.white, ot.accent, isDark ? 0.35 : 0.22)!;
    final bottomPaint = Paint()
      ..shader = ui.Gradient.linear(
        bottomRect.bottomCenter,
        bottomRect.topCenter,
        [
          bounceColor.withValues(
            alpha: enabled ? (isDark ? 0.12 : 0.32) : 0.04,
          ),
          bounceColor.withValues(alpha: 0.0),
        ],
      );
    canvas.drawRect(bottomRect, bottomPaint);

    // 4. Interactive cursor-tracking specular light caustic.
    if (enabled && (hovered || pressed) && pointerAlignment != null) {
      final cx =
          rect.center.dx + pointerAlignment.x.clamp(-1.1, 1.1) * rect.width * 0.5;
      final cy =
          rect.center.dy + pointerAlignment.y.clamp(-1.1, 1.1) * rect.height * 0.5;
      final spotRadius =
          math.max(rect.width, rect.height) * (pressed ? 0.62 : 0.78);
      final spotAlpha = tone == LiquidGlassTone.primary
          ? (pressed ? 0.36 : 0.26)
          : (isDark ? (pressed ? 0.26 : 0.18) : (pressed ? 0.58 : 0.44));
      final spotPaint = Paint()
        ..shader = ui.Gradient.radial(
          Offset(cx, cy),
          math.max(12.0, spotRadius),
          [
            Colors.white.withValues(alpha: spotAlpha),
            ot.accent.withValues(alpha: spotAlpha * 0.22),
            Colors.white.withValues(alpha: 0.0),
          ],
          const [0.0, 0.42, 1.0],
        );
      canvas.drawRRect(rrect, spotPaint);
    }

    // 5. Optional expanding liquid surface-tension ripple ring.
    if (rippleProgress > 0.001 && rippleProgress < 0.999) {
      final eased = Curves.easeOutCubic.transform(rippleProgress);
      final fade = (1.0 - eased) * (1.0 - eased);
      final maxR =
          math.sqrt(rect.width * rect.width + rect.height * rect.height) * 0.62;
      final radius = 8.0 + maxR * eased;
      final ripplePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4 * (1.0 - eased * 0.6)
        ..color = Colors.white.withValues(
          alpha: (isDark ? 0.36 : 0.64) * fade,
        )
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 2.5);
      canvas.drawCircle(rect.center, radius, ripplePaint);
    }
  }

  /// Paints the signature Apple Liquid Glass prismatic Fresnel rim + inner
  /// refractive lens bevel.
  static void paintPrismaticRim(
    Canvas canvas,
    RRect rrect, {
    required LiquidGlassTone tone,
    required OnetakeTheme ot,
    required bool isDark,
    bool hovered = false,
    bool focused = false,
    bool enabled = true,
  }) {
    final rect = rrect.outerRect;
    if (rect.isEmpty) return;

    final iceCyan = const Color(0xFF7DD3FC);
    final prismViolet = Color.lerp(ot.accent, const Color(0xFFC4B5FD), 0.45)!;
    final alphaScale = !enabled
        ? 0.45
        : (hovered || focused ? 1.18 : 1.0);

    final whiteBright = Colors.white.withValues(
      alpha: ((isDark ? 0.50 : 0.92) * alphaScale).clamp(0.0, 1.0),
    );
    final whiteMid = Colors.white.withValues(
      alpha: ((isDark ? 0.16 : 0.42) * alphaScale).clamp(0.0, 0.85),
    );
    final cyanEdge = iceCyan.withValues(
      alpha: ((isDark ? 0.32 : 0.42) * alphaScale).clamp(0.0, 0.72),
    );
    final violetEdge = prismViolet.withValues(
      alpha: ((isDark ? 0.34 : 0.38) * alphaScale).clamp(0.0, 0.72),
    );
    final coolShade = (isDark ? Colors.white : ot.ink).withValues(
      alpha: isDark ? 0.08 : 0.11,
    );

    // Subtle outer hairline contrast edge so clear glass reads cleanly on light backgrounds.
    if (!isDark && tone == LiquidGlassTone.clear) {
      final contrastRim = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = ot.ink.withValues(alpha: hovered ? 0.13 : 0.085);
      canvas.drawRRect(rrect.deflate(0.35), contrastRim);
    }

    // Prismatic chromatic-dispersion sweep rim (top-left bright specular,
    // subtle cyan/lavender refraction on flanks, bottom-right secondary sparkle).
    final outerRim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = focused ? 1.65 : 1.25
      ..shader = ui.Gradient.sweep(
        rect.center,
        [
          cyanEdge,
          whiteMid,
          violetEdge,
          whiteBright,
          coolShade,
          cyanEdge,
          whiteBright,
          cyanEdge,
        ],
        const [0.0, 0.14, 0.28, 0.44, 0.58, 0.72, 0.88, 1.0],
        TileMode.clamp,
        -math.pi * 0.72,
        math.pi * 1.28,
      );
    canvas.drawRRect(rrect.deflate(0.6), outerRim);

    // Fine inner refractive bevel highlight (top catchlight + bottom depth).
    final innerRRect = rrect.deflate(1.65);
    if (innerRRect.width > 4 && innerRRect.height > 4) {
      final bevelPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          [
            Colors.white.withValues(
              alpha: ((isDark ? 0.26 : 0.68) * alphaScale).clamp(0.0, 0.90),
            ),
            Colors.white.withValues(alpha: 0.0),
            (tone == LiquidGlassTone.primary ? Colors.white : ot.accent)
                .withValues(
                  alpha: ((isDark ? 0.16 : 0.22) * alphaScale).clamp(0.0, 0.45),
                ),
          ],
          const [0.0, 0.52, 1.0],
        );
      canvas.drawRRect(innerRRect, bevelPaint);
    }

    // Keyboard focus aura ring.
    if (focused) {
      final focusPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = ot.accent.withValues(alpha: 0.75);
      canvas.drawRRect(rrect.inflate(1.2), focusPaint);
    }
  }
}

/// Core Apple Liquid Glass surface container with multi-layer optical body,
/// prismatic Fresnel rim, pointer-reactive light, and optional real-time
/// backdrop blur.
///
/// Inline buttons and pills on uniform surfaces keep [useBackdropBlur] `false`
/// by default to avoid 10+ redundant per-frame GPU framebuffer readbacks while
/// preserving the full optical glass sheen; floating overlays over scrolled
/// content can enable [useBackdropBlur] selectively.
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
    this.tone = LiquidGlassTone.clear,
    this.blurSigma = 16.0,
    this.useBackdropBlur = false,
    this.padding,
    this.hovered = false,
    this.pressed = false,
    this.focused = false,
    this.enabled = true,
    this.pointerAlignment,
    this.rippleProgress = 0.0,
    this.elevation = 0.85,
    this.clearFactor = 1.0,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final LiquidGlassTone tone;
  final double blurSigma;
  final bool useBackdropBlur;
  final EdgeInsetsGeometry? padding;
  final bool hovered;
  final bool pressed;
  final bool focused;
  final bool enabled;
  final Alignment? pointerAlignment;
  final double rippleProgress;
  final double elevation;
  final double clearFactor;

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final content = padding == null
        ? child
        : Padding(padding: padding!, child: child);

    Widget glassBody = CustomPaint(
      painter: _LiquidGlassBodyPainter(
        borderRadius: borderRadius,
        tone: tone,
        ot: ot,
        isDark: isDark,
        hovered: hovered,
        pressed: pressed,
        enabled: enabled,
        pointerAlignment: pointerAlignment,
        rippleProgress: rippleProgress,
        clearFactor: clearFactor,
      ),
      foregroundPainter: _LiquidGlassRimPainter(
        borderRadius: borderRadius,
        tone: tone,
        ot: ot,
        isDark: isDark,
        hovered: hovered,
        focused: focused,
        enabled: enabled,
      ),
      child: content,
    );

    if (useBackdropBlur && blurSigma > 0.5) {
      glassBody = BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: blurSigma,
          sigmaY: blurSigma,
          tileMode: ui.TileMode.clamp,
        ),
        child: glassBody,
      );
    }

    return CustomPaint(
      painter: _LiquidGlassShadowPainter(
        borderRadius: borderRadius,
        tone: tone,
        ot: ot,
        isDark: isDark,
        elevation: elevation,
        hovered: hovered,
        pressed: pressed,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: glassBody,
      ),
    );
  }
}

class _LiquidGlassShadowPainter extends CustomPainter {
  const _LiquidGlassShadowPainter({
    required this.borderRadius,
    required this.tone,
    required this.ot,
    required this.isDark,
    required this.elevation,
    required this.hovered,
    required this.pressed,
  });

  final BorderRadius borderRadius;
  final LiquidGlassTone tone;
  final OnetakeTheme ot;
  final bool isDark;
  final double elevation;
  final bool hovered;
  final bool pressed;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = borderRadius.toRRect(Offset.zero & size);
    LiquidGlassPainter.paintOuterShadows(
      canvas,
      rrect,
      tone: tone,
      ot: ot,
      isDark: isDark,
      elevation: elevation,
      hovered: hovered,
      pressed: pressed,
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassShadowPainter oldDelegate) =>
      borderRadius != oldDelegate.borderRadius ||
      tone != oldDelegate.tone ||
      ot != oldDelegate.ot ||
      isDark != oldDelegate.isDark ||
      elevation != oldDelegate.elevation ||
      hovered != oldDelegate.hovered ||
      pressed != oldDelegate.pressed;
}

class _LiquidGlassBodyPainter extends CustomPainter {
  const _LiquidGlassBodyPainter({
    required this.borderRadius,
    required this.tone,
    required this.ot,
    required this.isDark,
    required this.hovered,
    required this.pressed,
    required this.enabled,
    required this.pointerAlignment,
    required this.rippleProgress,
    required this.clearFactor,
  });

  final BorderRadius borderRadius;
  final LiquidGlassTone tone;
  final OnetakeTheme ot;
  final bool isDark;
  final bool hovered;
  final bool pressed;
  final bool enabled;
  final Alignment? pointerAlignment;
  final double rippleProgress;
  final double clearFactor;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = borderRadius.toRRect(Offset.zero & size);
    LiquidGlassPainter.paintGlassBody(
      canvas,
      rrect,
      tone: tone,
      ot: ot,
      isDark: isDark,
      hovered: hovered,
      pressed: pressed,
      enabled: enabled,
      pointerAlignment: pointerAlignment,
      rippleProgress: rippleProgress,
      clearFactor: clearFactor,
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassBodyPainter oldDelegate) =>
      borderRadius != oldDelegate.borderRadius ||
      tone != oldDelegate.tone ||
      ot != oldDelegate.ot ||
      isDark != oldDelegate.isDark ||
      hovered != oldDelegate.hovered ||
      pressed != oldDelegate.pressed ||
      enabled != oldDelegate.enabled ||
      pointerAlignment != oldDelegate.pointerAlignment ||
      rippleProgress != oldDelegate.rippleProgress ||
      clearFactor != oldDelegate.clearFactor;
}

class _LiquidGlassRimPainter extends CustomPainter {
  const _LiquidGlassRimPainter({
    required this.borderRadius,
    required this.tone,
    required this.ot,
    required this.isDark,
    required this.hovered,
    required this.focused,
    required this.enabled,
  });

  final BorderRadius borderRadius;
  final LiquidGlassTone tone;
  final OnetakeTheme ot;
  final bool isDark;
  final bool hovered;
  final bool focused;
  final bool enabled;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = borderRadius.toRRect(Offset.zero & size);
    LiquidGlassPainter.paintPrismaticRim(
      canvas,
      rrect,
      tone: tone,
      ot: ot,
      isDark: isDark,
      hovered: hovered,
      focused: focused,
      enabled: enabled,
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassRimPainter oldDelegate) =>
      borderRadius != oldDelegate.borderRadius ||
      tone != oldDelegate.tone ||
      ot != oldDelegate.ot ||
      isDark != oldDelegate.isDark ||
      hovered != oldDelegate.hovered ||
      focused != oldDelegate.focused ||
      enabled != oldDelegate.enabled;
}

/// Interactive tactile Apple Liquid Glass pill button with cursor-tracking
/// specular light and Q-bounce jelly press rebound.
class LiquidGlassButton extends StatefulWidget {
  const LiquidGlassButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.trailingIcon,
    this.tone = LiquidGlassTone.clear,
    this.tooltip,
    this.height = 38,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
    this.blurSigma = 16.0,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final IconData? trailingIcon;
  final LiquidGlassTone tone;
  final String? tooltip;
  final double height;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;
  final double blurSigma;

  @override
  State<LiquidGlassButton> createState() => _LiquidGlassButtonState();
}

class _LiquidGlassButtonState extends State<LiquidGlassButton> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;
  Alignment? _pointerAlignment;

  bool get _enabled => widget.onPressed != null;

  void _updatePointer(Offset localPosition, Size size) {
    if (size.isEmpty) return;
    final nx = (localPosition.dx / size.width) * 2.0 - 1.0;
    final ny = (localPosition.dy / size.height) * 2.0 - 1.0;
    final next = Alignment(nx.clamp(-1.0, 1.0), ny.clamp(-1.0, 1.0));
    if (_pointerAlignment == null ||
        (_pointerAlignment!.x - next.x).abs() > 0.025 ||
        (_pointerAlignment!.y - next.y).abs() > 0.025) {
      setState(() => _pointerAlignment = next);
    }
  }

  void _activate() {
    if (_enabled) {
      widget.onPressed!();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final fg = LiquidGlassPainter.foregroundFor(
      widget.tone,
      ot,
      isDark,
      enabled: _enabled,
    );

    final scale = reduced
        ? 1.0
        : _pressed
        ? 0.945
        : (_hovered && _enabled ? 1.022 : 1.0);

    Widget button = FocusableActionDetector(
      enabled: _enabled,
      onShowFocusHighlight: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _activate();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        enabled: _enabled,
        label: widget.label,
        child: MouseRegion(
          cursor: _enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (event) {
            setState(() => _hovered = true);
            final box = context.findRenderObject() as RenderBox?;
            if (box != null && box.hasSize) {
              _updatePointer(event.localPosition, box.size);
            }
          },
          onHover: (event) {
            final box = context.findRenderObject() as RenderBox?;
            if (box != null && box.hasSize) {
              _updatePointer(event.localPosition, box.size);
            }
          },
          onExit: (_) {
            setState(() {
              _hovered = false;
              _pressed = false;
              _pointerAlignment = null;
            });
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) {
              if (!_enabled) return;
              final box = context.findRenderObject() as RenderBox?;
              if (box != null && box.hasSize) {
                _updatePointer(event.localPosition, box.size);
              }
              setState(() => _pressed = true);
            },
            onPointerUp: (_) {
              if (_pressed) setState(() => _pressed = false);
            },
            onPointerCancel: (_) {
              if (_pressed) setState(() => _pressed = false);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _enabled ? _activate : null,
              child: AnimatedScale(
                scale: scale,
                duration: reduced
                    ? Duration.zero
                    : (_pressed
                          ? const Duration(milliseconds: 85)
                          : const Duration(milliseconds: 340)),
                curve: _pressed
                    ? Curves.easeOutCubic
                    : LiquidSpringCurve.buttonRebound,
                child: LiquidGlassSurface(
                  borderRadius: widget.borderRadius,
                  tone: widget.tone,
                  blurSigma: widget.blurSigma,
                  hovered: _hovered && _enabled,
                  pressed: _pressed && _enabled,
                  focused: _focused && _enabled,
                  enabled: _enabled,
                  pointerAlignment: _pointerAlignment,
                  elevation: widget.tone == LiquidGlassTone.primary
                      ? 1.05
                      : 0.78,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: widget.height),
                    child: Padding(
                      padding: widget.padding,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (widget.icon != null) ...[
                            Icon(widget.icon, size: 17.5, color: fg),
                            const SizedBox(width: 7),
                          ],
                          Flexible(
                            child: Text(
                              widget.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontFamilyFallback: OnetakeTheme.sansFallback,
                                fontSize: 13.5,
                                fontWeight:
                                    widget.tone == LiquidGlassTone.primary
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                letterSpacing: -0.1,
                                color: fg,
                              ),
                            ),
                          ),
                          if (widget.trailingIcon != null) ...[
                            const SizedBox(width: 5),
                            Icon(widget.trailingIcon, size: 16, color: fg),
                          ],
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

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      button = Tooltip(message: widget.tooltip!, child: button);
    }
    return button;
  }
}

/// Circular or squircle Apple Liquid Glass icon button with cursor-tracking
/// optical highlight and Q-bounce jelly press rebound.
class LiquidGlassIconButton extends StatefulWidget {
  const LiquidGlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.semanticLabel,
    this.tone = LiquidGlassTone.clear,
    this.active = false,
    this.size = 36,
    this.borderRadius,
    this.blurSigma = 14.0,
    this.elevation = 0.65,
    this.bare = false,
  });

  final Widget icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final String? semanticLabel;
  final LiquidGlassTone tone;
  final bool active;
  final double size;
  final BorderRadius? borderRadius;
  final double blurSigma;
  final double elevation;

  /// When true, renders ultra-subtle glass at rest and blooms into full
  /// Liquid Glass on hover/press (ideal inside a [LiquidGlassDock] or list row).
  final bool bare;

  @override
  State<LiquidGlassIconButton> createState() => _LiquidGlassIconButtonState();
}

class _LiquidGlassIconButtonState extends State<LiquidGlassIconButton> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;
  Alignment? _pointerAlignment;

  bool get _enabled => widget.onPressed != null;

  void _updatePointer(Offset localPosition, Size size) {
    if (size.isEmpty) return;
    final nx = (localPosition.dx / size.width) * 2.0 - 1.0;
    final ny = (localPosition.dy / size.height) * 2.0 - 1.0;
    final next = Alignment(nx.clamp(-1.0, 1.0), ny.clamp(-1.0, 1.0));
    if (_pointerAlignment == null ||
        (_pointerAlignment!.x - next.x).abs() > 0.04 ||
        (_pointerAlignment!.y - next.y).abs() > 0.04) {
      setState(() => _pointerAlignment = next);
    }
  }

  void _activate() {
    if (_enabled) {
      widget.onPressed!();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final effectiveTone = widget.active ? LiquidGlassTone.tinted : widget.tone;
    final radius =
        widget.borderRadius ?? const BorderRadius.all(Radius.circular(999));

    final scale = reduced
        ? 1.0
        : _pressed
        ? 0.90
        : (_hovered && _enabled ? 1.055 : 1.0);

    final showGlassShell =
        !widget.bare || _hovered || _pressed || _focused || widget.active;

    final fg = widget.active
        ? ot.accent
        : (_hovered ? ot.ink : ot.mute).withValues(
            alpha: _enabled ? 1.0 : 0.42,
          );

    Widget core = SizedBox(
      width: widget.size,
      height: widget.size,
      child: Center(
        child: IconTheme.merge(
          data: IconThemeData(size: 18.5, color: fg),
          child: widget.icon,
        ),
      ),
    );

    if (showGlassShell) {
      core = LiquidGlassSurface(
        borderRadius: radius,
        tone: effectiveTone,
        blurSigma: widget.blurSigma,
        hovered: _hovered && _enabled,
        pressed: _pressed && _enabled,
        focused: _focused && _enabled,
        enabled: _enabled,
        pointerAlignment: _pointerAlignment,
        elevation: widget.bare ? 0.35 : widget.elevation,
        child: core,
      );
    }

    Widget button = FocusableActionDetector(
      enabled: _enabled,
      onShowFocusHighlight: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _activate();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        enabled: _enabled,
        label: widget.semanticLabel ?? widget.tooltip,
        child: MouseRegion(
          cursor: _enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (event) {
            setState(() => _hovered = true);
            _updatePointer(event.localPosition, Size.square(widget.size));
          },
          onHover: (event) {
            _updatePointer(event.localPosition, Size.square(widget.size));
          },
          onExit: (_) {
            setState(() {
              _hovered = false;
              _pressed = false;
              _pointerAlignment = null;
            });
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) {
              if (!_enabled) return;
              _updatePointer(event.localPosition, Size.square(widget.size));
              setState(() => _pressed = true);
            },
            onPointerUp: (_) {
              if (_pressed) setState(() => _pressed = false);
            },
            onPointerCancel: (_) {
              if (_pressed) setState(() => _pressed = false);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _enabled ? _activate : null,
              child: AnimatedScale(
                scale: scale,
                duration: reduced
                    ? Duration.zero
                    : (_pressed
                          ? const Duration(milliseconds: 80)
                          : const Duration(milliseconds: 320)),
                curve: _pressed
                    ? Curves.easeOutCubic
                    : LiquidSpringCurve.buttonRebound,
                child: core,
              ),
            ),
          ),
        ),
      ),
    );

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      button = Tooltip(message: widget.tooltip!, child: button);
    }
    return button;
  }
}

/// Floating Apple Liquid Glass capsule dock for grouping compact toolbar
/// icon buttons (e.g. the sidebar utility dock).
class LiquidGlassDock extends StatefulWidget {
  const LiquidGlassDock({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    this.borderRadius = const BorderRadius.all(Radius.circular(18)),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;

  @override
  State<LiquidGlassDock> createState() => _LiquidGlassDockState();
}

class _LiquidGlassDockState extends State<LiquidGlassDock> {
  bool _hovered = false;
  Alignment? _pointerAlignment;

  void _updatePointer(Offset localPosition, Size size) {
    if (size.isEmpty) return;
    final nx = (localPosition.dx / size.width) * 2.0 - 1.0;
    final ny = (localPosition.dy / size.height) * 2.0 - 1.0;
    final next = Alignment(nx.clamp(-1.0, 1.0), ny.clamp(-1.0, 1.0));
    if (_pointerAlignment == null ||
        (_pointerAlignment!.x - next.x).abs() > 0.03 ||
        (_pointerAlignment!.y - next.y).abs() > 0.03) {
      setState(() => _pointerAlignment = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (event) {
        setState(() => _hovered = true);
        final box = context.findRenderObject() as RenderBox?;
        if (box != null && box.hasSize) {
          _updatePointer(event.localPosition, box.size);
        }
      },
      onHover: (event) {
        final box = context.findRenderObject() as RenderBox?;
        if (box != null && box.hasSize) {
          _updatePointer(event.localPosition, box.size);
        }
      },
      onExit: (_) {
        setState(() {
          _hovered = false;
          _pointerAlignment = null;
        });
      },
      child: LiquidGlassSurface(
        borderRadius: widget.borderRadius,
        blurSigma: 20.0,
        hovered: _hovered,
        pointerAlignment: _pointerAlignment,
        elevation: 0.80,
        padding: widget.padding,
        child: widget.child,
      ),
    );
  }
}

/// Interactive Liquid Glass row/card button (e.g. sidebar Settings / Widget
/// trigger rows) with smooth hover glass bloom and tactile jelly press.
class LiquidGlassRowButton extends StatefulWidget {
  const LiquidGlassRowButton({
    super.key,
    required this.leading,
    required this.title,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.active = false,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
  });

  final Widget leading;
  final Widget title;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;
  final bool active;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;

  @override
  State<LiquidGlassRowButton> createState() => _LiquidGlassRowButtonState();
}

class _LiquidGlassRowButtonState extends State<LiquidGlassRowButton> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;
  Alignment? _pointerAlignment;

  bool get _canTap => widget.enabled && widget.onTap != null;

  void _updatePointer(Offset localPosition, Size size) {
    if (size.isEmpty) return;
    final nx = (localPosition.dx / size.width) * 2.0 - 1.0;
    final ny = (localPosition.dy / size.height) * 2.0 - 1.0;
    final next = Alignment(nx.clamp(-1.0, 1.0), ny.clamp(-1.0, 1.0));
    if (_pointerAlignment == null ||
        (_pointerAlignment!.x - next.x).abs() > 0.03 ||
        (_pointerAlignment!.y - next.y).abs() > 0.03) {
      setState(() => _pointerAlignment = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final scale = reduced
        ? 1.0
        : _pressed
        ? 0.965
        : (_hovered && _canTap ? 1.012 : 1.0);
    final fg = widget.enabled ? ot.ink : ot.mute.withValues(alpha: 0.45);
    final iconColor = widget.active
        ? ot.accent
        : (widget.enabled ? (_hovered ? ot.ink : ot.mute) : ot.mute.withValues(alpha: 0.4));

    return FocusableActionDetector(
      enabled: _canTap,
      onShowFocusHighlight: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            if (_canTap) widget.onTap!();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        enabled: _canTap,
        child: MouseRegion(
          cursor: _canTap
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (event) {
            setState(() => _hovered = true);
            final box = context.findRenderObject() as RenderBox?;
            if (box != null && box.hasSize) {
              _updatePointer(event.localPosition, box.size);
            }
          },
          onHover: (event) {
            final box = context.findRenderObject() as RenderBox?;
            if (box != null && box.hasSize) {
              _updatePointer(event.localPosition, box.size);
            }
          },
          onExit: (_) {
            setState(() {
              _hovered = false;
              _pressed = false;
              _pointerAlignment = null;
            });
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) {
              if (!_canTap) return;
              final box = context.findRenderObject() as RenderBox?;
              if (box != null && box.hasSize) {
                _updatePointer(event.localPosition, box.size);
              }
              setState(() => _pressed = true);
            },
            onPointerUp: (_) {
              if (_pressed) setState(() => _pressed = false);
            },
            onPointerCancel: (_) {
              if (_pressed) setState(() => _pressed = false);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _canTap ? widget.onTap : null,
              child: AnimatedScale(
                scale: scale,
                duration: reduced
                    ? Duration.zero
                    : (_pressed
                          ? const Duration(milliseconds: 80)
                          : const Duration(milliseconds: 320)),
                curve: _pressed
                    ? Curves.easeOutCubic
                    : LiquidSpringCurve.buttonRebound,
                child: LiquidGlassSurface(
                  borderRadius: widget.borderRadius,
                  tone: widget.active
                      ? LiquidGlassTone.tinted
                      : LiquidGlassTone.clear,
                  blurSigma: 16.0,
                  hovered: _hovered && _canTap,
                  pressed: _pressed && _canTap,
                  focused: _focused && _canTap,
                  enabled: widget.enabled,
                  pointerAlignment: _pointerAlignment,
                  elevation: _hovered || widget.active ? 0.72 : 0.42,
                  padding: widget.padding,
                  child: Row(
                    children: [
                      IconTheme.merge(
                        data: IconThemeData(size: 18.5, color: iconColor),
                        child: widget.leading,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DefaultTextStyle.merge(
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: widget.active
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: fg,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          child: widget.title,
                        ),
                      ),
                      if (widget.trailing != null) ...[
                        const SizedBox(width: 6),
                        IconTheme.merge(
                          data: IconThemeData(size: 18, color: iconColor),
                          child: widget.trailing!,
                        ),
                      ],
                    ],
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
