import 'package:flutter/material.dart';

import '../../theme/onetake_theme.dart';
import 'liquid_glass.dart';
import 'liquid_glass_nav.dart';
import 'onetake_motion.dart';

/// Tactile `OM.tick` crisp checkbox wrapper with a restrained confirmation pop.
///
/// Wraps Flutter's native [Checkbox] so keyboard focus, accessibility semantics,
/// and widget-test selectors (`find.byType(Checkbox)`) remain intact.
class OnetakeCheckbox extends StatefulWidget {
  const OnetakeCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool?>? onChanged;

  @override
  State<OnetakeCheckbox> createState() => _OnetakeCheckboxState();
}

class _OnetakeCheckboxState extends State<OnetakeCheckbox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );

  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(begin: 1.0, end: 0.90)
          .chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 28,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 0.90, end: 1.06)
          .chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 38,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 1.06, end: 1.0)
          .chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 34,
    ),
  ]).animate(_controller);

  @override
  void didUpdateWidget(covariant OnetakeCheckbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value &&
        !MediaQuery.disableAnimationsOf(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final box = Checkbox(
      value: widget.value,
      onChanged: widget.onChanged,
    );
    if (reduced) return box;
    return ScaleTransition(scale: _scale, child: box);
  }
}

/// Tactile `OM.press` subtle press-down wrapper (zero hover puffing or bounce).
class OnetakePressScale extends StatefulWidget {
  const OnetakePressScale({
    super.key,
    required this.child,
    this.scaleDown = 0.975,
    this.hoverScale = 1.0,
  });

  final Widget child;
  final double scaleDown;
  final double hoverScale;

  @override
  State<OnetakePressScale> createState() => _OnetakePressScaleState();
}

class _OnetakePressScaleState extends State<OnetakePressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced) return widget.child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (!_pressed) setState(() => _pressed = true);
      },
      onPointerUp: (_) {
        if (_pressed) setState(() => _pressed = false);
      },
      onPointerCancel: (_) {
        if (_pressed) setState(() => _pressed = false);
      },
      child: AnimatedScale(
        scale: _pressed ? widget.scaleDown.clamp(0.95, 0.995) : 1.0,
        duration: _pressed
            ? const Duration(milliseconds: 65)
            : const Duration(milliseconds: 160),
        curve: OnetakeSpringCurve.snappyBounce,
        child: widget.child,
      ),
    );
  }
}

/// Content-hugging `UIK.glowRing` soft focus ring for inputs and interactive fields.
class OnetakeFocusRing extends StatefulWidget {
  const OnetakeFocusRing({
    super.key,
    required this.child,
    this.borderRadius = 11,
  });

  final Widget child;
  final double borderRadius;

  @override
  State<OnetakeFocusRing> createState() => _OnetakeFocusRingState();
}

class _OnetakeFocusRingState extends State<OnetakeFocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      child: AnimatedContainer(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          boxShadow: _focused
              ? [
                  BoxShadow(
                    color: ot.accentGlow,
                    blurRadius: 2,
                    spreadRadius: 3.0,
                  ),
                ]
              : const [],
        ),
        child: widget.child,
      ),
    );
  }
}

/// Interactive sidebar/settings navigation tile with smooth hover glide and
/// calm accent indicator bar.
class OnetakeSelectableTile extends StatefulWidget {
  const OnetakeSelectableTile({
    super.key,
    required this.selected,
    required this.leadingIcon,
    required this.title,
    this.trailing,
    this.onTap,
  });

  final bool selected;
  final IconData leadingIcon;
  final String title;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  State<OnetakeSelectableTile> createState() => _OnetakeSelectableTileState();
}

class _OnetakeSelectableTileState extends State<OnetakeSelectableTile> {
  final GlobalKey _tileKey = GlobalKey();
  LiquidGlassNavTrackState? _navTrack;
  bool _hovered = false;
  Alignment? _pointerAlignment;

  void _updatePointer(Offset localPosition, Size size) {
    if (size.isEmpty) return;
    final nx = (localPosition.dx / size.width) * 2.0 - 1.0;
    final ny = (localPosition.dy / size.height) * 2.0 - 1.0;
    final next = Alignment(nx.clamp(-1.0, 1.0), ny.clamp(-1.0, 1.0));
    if (_pointerAlignment == null ||
        (_pointerAlignment!.x - next.x).abs() > 0.04 ||
        (_pointerAlignment!.y - next.y).abs() > 0.04) {
      setState(() => _pointerAlignment = next);
      if (widget.selected) {
        _navTrack?.updateActivePointer(
          _tileKey,
          hovered: _hovered,
          pointerAlignment: next,
        );
      }
    }
  }

