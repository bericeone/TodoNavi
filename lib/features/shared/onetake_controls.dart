import 'package:flutter/material.dart';

import '../../theme/onetake_theme.dart';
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
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final active = widget.selected;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: MouseRegion(
        onEnter: (_) {
          if (!_hovered) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: OnetakePressScale(
          scaleDown: 0.985,
          child: AnimatedContainer(
            duration: reduced ? Duration.zero : OnetakeMotion.selection,
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: active
                  ? ot.cardSurface
                  : _hovered
                  ? ot.ink.withValues(alpha: isDark ? 0.06 : 0.045)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: active ? ot.hairline : Colors.transparent,
              ),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.28 : 0.05,
                        ),
                        blurRadius: 10,
                        spreadRadius: -5,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : const [],
            ),
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  child: ListTile(
                    dense: true,
                    visualDensity: const VisualDensity(vertical: -1.5),
                    contentPadding: const EdgeInsets.only(left: 12, right: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    leading: Icon(
                      widget.leadingIcon,
                      size: 18,
                      color: active
                          ? ot.accent
                          : _hovered
                          ? ot.ink
                          : ot.mute,
                    ),
                    title: AnimatedPadding(
                      duration: reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 150),
                      curve: OnetakeSpringCurve.snappyBounce,
                      padding: EdgeInsets.only(
                        left: (!active && _hovered) ? 2.0 : 0,
                      ),
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: active || _hovered ? ot.ink : ot.mute,
                        ),
                      ),
                    ),
                    trailing: widget.trailing,
                    selected: active,
                    onTap: widget.onTap,
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 8,
                  bottom: 8,
                  child: AnimatedOpacity(
                    opacity: active ? 1.0 : 0.0,
                    duration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    child: AnimatedScale(
                      scale: active ? 1.0 : 0.4,
                      alignment: Alignment.centerLeft,
                      duration: reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      curve: OnetakeSpringCurve.snappyBounce,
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
            ),
          ),
        ),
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

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final bg = switch (widget.tone) {
      OnetakePillTone.neutral => ot.cardSurface,
      OnetakePillTone.accent => ot.accentSoft,
      OnetakePillTone.danger => ot.errorSoft,
    };
    final borderColor = switch (widget.tone) {
      OnetakePillTone.neutral => _hovered ? ot.hairlineStrong : ot.hairline,
      OnetakePillTone.accent =>
        _hovered ? ot.accent : ot.accent.withValues(alpha: 0.28),
      OnetakePillTone.danger =>
        _hovered ? ot.error : ot.error.withValues(alpha: 0.30),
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

    final body = MouseRegion(
      cursor: widget.onPressed != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedSlide(
        offset: (!reduced && _hovered)
            ? const Offset(0, -0.035)
            : Offset.zero,
        duration: reduced ? Duration.zero : const Duration(milliseconds: 160),
        curve: OnetakeSpringCurve.snappyBounce,
        child: AnimatedContainer(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: borderColor, width: 1),
            boxShadow: widget.tone == OnetakePillTone.neutral
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: Theme.of(context).brightness == Brightness.dark
                            ? (_hovered ? 0.30 : 0.22)
                            : (_hovered ? 0.07 : 0.04),
                      ),
                      blurRadius: _hovered ? 11 : 8,
                      spreadRadius: -4,
                      offset: Offset(0, _hovered ? 4 : 3),
                    ),
                  ]
                : const [],
          ),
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
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: widget.tone == OnetakePillTone.neutral
                      ? FontWeight.w500
                      : FontWeight.w600,
                  color: labelColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return OnetakePressScale(
      scaleDown: 0.975,
      child: widget.onPressed == null
          ? body
          : GestureDetector(onTap: widget.onPressed, child: body),
    );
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
