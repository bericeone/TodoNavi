import 'package:flutter/material.dart';

/// Supplemental desktop hints share palette colors and a deliberate hover delay.
TooltipThemeData desktopTooltipTheme(ColorScheme scheme) => TooltipThemeData(
  waitDuration: const Duration(milliseconds: 520),
  exitDuration: const Duration(milliseconds: 100),
  showDuration: const Duration(seconds: 5),
  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
  margin: const EdgeInsets.all(8),
  textStyle: TextStyle(
    color: scheme.onSurface,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.35,
  ),
  decoration: BoxDecoration(
    color: scheme.surface,
    borderRadius: BorderRadius.circular(9),
    border: Border.all(color: scheme.outlineVariant),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(
          alpha: scheme.brightness == Brightness.dark ? 0.45 : 0.10,
        ),
        blurRadius: 16,
        spreadRadius: -4,
        offset: const Offset(0, 6),
      ),
    ],
  ),
);