  @override
  void dispose() {
    _navTrack?.unregisterSelected(_tileKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final active = widget.selected;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final navTrack = LiquidGlassNavScope.maybeOf(context);
    if (_navTrack != navTrack) {
      _navTrack?.unregisterSelected(_tileKey);
      _navTrack = navTrack;
    }

    if (navTrack != null) {
      if (active) {
        navTrack.registerSelected(
          _tileKey,
          hovered: _hovered,
          pointerAlignment: _pointerAlignment,
        );
      } else {
        navTrack.unregisterSelected(_tileKey);
      }
    }

    final targetIconColor = active
        ? ot.accent
        : _hovered
        ? ot.ink
        : ot.mute;
    final targetTextColor = active || _hovered ? ot.ink : ot.mute;
    final morphDuration = reduced
        ? Duration.zero
        : const Duration(milliseconds: 220);

    final tileContent = Stack(
      alignment: Alignment.centerLeft,
      children: [
        Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: ListTile(
            dense: true,
            visualDensity: const VisualDensity(vertical: -1.5),
            contentPadding: const EdgeInsets.only(left: 12, right: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            leading: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: targetIconColor),
              duration: morphDuration,
              curve: Curves.easeOutCubic,
              builder: (context, color, _) => Icon(
                widget.leadingIcon,
                size: 18,
                color: color ?? targetIconColor,
              ),
            ),
            title: AnimatedPadding(
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: OnetakeSpringCurve.snappyBounce,
              padding: EdgeInsets.only(left: (!active && _hovered) ? 2.5 : 0),
              child: AnimatedDefaultTextStyle(
                duration: morphDuration,
                curve: Curves.easeOutCubic,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontFamilyFallback: OnetakeTheme.sansFallback,
                  fontSize: 13.5,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: targetTextColor,
                ),
                child: Text(widget.title),
              ),
            ),
            trailing: widget.trailing,
            selected: active,
            onTap: widget.onTap,
          ),
        ),
        if (navTrack == null)
          Positioned(
            left: 0,
            top: 8,
            bottom: 8,
            child: AnimatedOpacity(
              opacity: active ? 1.0 : 0.0,
              duration: morphDuration,
              curve: Curves.easeOutCubic,
              child: AnimatedScale(
                scale: active ? 1.0 : 0.4,
                alignment: Alignment.centerLeft,
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                curve: LiquidSpringCurve.buttonRebound,
                child: Container(
                  width: 3,
                  decoration: BoxDecoration(
                    color: ot.accent,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    final showHoverPill = !active && _hovered;

    Widget surface;
    if (navTrack != null) {
      // Active glass capsule is rendered continuously by LiquidGlassNavTrack
      // underneath; inactive tiles fade a soft frosted pill on hover.
      surface = AnimatedContainer(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 170),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: showHoverPill
              ? (isDark
                    ? Colors.white.withValues(alpha: 0.07)
                    : Colors.white.withValues(alpha: 0.48))
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: showHoverPill
                ? (isDark
                      ? Colors.white.withValues(alpha: 0.14)
                      : Colors.white.withValues(alpha: 0.72))
                : Colors.transparent,
          ),
        ),
        child: tileContent,
      );
    } else {
      // Standalone fallback outside LiquidGlassNavTrack: smooth cross-fade.
      surface = Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: active ? 1.0 : 0.0,
                duration: morphDuration,
                curve: Curves.easeOutCubic,
                child: LiquidGlassSurface(
                  borderRadius: BorderRadius.circular(12),
                  tone: LiquidGlassTone.clear,
                  hovered: _hovered,
                  pointerAlignment: _pointerAlignment,
                  elevation: 0.52,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
          AnimatedContainer(
            duration: reduced ? Duration.zero : OnetakeMotion.selection,
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: showHoverPill
                  ? (isDark
                        ? Colors.white.withValues(alpha: 0.07)
                        : Colors.white.withValues(alpha: 0.48))
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: showHoverPill
                    ? (isDark
                          ? Colors.white.withValues(alpha: 0.14)
                          : Colors.white.withValues(alpha: 0.72))
                    : Colors.transparent,
              ),
            ),
            child: tileContent,
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: MouseRegion(
        // Keep the selection anchor outside the press-scale transform.
        key: _tileKey,
        onEnter: (event) {
          if (!_hovered) setState(() => _hovered = true);
          final box = context.findRenderObject() as RenderBox?;
          if (box != null && box.hasSize) {
            _updatePointer(event.localPosition, box.size);
          }
          if (active) {
            navTrack?.updateActivePointer(
              _tileKey,
              hovered: true,
              pointerAlignment: _pointerAlignment,
            );
          }
        },
        onHover: (event) {
          final box = context.findRenderObject() as RenderBox?;
          if (box != null && box.hasSize) {
            _updatePointer(event.localPosition, box.size);
          }
        },
        onExit: (_) {
          if (_hovered || _pointerAlignment != null) {
            setState(() {
              _hovered = false;
              _pointerAlignment = null;
            });
            if (active) {
              navTrack?.updateActivePointer(
                _tileKey,
                hovered: false,
                pointerAlignment: null,
              );
            }
          }
        },
        child: OnetakePressScale(scaleDown: 0.98, child: surface),
      ),
    );
  }
}

/// Interactive task row wrapper with smooth hover wash, subtle micro-glide,
/// and gentle press feedback without bounce.
class OnetakeInteractiveRow extends StatefulWidget {
  const OnetakeInteractiveRow({
    super.key,
    required this.selected,
    required this.focusActive,
    required this.onTap,
    required this.builder,
  });

  final bool selected;
  final bool focusActive;
  final VoidCallback onTap;
  final Widget Function(BuildContext context, bool hovered) builder;

  @override
  State<OnetakeInteractiveRow> createState() => _OnetakeInteractiveRowState();
}

class _OnetakeInteractiveRowState extends State<OnetakeInteractiveRow> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final highlighted = widget.focusActive || widget.selected;
    final bgColor = widget.focusActive
        ? ot.accentSoft
        : widget.selected
        ? ot.accentSoft.withValues(alpha: 0.72)
        : _hovered
        ? ot.ground.withValues(alpha: 0.70)
        : Colors.transparent;

    return MouseRegion(
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered || _pressed) {
          setState(() {
            _hovered = false;
            _pressed = false;
          });
        }
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          if (!_pressed) setState(() => _pressed = true);
        },
        onPointerUp: (_) {
          if (_pressed) setState(() => _pressed = false);
        },
        onPointerCancel: (_) {
          if (_pressed) setState(() => _pressed = false);
        },
        child: Stack(
          children: [
            AnimatedContainer(
              duration: reduced ? Duration.zero : OnetakeMotion.selection,
              curve: Curves.easeOutCubic,
              color: bgColor,
              child: AnimatedScale(
                scale: (!reduced && _pressed) ? 0.996 : 1.0,
                duration: _pressed
                    ? const Duration(milliseconds: 60)
                    : const Duration(milliseconds: 150),
                curve: OnetakeSpringCurve.snappyBounce,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    hoverColor: Colors.transparent,
                    splashColor: ot.accentSoft,
                    highlightColor: Colors.transparent,
                    onTap: widget.onTap,
                    child: widget.builder(context, _hovered),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: AnimatedOpacity(
                opacity: highlighted ? 1.0 : (_hovered ? 0.55 : 0.0),
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                child: Container(
                  width: 3,
                  color: highlighted ? ot.accent : ot.hairlineStrong,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Animated popup menu item child with smooth staggered entrance and hover glide.
class OnetakeMenuItemRow extends StatefulWidget {
  const OnetakeMenuItemRow({
    super.key,
    required this.index,
    required this.icon,
    required this.label,
    this.danger = false,
  });

  final int index;
  final IconData icon;
  final String label;
  final bool danger;

  @override
  State<OnetakeMenuItemRow> createState() => _OnetakeMenuItemRowState();
}

class _OnetakeMenuItemRowState extends State<OnetakeMenuItemRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final fg = widget.danger
        ? ot.error
        : _hovered
        ? ot.ink
        : ot.ink.withValues(alpha: 0.88);
    final iconColor = widget.danger
        ? ot.error
        : _hovered
        ? ot.accent
        : ot.mute;

    return OnetakeStaggeredEntry(
      index: widget.index,
      offsetY: 4.0,
      duration: const Duration(milliseconds: 180),
      child: MouseRegion(
        onEnter: (_) {
          if (!_hovered) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: AnimatedPadding(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 140),
          curve: OnetakeSpringCurve.snappyBounce,
          padding: EdgeInsets.only(left: _hovered ? 3.0 : 0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 17, color: iconColor),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: _hovered ? FontWeight.w600 : FontWeight.w500,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Refined metric capsule used in the Today summary strip with smooth, calm
/// hover lift and subtle press feedback.
class OnetakeMetricPill extends StatefulWidget {
  const OnetakeMetricPill({
    super.key,
    required this.label,
    this.count,
    this.icon,
    this.dotColor,
    this.tone = OnetakePillTone.neutral,
    this.onPressed,
  });

  final String label;
  final String? count;
  final IconData? icon;
  final Color? dotColor;
  final OnetakePillTone tone;
  final VoidCallback? onPressed;

  @override
  State<OnetakeMetricPill> createState() => _OnetakeMetricPillState();
}

enum OnetakePillTone { neutral, accent, danger }

class _OnetakeMetricPillState extends State<OnetakeMetricPill> {
  bool _hovered = false;
  bool _pressed = false;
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
    final ot = OnetakeTheme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final interactive = widget.onPressed != null;
    final glassTone = switch (widget.tone) {
      OnetakePillTone.neutral => LiquidGlassTone.clear,
      OnetakePillTone.accent => LiquidGlassTone.tinted,
      OnetakePillTone.danger => LiquidGlassTone.danger,
    };
    final fg = switch (widget.tone) {
      OnetakePillTone.neutral => ot.ink,
      OnetakePillTone.accent => ot.accent,
      OnetakePillTone.danger => ot.error,
    };
    final labelColor = switch (widget.tone) {
      OnetakePillTone.neutral => ot.mute,
      OnetakePillTone.accent => ot.accent,
      OnetakePillTone.danger => ot.error,
    };

    final scale = reduced
        ? 1.0
        : (_pressed && interactive)
        ? 0.955
        : (_hovered && interactive ? 1.025 : 1.0);

    final body = MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : SystemMouseCursors.basic,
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
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
        _pointerAlignment = null;
      }),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (!interactive) return;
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
        child: AnimatedScale(
          scale: scale,
          duration: reduced
              ? Duration.zero
              : (_pressed
                    ? const Duration(milliseconds: 65)
                    : const Duration(milliseconds: 260)),
          curve: _pressed
              ? Curves.easeOutCubic
              : LiquidSpringCurve.buttonRebound,
          child: LiquidGlassSurface(
            tone: glassTone,
            blurSigma: 14.0,
            hovered: _hovered && interactive,
            pressed: _pressed && interactive,
            pointerAlignment: _pointerAlignment,
            elevation: _hovered ? 0.72 : 0.45,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.dotColor != null) ...[
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: widget.dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                ] else if (widget.icon != null) ...[
                  Icon(
                    widget.icon,
                    size: 15,
                    color: _hovered ? ot.accent : fg.withValues(alpha: 0.85),
                  ),
                  const SizedBox(width: 6),
                ],
                if (widget.count != null) ...[
                  Text(
                    widget.count!,
                    style: ot.monoStyle.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: widget.tone == OnetakePillTone.neutral
                          ? FontWeight.w500
                          : FontWeight.w600,
                      color: labelColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return widget.onPressed == null
        ? body
        : GestureDetector(onTap: widget.onPressed, child: body);
  }
}

/// Compact recessed metadata tag with tabular monospace precision.
class OnetakeMetaTag extends StatelessWidget {
  const OnetakeMetaTag({
    super.key,
    required this.text,
    this.tone = OnetakePillTone.neutral,
    this.mono = true,
    this.emphasized = false,
  });

  final String text;
  final OnetakePillTone tone;
  final bool mono;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final bg = switch (tone) {
      OnetakePillTone.neutral => emphasized ? ot.cardSurface : ot.deepSurface,
      OnetakePillTone.accent => ot.accentSoft,
      OnetakePillTone.danger => ot.errorSoft,
    };
    final fg = switch (tone) {
      OnetakePillTone.neutral => emphasized ? ot.ink : ot.mute,
      OnetakePillTone.accent => ot.accent,
      OnetakePillTone.danger => ot.error,
    };
    return AnimatedContainer(
      duration: reduced ? Duration.zero : const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: (tone == OnetakePillTone.neutral && emphasized)
              ? ot.hairline
              : Colors.transparent,
        ),
      ),
      child: Text(
        text,
        style: mono
            ? ot.monoStyle.copyWith(
                fontSize: 11.5,
                fontWeight: tone == OnetakePillTone.neutral
                    ? FontWeight.w500
                    : FontWeight.w600,
                color: fg,
              )
            : TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
      ),
    );
  }
}
