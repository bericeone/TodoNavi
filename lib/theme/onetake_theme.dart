import 'package:flutter/material.dart';

import '../domain/appearance.dart';

/// Component-level visual craft tokens inspired by `feitangyuan/onetake`.
///
/// Derived dynamically from the active 9-token [ThemePalette] so custom user
/// themes and native Windows widget syncing remain 100% compatible.
@immutable
class OnetakeTheme extends ThemeExtension<OnetakeTheme> {
  const OnetakeTheme({
    required this.ground,
    required this.deepSurface,
    required this.cardSurface,
    required this.hairline,
    required this.hairlineStrong,
    required this.ink,
    required this.mute,
    required this.accent,
    required this.accentSoft,
    required this.accentGlow,
    required this.success,
    required this.warning,
    required this.error,
    required this.errorSoft,
    required this.primaryActionBg,
    required this.primaryActionFg,
    required this.cardShadows,
    required this.monoStyle,
  });

  final Color ground;
  final Color deepSurface;
  final Color cardSurface;
  final Color hairline;
  final Color hairlineStrong;
  final Color ink;
  final Color mute;
  final Color accent;
  final Color accentSoft;
  final Color accentGlow;
  final Color success;
  final Color warning;
  final Color error;
  final Color errorSoft;
  final Color primaryActionBg;
  final Color primaryActionFg;
  final List<BoxShadow> cardShadows;
  final TextStyle monoStyle;

  static const Duration tickDuration = Duration(milliseconds: 250);
  static const Duration pressDuration = Duration(milliseconds: 110);
  static const Duration glowDuration = Duration(milliseconds: 180);

  static const List<String> sansFallback = <String>[
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'Segoe UI',
  ];

  static const List<String> monoFallback = <String>[
    'Cascadia Mono',
    'Consolas',
    'Microsoft YaHei UI',
  ];

  static Color readableOn(Color background) {
    final luminance = background.computeLuminance();
    return (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05)
        ? Colors.black
        : Colors.white;
  }

  factory OnetakeTheme.fromPalette(
    Brightness brightness,
    ThemePalette palette,
  ) {
    final isDark = brightness == Brightness.dark;
    final ground = palette['background'];
    final card = palette['surface'];
    final border = palette['border'];
    final ink = palette['primaryText'];
    final mute = palette['secondaryText'];
    final accent = palette['accent'];
    final error = palette['error'];

    final deep = isDark
        ? Color.lerp(ground, Colors.black, 0.36)!
        : Color.lerp(ground, border, 0.36)!;
    final hairlineStrong = Color.lerp(border, ink, isDark ? 0.18 : 0.14)!;

    // Signature onetake button contrast: ink pill on light warm tabletop,
    // luminous accent pill on dark dusk surfaces.
    final primaryActionBg = isDark ? accent : ink;
    final primaryActionFg = readableOn(primaryActionBg);

    return OnetakeTheme(
      ground: ground,
      deepSurface: deep,
      cardSurface: card,
      hairline: border,
      hairlineStrong: hairlineStrong,
      ink: ink,
      mute: mute,
      accent: accent,
      accentSoft: accent.withValues(alpha: isDark ? 0.17 : 0.10),
      accentGlow: accent.withValues(alpha: isDark ? 0.30 : 0.22),
      success: palette['success'],
      warning: palette['warning'],
      error: error,
      errorSoft: error.withValues(alpha: isDark ? 0.18 : 0.10),
      primaryActionBg: primaryActionBg,
      primaryActionFg: primaryActionFg,
      cardShadows: [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.44 : 0.07),
          blurRadius: isDark ? 24 : 18,
          spreadRadius: -10,
          offset: const Offset(0, 8),
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.20 : 0.03),
          blurRadius: 3,
          offset: const Offset(0, 1),
        ),
      ],
      monoStyle: TextStyle(
        fontFamily: 'GeistMono',
        fontFamilyFallback: monoFallback,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: mute,
      ),
    );
  }

  static OnetakeTheme of(BuildContext context) {
    final ext = Theme.of(context).extension<OnetakeTheme>();
    if (ext != null) return ext;
    final brightness = Theme.of(context).brightness;
    return OnetakeTheme.fromPalette(
      brightness,
      brightness == Brightness.dark ? ThemePalette.dark : ThemePalette.light,
    );
  }

  @override
  OnetakeTheme copyWith({
    Color? ground,
    Color? deepSurface,
    Color? cardSurface,
    Color? hairline,
    Color? hairlineStrong,
    Color? ink,
    Color? mute,
    Color? accent,
    Color? accentSoft,
    Color? accentGlow,
    Color? success,
    Color? warning,
    Color? error,
    Color? errorSoft,
    Color? primaryActionBg,
    Color? primaryActionFg,
    List<BoxShadow>? cardShadows,
    TextStyle? monoStyle,
  }) => OnetakeTheme(
    ground: ground ?? this.ground,
    deepSurface: deepSurface ?? this.deepSurface,
    cardSurface: cardSurface ?? this.cardSurface,
    hairline: hairline ?? this.hairline,
    hairlineStrong: hairlineStrong ?? this.hairlineStrong,
    ink: ink ?? this.ink,
    mute: mute ?? this.mute,
    accent: accent ?? this.accent,
    accentSoft: accentSoft ?? this.accentSoft,
    accentGlow: accentGlow ?? this.accentGlow,
    success: success ?? this.success,
    warning: warning ?? this.warning,
    error: error ?? this.error,
    errorSoft: errorSoft ?? this.errorSoft,
    primaryActionBg: primaryActionBg ?? this.primaryActionBg,
    primaryActionFg: primaryActionFg ?? this.primaryActionFg,
    cardShadows: cardShadows ?? this.cardShadows,
    monoStyle: monoStyle ?? this.monoStyle,
  );

  @override
  OnetakeTheme lerp(covariant ThemeExtension<OnetakeTheme>? other, double t) {
    if (other is! OnetakeTheme) return this;
    return OnetakeTheme(
      ground: Color.lerp(ground, other.ground, t) ?? ground,
      deepSurface: Color.lerp(deepSurface, other.deepSurface, t) ?? deepSurface,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t) ?? cardSurface,
      hairline: Color.lerp(hairline, other.hairline, t) ?? hairline,
      hairlineStrong:
          Color.lerp(hairlineStrong, other.hairlineStrong, t) ?? hairlineStrong,
      ink: Color.lerp(ink, other.ink, t) ?? ink,
      mute: Color.lerp(mute, other.mute, t) ?? mute,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t) ?? accentSoft,
      accentGlow: Color.lerp(accentGlow, other.accentGlow, t) ?? accentGlow,
      success: Color.lerp(success, other.success, t) ?? success,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      error: Color.lerp(error, other.error, t) ?? error,
      errorSoft: Color.lerp(errorSoft, other.errorSoft, t) ?? errorSoft,
      primaryActionBg:
          Color.lerp(primaryActionBg, other.primaryActionBg, t) ??
          primaryActionBg,
      primaryActionFg:
          Color.lerp(primaryActionFg, other.primaryActionFg, t) ??
          primaryActionFg,
      cardShadows: t < 0.5 ? cardShadows : other.cardShadows,
      monoStyle: TextStyle.lerp(monoStyle, other.monoStyle, t) ?? monoStyle,
    );
  }
}
