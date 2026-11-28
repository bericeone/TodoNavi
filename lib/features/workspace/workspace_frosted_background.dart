import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../domain/appearance.dart';

typedef _FrostedPalette = ({
  Color ground,
  Color surface,
  Color accent,
  bool dark,
});

/// An in-app frosted material rendered to a small, reusable texture per theme.
class WorkspaceFrostedBackground extends StatefulWidget {
  const WorkspaceFrostedBackground({
    super.key,
    required this.palette,
    required this.brightness,
    required this.child,
  });

  final ThemePalette palette;
  final Brightness brightness;
  final Widget child;

  @override
  State<WorkspaceFrostedBackground> createState() =>
      _WorkspaceFrostedBackgroundState();
}

class _WorkspaceFrostedBackgroundState
    extends State<WorkspaceFrostedBackground> {
  _FrostedPalette? _palette;
  ui.Image? _texture;
  bool _highContrast = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _highContrast = MediaQuery.highContrastOf(context);
    _updateTexture();
  }

  @override
  void didUpdateWidget(covariant WorkspaceFrostedBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateTexture();
  }

  void _updateTexture() {
    final theme = widget.palette;
    final _FrostedPalette? palette = _highContrast
        ? null
        : (
            ground: theme['background'],
            surface: theme['surface'],
            accent: theme['accent'],
            dark: widget.brightness == Brightness.dark,
          );
    if (palette == _palette) return;

    final texture = palette == null ? null : _renderFrost(palette);
    _texture?.dispose();
    _texture = texture;
    _palette = palette;
  }

  @override
  void dispose() {
    _texture?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: _texture == null
              ? ColoredBox(color: widget.palette['background'])
              : RawImage(
                  image: _texture,
                  debugImageLabel: 'Workspace frost',
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                ),
        ),
        widget.child,
      ],
    );
  }
}

ui.Image _renderFrost(_FrostedPalette palette) {
  const width = 320;
  const height = 200;
  const bounds = Rect.fromLTWH(0, 0, 320, 200);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, bounds);
  canvas.drawColor(palette.ground, BlendMode.src);

  // Blur the light sources at texture resolution, behind the matte veil.
  canvas.saveLayer(
    bounds,
    Paint()
      ..imageFilter = ui.ImageFilter.blur(
        sigmaX: 37,
        sigmaY: 30,
        tileMode: ui.TileMode.decal,
      ),
  );
  canvas.drawOval(
    const Rect.fromLTWH(113, -40, 286, 175),
    Paint()
      ..color = palette.accent.withValues(alpha: palette.dark ? 0.22 : 0.16),
  );
  canvas.drawOval(
    const Rect.fromLTWH(-88, 68, 276, 188),
    Paint()
      ..color = palette.surface.withValues(alpha: palette.dark ? 0.65 : 0.80),
  );
  canvas.restore();
  canvas.drawColor(
    palette.surface.withValues(alpha: palette.dark ? 0.15 : 0.32),
    BlendMode.srcOver,
  );

  final picture = recorder.endRecording();
  try {
    return picture.toImageSync(width, height);
  } finally {
    picture.dispose();
  }
}
