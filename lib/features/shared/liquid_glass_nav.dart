import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'liquid_glass.dart';

/// Inherited scope allowing [OnetakeSelectableTile] items inside a
/// [LiquidGlassNavTrack] to drive a single continuous gliding Liquid Glass
/// selection capsule instead of snapping on/off per row.
class LiquidGlassNavScope extends InheritedWidget {
  const LiquidGlassNavScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final LiquidGlassNavTrackState controller;

  static LiquidGlassNavTrackState? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<LiquidGlassNavScope>()
      ?.controller;

  @override
  bool updateShouldNotify(covariant LiquidGlassNavScope oldWidget) =>
      controller != oldWidget.controller;
}

/// Moves a shared glass selection indicator between sidebar rows.
class LiquidGlassNavTrack extends StatefulWidget {
  const LiquidGlassNavTrack({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    this.duration = const Duration(milliseconds: 320),
  });

  final Widget child;
  final BorderRadius borderRadius;
  final Duration duration;

  @override
  State<LiquidGlassNavTrack> createState() => LiquidGlassNavTrackState();
}

class LiquidGlassNavTrackState extends State<LiquidGlassNavTrack>
    with SingleTickerProviderStateMixin {
  final GlobalKey _stackKey = GlobalKey();
  late final AnimationController _glide = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  static const LiquidSpringCurve _glideCurve = LiquidSpringCurve(
    damping: 0.84,
    stiffness: 9.5,
  );

  GlobalKey? _activeItemKey;
  Rect? _fromRect;
  Rect? _toRect;
  bool _pendingMeasure = false;
  bool _animateNextMeasurement = false;
  bool _activeHovered = false;
  Alignment? _activePointer;

  @override
  void didUpdateWidget(covariant LiquidGlassNavTrack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _glide.duration = widget.duration;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _glide.isAnimating) {
      _glide.value = 1;
    }
  }

  @override
  void dispose() {
    _glide.dispose();
    super.dispose();
  }

  /// Called by the currently selected [OnetakeSelectableTile] to register its
  /// layout anchor key.
  void registerSelected(
    GlobalKey itemKey, {
    required bool hovered,
    required Alignment? pointerAlignment,
  }) {
    final changed = _activeItemKey != itemKey;
    _activeItemKey = itemKey;
    if (changed || _toRect == null) {
      _activeHovered = hovered;
      _activePointer = pointerAlignment;
      _scheduleMeasure(animate: changed && _toRect != null);
    }
  }

  /// Called when a previously selected tile unmounts or becomes deselected.
  void unregisterSelected(GlobalKey itemKey) {
    if (_activeItemKey == itemKey) {
      _activeItemKey = null;
      _scheduleMeasure();
    }
  }

  /// Syncs live hover and pointer specular coordinates from the active tile.
  void updateActivePointer(
    GlobalKey itemKey, {
    required bool hovered,
    required Alignment? pointerAlignment,
  }) {
    if (_activeItemKey != itemKey) return;
    if (_activeHovered == hovered && _activePointer == pointerAlignment) return;
    setState(() {
      _activeHovered = hovered;
      _activePointer = pointerAlignment;
    });
  }

  void _scheduleMeasure({bool animate = false}) {
    _animateNextMeasurement |= animate;
    if (_pendingMeasure) return;
    _pendingMeasure = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingMeasure = false;
      if (!mounted) return;
      final animate = _animateNextMeasurement;
      _animateNextMeasurement = false;
      _measureActive(animate: animate);
    });
  }

  void _measureActive({required bool animate}) {
    final key = _activeItemKey;
    if (key == null) {
      if (_toRect != null) {
        _glide.stop();
        setState(() {
          _fromRect = null;
          _toRect = null;
        });
      }
      return;
    }
    final stackBox = _stackKey.currentContext?.findRenderObject();
    final itemBox = key.currentContext?.findRenderObject();
    if (stackBox is! RenderBox ||
        itemBox is! RenderBox ||
        !stackBox.hasSize ||
        !itemBox.hasSize ||
        !stackBox.attached ||
        !itemBox.attached) {
      return;
    }

    final topLeft = itemBox.localToGlobal(Offset.zero, ancestor: stackBox);
    final measured = topLeft & itemBox.size;
    if (_toRect != null &&
        (_toRect!.left - measured.left).abs() < 0.5 &&
        (_toRect!.top - measured.top).abs() < 0.5 &&
        (_toRect!.height - measured.height).abs() < 0.5 &&
        (_toRect!.width - measured.width).abs() < 0.5) {
      return;
    }

    final reduced = MediaQuery.disableAnimationsOf(context);
    if (!animate || reduced || _toRect == null) {
      setState(() {
        _fromRect = measured;
        _toRect = measured;
        _glide.value = 1.0;
      });
      return;
    }

    final start = _computeVisualRect(_glide.value);
    setState(() {
      _fromRect = start;
      _toRect = measured;
    });
    _glide.forward(from: 0.0);
  }

  Rect _computeVisualRect(double rawT) {
    final from = _fromRect!;
    final to = _toRect!;
    if (rawT >= 0.999) return to;

    final springT = _glideCurve.transform(rawT.clamp(0.0, 1.0));
    final baseTop = ui.lerpDouble(from.top, to.top, springT)!;
    final baseLeft = ui.lerpDouble(from.left, to.left, springT)!;
    final baseW = ui.lerpDouble(from.width, to.width, springT)!;
    final baseH = ui.lerpDouble(from.height, to.height, springT)!;

    // Velocity-driven liquid stretch: gently elongates along travel direction
    // and narrows horizontally mid-flight like a gliding liquid glass capsule.
    final dy = to.top - from.top;
    final travelFactor = (dy.abs() / 240.0).clamp(0.0, 1.0);
    final bell = math.sin(math.pi * rawT.clamp(0.0, 1.0));
    final stretchH = bell * 7.0 * travelFactor;
    final pinchW = bell * 2.0 * travelFactor;

    final liveLeft = baseLeft + pinchW * 0.5;
    final liveW = math.max(24.0, baseW - pinchW);
    final liveH = baseH + stretchH;
    // Trailing edge lags slightly behind leading edge for authentic momentum.
    final liveTop = dy >= 0
        ? baseTop - stretchH * 0.65
        : baseTop - stretchH * 0.35;

    return Rect.fromLTWH(liveLeft, liveTop, liveW, liveH);
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);

    if (_activeItemKey != null) _scheduleMeasure();

    return LiquidGlassNavScope(
      controller: this,
      child: Stack(
        key: _stackKey,
        clipBehavior: Clip.none,
        children: [
          if (_fromRect != null && _toRect != null)
            AnimatedBuilder(
              animation: _glide,
              builder: (context, _) {
                final t = reduced ? 1.0 : _glide.value;
                final rect = _computeVisualRect(t);
                final glideBell = t > 0 && t < 1 ? math.sin(math.pi * t) : 0.0;
                final pointer = glideBell > 0
                    ? Alignment.lerp(
                        _activePointer ?? Alignment.center,
                        Alignment(
                          0,
                          _toRect!.top >= _fromRect!.top ? 0.45 : -0.45,
                        ),
                        glideBell,
                      )
                    : _activePointer;

                return Positioned(
                  left: rect.left,
                  top: rect.top,
                  width: rect.width,
                  height: rect.height,
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: LiquidGlassSurface(
                        borderRadius: widget.borderRadius,
                        hovered: _activeHovered,
                        pointerAlignment: pointer,
                        clearFactor: 0.66,
                        elevation: 0.42 + glideBell * 0.16,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                );
              },
            ),
          NotificationListener<SizeChangedLayoutNotification>(
            onNotification: (_) {
              _scheduleMeasure();
              return false;
            },
            child: SizeChangedLayoutNotifier(child: widget.child),
          ),
        ],
      ),
    );
  }
}
