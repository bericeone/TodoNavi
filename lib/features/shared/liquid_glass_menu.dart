import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../theme/onetake_theme.dart';
import 'liquid_glass.dart';

/// Base entry for a [LiquidGlassMenuButton] or [showLiquidGlassMenu].
sealed class LiquidGlassMenuEntry<T> {
  const LiquidGlassMenuEntry();
}

/// Interactive action row inside a Liquid Glass droplet menu.
class LiquidGlassMenuItem<T> extends LiquidGlassMenuEntry<T> {
  const LiquidGlassMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.selected = false,
    this.danger = false,
    this.enabled = true,
    this.trailing,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool selected;
  final bool danger;
  final bool enabled;
  final Widget? trailing;
}

/// Subtle translucent liquid hairline divider between menu sections.
class LiquidGlassMenuDivider<T> extends LiquidGlassMenuEntry<T> {
  const LiquidGlassMenuDivider();
}

/// Computes the global [Rect] of [context] in the root overlay coordinate space.
Rect? anchorRectForContext(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return null;
  final overlay =
      Overlay.maybeOf(context, rootOverlay: true)?.context.findRenderObject()
          as RenderBox?;
  final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
  return topLeft & box.size;
}

/// Shows an Apple Liquid Glass popup menu that exudes from [anchorRect] as a
/// glistening water droplet with a brief surface-tension liquid neck, then
/// expands with crisp Q-bounce spring physics.
Future<T?> showLiquidGlassMenu<T>({
  required BuildContext context,
  required Rect anchorRect,
  required List<LiquidGlassMenuEntry<T>> items,
  double minWidth = 176,
  double maxWidth = 272,
  bool preferRightAlign = false,
}) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  return Navigator.of(context, rootNavigator: true).push<T>(
    _LiquidGlassMenuRoute<T>(
      anchorRect: anchorRect,
      items: items,
      minWidth: minWidth,
      maxWidth: maxWidth,
      preferRightAlign: preferRightAlign,
      reducedMotion: reduced,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    ),
  );
}

/// Drop-in Liquid Glass replacement for [PopupMenuButton] with water-droplet
/// exuding and Q-bounce expansion choreography.
class LiquidGlassMenuButton<T> extends StatefulWidget {
  const LiquidGlassMenuButton({
    super.key,
    required this.itemBuilder,
    required this.onSelected,
    this.tooltip,
    this.icon,
    this.child,
    this.triggerBuilder,
    this.enabled = true,
    this.minWidth = 176,
    this.maxWidth = 272,
    this.preferRightAlign = false,
    this.iconButtonSize = 34,
    this.bareIcon = false,
  });

  final List<LiquidGlassMenuEntry<T>> Function(BuildContext context)
  itemBuilder;
  final ValueChanged<T> onSelected;
  final String? tooltip;
  final Widget? icon;
  final Widget? child;
  final Widget Function(BuildContext context, bool open, VoidCallback openMenu)?
  triggerBuilder;
  final bool enabled;
  final double minWidth;
  final double maxWidth;
  final bool preferRightAlign;
  final double iconButtonSize;
  final bool bareIcon;

  @override
  State<LiquidGlassMenuButton<T>> createState() =>
      _LiquidGlassMenuButtonState<T>();
}

class _LiquidGlassMenuButtonState<T> extends State<LiquidGlassMenuButton<T>> {
  bool _open = false;

  Future<void> _openMenu() async {
    if (!widget.enabled || _open) return;
    final anchorRect = anchorRectForContext(context);
    if (anchorRect == null) return;
    final items = widget.itemBuilder(context);
    if (items.isEmpty) return;

    setState(() => _open = true);
    try {
      final result = await showLiquidGlassMenu<T>(
        context: context,
        anchorRect: anchorRect,
        items: items,
        minWidth: widget.minWidth,
        maxWidth: widget.maxWidth,
        preferRightAlign: widget.preferRightAlign,
      );
      if (mounted && result != null) {
        widget.onSelected(result);
      }
    } finally {
      if (mounted) {
        setState(() => _open = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.triggerBuilder != null) {
      final built = widget.triggerBuilder!(context, _open, _openMenu);
      if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
        return Tooltip(message: widget.tooltip!, child: built);
      }
      return built;
    }

    if (widget.child != null) {
      Widget trigger = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? _openMenu : null,
        child: widget.child!,
      );
      if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
        trigger = Tooltip(message: widget.tooltip!, child: trigger);
      }
      return trigger;
    }

    return LiquidGlassIconButton(
      tooltip: widget.tooltip,
      active: _open,
      size: widget.iconButtonSize,
      bare: widget.bareIcon,
      onPressed: widget.enabled ? _openMenu : null,
      icon: widget.icon ?? const Icon(Icons.more_vert, size: 18),
    );
  }
}

/// Controller for programmatically opening or closing a [LiquidGlassPopoverButton].
class LiquidGlassPopoverController {
  VoidCallback? _open;
  VoidCallback? _close;
  bool Function()? _isOpenGetter;

  bool get isOpen => _isOpenGetter?.call() ?? false;
  void open() => _open?.call();
  void close() => _close?.call();
}

/// Overlay-based Liquid Glass popover button that toggles open/closed when
/// tapping the trigger again, dismisses on outside tap or Escape, and animates
/// with the same droplet-exude + liquid-bridge Q-bounce physics.
class LiquidGlassPopoverButton extends StatefulWidget {
  const LiquidGlassPopoverButton({
    super.key,
    required this.triggerBuilder,
    required this.popoverBuilder,
    this.controller,
    this.onClosed,
    this.minWidth = 220,
    this.maxWidth = 300,
    this.preferRightAlign = false,
  });

  final Widget Function(BuildContext context, bool isOpen, VoidCallback toggle)
  triggerBuilder;
  final WidgetBuilder popoverBuilder;
  final LiquidGlassPopoverController? controller;
  final VoidCallback? onClosed;
  final double minWidth;
  final double maxWidth;
  final bool preferRightAlign;

  @override
  State<LiquidGlassPopoverButton> createState() =>
      _LiquidGlassPopoverButtonState();
}

class _LiquidGlassPopoverButtonState extends State<LiquidGlassPopoverButton>
    with SingleTickerProviderStateMixin {
  final OverlayPortalController _portal = OverlayPortalController();
  final Object _tapGroupId = Object();
  final FocusNode _popoverFocus = FocusNode();
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 560),
    reverseDuration: const Duration(milliseconds: 320),
  );

  Rect? _anchorRect;
  bool _isOpen = false;

  void _attachController(LiquidGlassPopoverController? ctrl) {
    if (ctrl == null) return;
    ctrl._open = _open;
    ctrl._close = _close;
    ctrl._isOpenGetter = () => _isOpen;
  }

  void _detachController(LiquidGlassPopoverController? ctrl) {
    if (ctrl == null) return;
    if (ctrl._open == _open) ctrl._open = null;
    if (ctrl._close == _close) ctrl._close = null;
    if (ctrl._isOpenGetter != null) ctrl._isOpenGetter = null;
  }

  @override
  void initState() {
    super.initState();
    _attachController(widget.controller);
  }

  @override
  void didUpdateWidget(covariant LiquidGlassPopoverButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _detachController(oldWidget.controller);
      _attachController(widget.controller);
    }
  }

  @override
  void dispose() {
    _detachController(widget.controller);
    _controller.dispose();
    _popoverFocus.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_isOpen) {
      _close();
    } else {
      _open();
    }
  }

  void _open() {
    final rect = anchorRectForContext(context);
    if (rect == null) return;
    final reduced = MediaQuery.disableAnimationsOf(context);
    setState(() {
      _anchorRect = rect;
      _isOpen = true;
    });
    _portal.show();
    if (reduced) {
      _controller.value = 1.0;
    } else {
      _controller.forward(from: 0.0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isOpen) {
        _popoverFocus.requestFocus();
      }
    });
  }

  void _close() {
    if (!_isOpen) return;
    final reduced = MediaQuery.disableAnimationsOf(context);
    setState(() => _isOpen = false);
    widget.onClosed?.call();
    if (reduced) {
      _controller.value = 0.0;
      if (_portal.isShowing) _portal.hide();
      return;
    }
    _controller.reverse().whenComplete(() {
      if (mounted && !_isOpen && _portal.isShowing) {
        _portal.hide();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);

    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (overlayContext) {
        final anchor = _anchorRect;
        if (anchor == null) return const SizedBox.shrink();
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            return _LiquidDropletStage(
              anchorRect: anchor,
              progress: _controller.value,
              isReversing: _controller.status == AnimationStatus.reverse,
              reducedMotion: reduced,
              minWidth: widget.minWidth,
              maxWidth: widget.maxWidth,
              preferRightAlign: widget.preferRightAlign,
              ot: ot,
              isDark: isDark,
              child: TapRegion(
                groupId: _tapGroupId,
                onTapOutside: (_) => _close(),
                child: Focus(
                  focusNode: _popoverFocus,
                  onKeyEvent: (node, event) {
                    if (event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.escape) {
                      _close();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: Material(
                    type: MaterialType.transparency,
                    child: child!,
                  ),
                ),
              ),
            );
          },
          child: widget.popoverBuilder(overlayContext),
        );
      },
      child: TapRegion(
        groupId: _tapGroupId,
        child: widget.triggerBuilder(context, _isOpen, _toggle),
      ),
    );
  }
}

class _LiquidGlassMenuRoute<T> extends PopupRoute<T> {
  _LiquidGlassMenuRoute({
    required this.anchorRect,
    required this.items,
    required this.minWidth,
    required this.maxWidth,
    required this.preferRightAlign,
    required this.reducedMotion,
    required this.barrierLabel,
  });

  final Rect anchorRect;
  final List<LiquidGlassMenuEntry<T>> items;
  final double minWidth;
  final double maxWidth;
  final bool preferRightAlign;
  final bool reducedMotion;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration =>
      reducedMotion ? Duration.zero : const Duration(milliseconds: 560);

  @override
  Duration get reverseTransitionDuration =>
      reducedMotion ? Duration.zero : const Duration(milliseconds: 320);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final ot = OnetakeTheme.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        return _LiquidDropletStage(
          anchorRect: anchorRect,
          progress: animation.value,
          isReversing: animation.status == AnimationStatus.reverse,
          reducedMotion: reducedMotion,
          minWidth: minWidth,
          maxWidth: maxWidth,
          preferRightAlign: preferRightAlign,
          ot: ot,
          isDark: isDark,
          child: child!,
        );
      },
      child: _LiquidMenuPanel<T>(
        items: items,
        animation: animation,
        reducedMotion: reducedMotion,
        onSelected: (value) => Navigator.of(context).pop<T>(value),
      ),
    );
  }
}

class _LiquidMenuPanel<T> extends StatefulWidget {
  const _LiquidMenuPanel({
    required this.items,
    required this.animation,
    required this.reducedMotion,
    required this.onSelected,
  });

  final List<LiquidGlassMenuEntry<T>> items;
  final Animation<double> animation;
  final bool reducedMotion;
  final ValueChanged<T> onSelected;

  @override
  State<_LiquidMenuPanel<T>> createState() => _LiquidMenuPanelState<T>();
}

class _LiquidMenuPanelState<T> extends State<_LiquidMenuPanel<T>> {
  final ScrollController _scrollController = ScrollController();
  late final List<FocusNode> _focusNodes;
  late final List<int> _selectableIndices;

  @override
  void initState() {
    super.initState();
    _selectableIndices = <int>[
      for (var i = 0; i < widget.items.length; i++)
        if (widget.items[i] case LiquidGlassMenuItem<T>(enabled: true)) i,
    ];
    _focusNodes = List<FocusNode>.generate(
      _selectableIndices.length,
      (_) => FocusNode(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focusNodes.isNotEmpty) {
        _focusNodes.first.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    for (final node in _focusNodes) {
      node.dispose();
    }
    _scrollController.dispose();
    super.dispose();
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _focusNodes.isEmpty) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      final delta = event.logicalKey == LogicalKeyboardKey.arrowDown ? 1 : -1;
      final current = _focusNodes.indexWhere((f) => f.hasFocus);
      final next = current < 0
          ? 0
          : (current + delta + _focusNodes.length) % _focusNodes.length;
      _focusNodes[next].requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    var itemOrder = 0;
    var focusCursor = 0;

    return Material(
      type: MaterialType.transparency,
      child: Focus(
        onKeyEvent: _handleKey,
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final entry in widget.items)
                switch (entry) {
                  LiquidGlassMenuDivider<T>() => Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    child: Container(
                      height: 1,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.transparent,
                            (isDark ? Colors.white : ot.ink).withValues(
                              alpha: isDark ? 0.14 : 0.11,
                            ),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                  LiquidGlassMenuItem<T>() => _LiquidMenuRow<T>(
                    item: entry,
                    order: itemOrder++,
                    focusNode: entry.enabled
                        ? _focusNodes[focusCursor++]
                        : null,
                    animation: widget.animation,
                    reducedMotion: widget.reducedMotion,
                    onTap: entry.enabled
                        ? () => widget.onSelected(entry.value)
                        : null,
                  ),
                },
            ],
          ),
        ),
      ),
    );
  }
}

class _LiquidMenuRow<T> extends StatefulWidget {
  const _LiquidMenuRow({
    required this.item,
    required this.order,
    required this.focusNode,
    required this.animation,
    required this.reducedMotion,
    required this.onTap,
  });

  final LiquidGlassMenuItem<T> item;
  final int order;
  final FocusNode? focusNode;
  final Animation<double> animation;
  final bool reducedMotion;
  final VoidCallback? onTap;

  @override
  State<_LiquidMenuRow<T>> createState() => _LiquidMenuRowState<T>();
}

class _LiquidMenuRowState<T> extends State<_LiquidMenuRow<T>> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final item = widget.item;
    final active = _hovered || _focused;

    final fg = !item.enabled
        ? ot.mute.withValues(alpha: 0.45)
        : item.danger
        ? ot.error
        : (active || item.selected ? ot.ink : ot.ink.withValues(alpha: 0.90));
    final iconColor = !item.enabled
        ? ot.mute.withValues(alpha: 0.4)
        : item.danger
        ? ot.error
        : (active || item.selected ? ot.accent : ot.mute);

    final pillBg = !active
        ? Colors.transparent
        : item.danger
        ? ot.error.withValues(alpha: isDark ? 0.22 : 0.13)
        : (isDark
              ? Colors.white.withValues(alpha: _pressed ? 0.16 : 0.11)
              : Colors.white.withValues(alpha: _pressed ? 0.72 : 0.54));

    final pillBorder = !active
        ? Colors.transparent
        : item.danger
        ? ot.error.withValues(alpha: 0.30)
        : Colors.white.withValues(alpha: isDark ? 0.22 : 0.78);

    Widget row = FocusableActionDetector(
      enabled: item.enabled,
      focusNode: widget.focusNode,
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
            widget.onTap?.call();
            return null;
          },
        ),
      },
      child: MouseRegion(
        cursor: item.enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) {
          if (!_hovered) {
            setState(() => _hovered = true);
          }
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
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) {
            if (item.enabled && !_pressed) setState(() => _pressed = true);
          },
          onPointerUp: (_) {
            if (_pressed) setState(() => _pressed = false);
          },
          onPointerCancel: (_) {
            if (_pressed) setState(() => _pressed = false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedScale(
              scale: (!widget.reducedMotion && _pressed) ? 0.97 : 1.0,
              duration: widget.reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 90),
              curve: Curves.easeOutCubic,
              child: AnimatedContainer(
                duration: widget.reducedMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                padding: EdgeInsets.fromLTRB(
                  active ? 13 : 11,
                  8.5,
                  11,
                  8.5,
                ),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: pillBorder, width: 0.9),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (item.icon != null) ...[
                      Icon(item.icon, size: 17, color: iconColor),
                      const SizedBox(width: 9),
                    ],
                    Expanded(
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: active || item.selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: fg,
                        ),
                      ),
                    ),
                    if (item.selected) ...[
                      const SizedBox(width: 8),
                      Icon(Icons.check_rounded, size: 16, color: ot.accent),
                    ] else if (item.trailing != null) ...[
                      const SizedBox(width: 8),
                      item.trailing!,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (widget.reducedMotion || widget.order >= 10) return row;

    return AnimatedBuilder(
      animation: widget.animation,
      builder: (context, child) {
        final t = widget.animation.value;
        final isReversing =
            widget.animation.status == AnimationStatus.reverse;
        if (isReversing) {
          final fade = ((t - 0.35) / 0.65).clamp(0.0, 1.0);
          return Opacity(opacity: fade, child: child);
        }
        final delay = (0.26 + widget.order * 0.048).clamp(0.0, 0.56);
        final localT = ((t - delay) / 0.40).clamp(0.0, 1.0);
        final eased = Curves.easeOutCubic.transform(localT);
        return Opacity(
          opacity: eased,
          child: Transform.translate(
            offset: Offset(0, (1.0 - eased) * 7.0),
            child: child,
          ),
        );
      },
      child: row,
    );
  }
}

/// Custom RenderObject stage that performs frame-0 exact menu measurement,
/// positions the glass menu safely inside viewport bounds, and paints:
/// 1. The surface-tension liquid necking bridge between trigger and droplet.
/// 2. Real-time [BackdropFilterLayer] clipped to the live morphing droplet/menu
///    [RRect] with X/Y staggered Q-bounce spring expansion.
/// 3. Ultra-clear Liquid Glass body, specular crown, expansion ripple, and
///    prismatic Fresnel rim.
class _LiquidDropletStage extends SingleChildRenderObjectWidget {
  const _LiquidDropletStage({
    required this.anchorRect,
    required this.progress,
    required this.isReversing,
    required this.reducedMotion,
    required this.minWidth,
    required this.maxWidth,
    required this.preferRightAlign,
    required this.ot,
    required this.isDark,
    required super.child,
  });

  final Rect anchorRect;
  final double progress;
  final bool isReversing;
  final bool reducedMotion;
  final double minWidth;
  final double maxWidth;
  final bool preferRightAlign;
  final OnetakeTheme ot;
  final bool isDark;

  @override
  _RenderLiquidDropletStage createRenderObject(BuildContext context) =>
      _RenderLiquidDropletStage(
        anchorRect: anchorRect,
        progress: progress,
        isReversing: isReversing,
        reducedMotion: reducedMotion,
        minWidth: minWidth,
        maxWidth: maxWidth,
        preferRightAlign: preferRightAlign,
        ot: ot,
        isDark: isDark,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLiquidDropletStage renderObject,
  ) {
    renderObject
      ..anchorRect = anchorRect
      ..progress = progress
      ..isReversing = isReversing
      ..reducedMotion = reducedMotion
      ..minWidth = minWidth
      ..maxWidth = maxWidth
      ..preferRightAlign = preferRightAlign
      ..ot = ot
      ..isDark = isDark;
  }
}

class _RenderLiquidDropletStage extends RenderShiftedBox {
  _RenderLiquidDropletStage({
    required Rect anchorRect,
    required double progress,
    required bool isReversing,
    required bool reducedMotion,
    required double minWidth,
    required double maxWidth,
    required bool preferRightAlign,
    required OnetakeTheme ot,
    required bool isDark,
  }) : _anchorRect = anchorRect,
       _progress = progress,
       _isReversing = isReversing,
       _reducedMotion = reducedMotion,
       _minWidth = minWidth,
       _maxWidth = maxWidth,
       _preferRightAlign = preferRightAlign,
       _ot = ot,
       _isDark = isDark,
       super(null);

  static const double _gap = 10.0;
  static const double _edgePadding = 12.0;
  static const double _dropletSeedSize = 22.0;
  static const double _menuRadius = 18.0;

  Rect _anchorRect;
  double _progress;
  bool _isReversing;
  bool _reducedMotion;
  double _minWidth;
  double _maxWidth;
  bool _preferRightAlign;
  OnetakeTheme _ot;
  bool _isDark;

  Rect _menuRect = Rect.zero;
  bool _opensUpward = false;

  final LayerHandle<ClipRRectLayer> _clipHandle = LayerHandle<ClipRRectLayer>();
  final LayerHandle<OpacityLayer> _opacityHandle = LayerHandle<OpacityLayer>();

  set anchorRect(Rect value) {
    if (_anchorRect == value) return;
    _anchorRect = value;
    markNeedsLayout();
  }

  set progress(double value) {
    if (_progress == value) return;
    _progress = value;
    markNeedsPaint();
  }

  set isReversing(bool value) {
    if (_isReversing == value) return;
    _isReversing = value;
    markNeedsPaint();
  }

  set reducedMotion(bool value) {
    if (_reducedMotion == value) return;
    _reducedMotion = value;
    markNeedsPaint();
  }

  set minWidth(double value) {
    if (_minWidth == value) return;
    _minWidth = value;
    markNeedsLayout();
  }

  set maxWidth(double value) {
    if (_maxWidth == value) return;
    _maxWidth = value;
    markNeedsLayout();
  }

  set preferRightAlign(bool value) {
    if (_preferRightAlign == value) return;
    _preferRightAlign = value;
    markNeedsLayout();
  }

  set ot(OnetakeTheme value) {
    if (_ot == value) return;
    _ot = value;
    markNeedsPaint();
  }

  set isDark(bool value) {
    if (_isDark == value) return;
    _isDark = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void dispose() {
    _clipHandle.layer = null;
    _opacityHandle.layer = null;
    super.dispose();
  }

  @override
  void performLayout() {
    final viewport = constraints.biggest;
    size = viewport;
    if (child == null) return;

    final boundedMaxW = math.max(
      120.0,
      math.min(_maxWidth, viewport.width - _edgePadding * 2),
    );
    final boundedMinW = math.min(_minWidth, boundedMaxW);
    final boundedMaxH = math.max(80.0, viewport.height - _edgePadding * 2);

    child!.layout(
      BoxConstraints(
        minWidth: boundedMinW,
        maxWidth: boundedMaxW,
        maxHeight: boundedMaxH,
      ),
      parentUsesSize: true,
    );
    final menuSize = child!.size;

    final spaceBelow = viewport.height - _anchorRect.bottom - _gap - _edgePadding;
    final spaceAbove = _anchorRect.top - _gap - _edgePadding;
    _opensUpward =
        spaceBelow < menuSize.height && spaceAbove > spaceBelow;

    final rawTop = _opensUpward
        ? _anchorRect.top - _gap - menuSize.height
        : _anchorRect.bottom + _gap;
    final top = rawTop
        .clamp(
          _edgePadding,
          math.max(
            _edgePadding,
            viewport.height - _edgePadding - menuSize.height,
          ),
        )
        .toDouble();

    final rawLeft = _preferRightAlign
        ? _anchorRect.right - menuSize.width
        : _anchorRect.left;
    final left = rawLeft
        .clamp(
          _edgePadding,
          math.max(
            _edgePadding,
            viewport.width - _edgePadding - menuSize.width,
          ),
        )
        .toDouble();

    _menuRect = Offset(left, top) & menuSize;
    final parentData = child!.parentData! as BoxParentData;
    parentData.offset = _menuRect.topLeft;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (child == null || _progress < 0.35) return false;
    final parentData = child!.parentData! as BoxParentData;
    return result.addWithPaintOffset(
      offset: parentData.offset,
      position: position,
      hitTest: (BoxHitTestResult result, Offset transformed) {
        return child!.hitTest(result, position: transformed);
      },
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null || _menuRect.isEmpty) return;

    final t = _reducedMotion ? 1.0 : _progress.clamp(0.0, 1.0);
    if (t <= 0.001) return;

    final exudeX = _anchorRect.center.dx.clamp(
      _menuRect.left + 20.0,
      _menuRect.right - 20.0,
    );
    final fracX =
        ((exudeX - _menuRect.left) / math.max(1.0, _menuRect.width)).clamp(
          0.12,
          0.88,
        );
    final anchorEdgeY = _opensUpward
        ? _anchorRect.top + 2.0
        : _anchorRect.bottom - 2.0;

    late final Rect liveRect;
    late final double liveRadius;
    late final double contentOpacity;
    late final double contentDriftY;
    late final double bridgeProgress;
    late final double rippleProgress;
    late final double glassOpacity;

    if (_reducedMotion || t >= 0.999) {
      liveRect = _menuRect;
      liveRadius = _menuRadius;
      contentOpacity = 1.0;
      contentDriftY = 0.0;
      bridgeProgress = -1.0;
      rippleProgress = 0.0;
      glassOpacity = 1.0;
    } else if (_isReversing) {
      // Smooth liquid retraction back into the trigger droplet.
      final retract = Curves.easeInCubic.transform(t);
      final currentW = ui.lerpDouble(
        _dropletSeedSize,
        _menuRect.width,
        retract,
      )!;
      final currentH = ui.lerpDouble(
        _dropletSeedSize,
        _menuRect.height,
        retract,
      )!;
      final liveLeft = exudeX - currentW * fracX;
      final liveTop = _opensUpward
          ? ui.lerpDouble(
                  anchorEdgeY + _dropletSeedSize * 0.35,
                  _menuRect.bottom,
                  retract,
                )! -
                currentH
          : ui.lerpDouble(
              anchorEdgeY - _dropletSeedSize * 0.35,
              _menuRect.top,
              retract,
            )!;
      liveRect = Rect.fromLTWH(liveLeft, liveTop, currentW, currentH);
      final pillR = math.min(currentW, currentH) * 0.5;
      liveRadius = ui.lerpDouble(pillR, _menuRadius, retract)!;
      contentOpacity = ((t - 0.40) / 0.60).clamp(0.0, 1.0);
      contentDriftY = (1.0 - retract) * (_opensUpward ? 6.0 : -6.0);
      bridgeProgress = t < 0.45 ? (1.0 - t / 0.45) : -1.0;
      rippleProgress = 0.0;
      glassOpacity = (t / 0.25).clamp(0.0, 1.0);
    } else {
      // Phase 1: Water droplet nucleation & unhurried exude from button edge.
      final exudeT = Curves.easeOutCubic.transform((t / 0.44).clamp(0.0, 1.0));
      // Phase 2: Staggered X/Y Q-bounce spring bloom (authentic squash & stretch).
      final yInput = ((t - 0.08) / 0.92).clamp(0.0, 1.0);
      final xInput = ((t - 0.16) / 0.84).clamp(0.0, 1.0);
      final springY = LiquidSpringCurve.dropletPop.transform(yInput);
      final springX = LiquidSpringCurve.dropletCross.transform(xInput);

      final currentW = ui
          .lerpDouble(_dropletSeedSize, _menuRect.width, springX)!
          .clamp(_dropletSeedSize, _menuRect.width * 1.14);
      final currentH = ui
          .lerpDouble(_dropletSeedSize, _menuRect.height, springY)!
          .clamp(_dropletSeedSize, _menuRect.height * 1.14);

      final liveLeft = exudeX - currentW * fracX;
      final liveTop = _opensUpward
          ? ui.lerpDouble(
                  anchorEdgeY + _dropletSeedSize * 0.28,
                  _menuRect.bottom,
                  exudeT,
                )! -
                currentH
          : ui.lerpDouble(
              anchorEdgeY - _dropletSeedSize * 0.28,
              _menuRect.top,
              exudeT,
            )!;
      liveRect = Rect.fromLTWH(liveLeft, liveTop, currentW, currentH);

      final pillR = math.min(currentW, currentH) * 0.5;
      final morphT = Curves.easeOutCubic.transform(
        ((t - 0.16) / 0.56).clamp(0.0, 1.0),
      );
      liveRadius = ui.lerpDouble(pillR, _menuRadius, morphT)!;

      contentOpacity = Curves.easeOutCubic.transform(
        ((t - 0.28) / 0.36).clamp(0.0, 1.0),
      );
      contentDriftY =
          (1.0 - contentOpacity) * (_opensUpward ? 8.0 : -8.0);
      bridgeProgress = (t > 0.01 && t < 0.54)
          ? ((t - 0.01) / 0.53).clamp(0.0, 1.0)
          : -1.0;
      rippleProgress = (t > 0.22 && t < 0.88)
          ? ((t - 0.22) / 0.66).clamp(0.0, 1.0)
          : 0.0;
      glassOpacity = (t / 0.14).clamp(0.0, 1.0);
    }

    final shiftedRect = liveRect.shift(offset);
    final liveRRect = RRect.fromRectAndRadius(
      shiftedRect,
      Radius.circular(liveRadius),
    );
    final canvas = context.canvas;

    // 1. Floating outer glass shadows.
    LiquidGlassPainter.paintOuterShadows(
      canvas,
      liveRRect,
      tone: LiquidGlassTone.clear,
      ot: _ot,
      isDark: _isDark,
      elevation: 1.18 * glassOpacity,
    );

    // 2. Surface-tension metaball liquid necking bridge between button & droplet.
    if (bridgeProgress >= 0.0 && bridgeProgress < 1.0) {
      final dropletFaceY = _opensUpward ? shiftedRect.bottom : shiftedRect.top;
      _paintLiquidNeckBridge(
        canvas,
        exudeX: exudeX + offset.dx,
        anchorY: anchorEdgeY + offset.dy,
        dropletY: dropletFaceY,
        opensUpward: _opensUpward,
        p: bridgeProgress,
      );
    }

    // 3. Real-time frosted glass backdrop clipped strictly to morphing droplet RRect.
    final liveBlur = 20.0 * glassOpacity;
    _clipHandle.layer = context.pushClipRRect(
      needsCompositing,
      offset,
      liveRect,
      RRect.fromRectAndRadius(liveRect, Radius.circular(liveRadius)),
      (clipContext, clipOffset) {
        void paintGlassAndContent(PaintingContext target, Offset targetOffset) {
          final targetRRect = RRect.fromRectAndRadius(
            liveRect.shift(targetOffset),
            Radius.circular(liveRadius),
          );
          LiquidGlassPainter.paintGlassBody(
            target.canvas,
            targetRRect,
            tone: LiquidGlassTone.clear,
            ot: _ot,
            isDark: _isDark,
            rippleProgress: rippleProgress,
            clearFactor: 1.08,
          );

          if (contentOpacity > 0.01) {
            final paintPos =
                _menuRect.topLeft + Offset(0, contentDriftY);
            if (contentOpacity >= 0.995) {
              _opacityHandle.layer = null;
              target.paintChild(child!, targetOffset + paintPos);
            } else {
              _opacityHandle.layer = target.pushOpacity(
                targetOffset + paintPos,
                (contentOpacity * 255).round().clamp(0, 255),
                (opacityContext, opacityOffset) {
                  opacityContext.paintChild(child!, opacityOffset);
                },
                oldLayer: _opacityHandle.layer,
              );
            }
          } else {
            _opacityHandle.layer = null;
          }

          LiquidGlassPainter.paintPrismaticRim(
            target.canvas,
            targetRRect,
            tone: LiquidGlassTone.clear,
            ot: _ot,
            isDark: _isDark,
          );
        }

        if (liveBlur > 0.5) {
          clipContext.pushLayer(
            BackdropFilterLayer(
              filter: ui.ImageFilter.blur(
                sigmaX: liveBlur,
                sigmaY: liveBlur,
                tileMode: ui.TileMode.clamp,
              ),
            ),
            paintGlassAndContent,
            clipOffset,
          );
        } else {
          paintGlassAndContent(clipContext, clipOffset);
        }
      },
      oldLayer: _clipHandle.layer,
    );
  }

  /// Paints a gleaming concave Bézier liquid neck connecting the trigger edge
  /// to the emerging water droplet, pinching thin and snapping cleanly into two
  /// tiny specular beads as surface tension releases.
  void _paintLiquidNeckBridge(
    Canvas canvas, {
    required double exudeX,
    required double anchorY,
    required double dropletY,
    required bool opensUpward,
    required double p,
  }) {
    final dy = dropletY - anchorY;
    final dist = dy.abs();
    if (dist < 1.5) return;

    final dir = opensUpward ? -1.0 : 1.0;
    final alphaEnvelope = math.sin(math.pi * p).clamp(0.0, 1.0);
    if (alphaEnvelope <= 0.01) return;

    final glassFill = Colors.white.withValues(
      alpha: (_isDark ? 0.24 : 0.72) * alphaEnvelope,
    );
    final rimStroke = Color.lerp(
      Colors.white,
      const Color(0xFF7DD3FC),
      0.32,
    )!.withValues(alpha: (_isDark ? 0.55 : 0.90) * alphaEnvelope);

    if (p < 0.74) {
      // Continuous concave liquid bridge pinching toward snap-off.
      final stretch = (p / 0.74).clamp(0.0, 1.0);
      final halfAnchor = ui.lerpDouble(11.5, 4.5, stretch)!;
      final halfDroplet = ui.lerpDouble(9.5, 5.2, stretch)!;
      final waistHalf = ui.lerpDouble(6.2, 0.85, math.pow(stretch, 1.35).toDouble())!;
      final midY = anchorY + dy * 0.48;

      final path = Path()
        ..moveTo(exudeX - halfAnchor, anchorY)
        ..cubicTo(
          exudeX - halfAnchor * 0.45,
          anchorY + dy * 0.24,
          exudeX - waistHalf,
          midY - dir * dist * 0.08,
          exudeX - waistHalf,
          midY,
        )
        ..cubicTo(
          exudeX - waistHalf,
          midY + dir * dist * 0.08,
          exudeX - halfDroplet * 0.45,
          dropletY - dy * 0.24,
          exudeX - halfDroplet,
          dropletY,
        )
        ..lineTo(exudeX + halfDroplet, dropletY)
        ..cubicTo(
          exudeX + halfDroplet * 0.45,
          dropletY - dy * 0.24,
          exudeX + waistHalf,
          midY + dir * dist * 0.08,
          exudeX + waistHalf,
          midY,
        )
        ..cubicTo(
          exudeX + waistHalf,
          midY - dir * dist * 0.08,
          exudeX + halfAnchor * 0.45,
          anchorY + dy * 0.24,
          exudeX + halfAnchor,
          anchorY,
        )
        ..close();

      canvas.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(exudeX - halfAnchor, anchorY),
            Offset(exudeX + halfAnchor, dropletY),
            [
              glassFill,
              _ot.accent.withValues(alpha: (_isDark ? 0.22 : 0.16) * alphaEnvelope),
              glassFill,
            ],
            const [0.0, 0.5, 1.0],
          ),
      );

      // Luminous specular thread running along the pinched liquid neck.
      canvas.drawLine(
        Offset(exudeX - waistHalf * 0.25, anchorY + dy * 0.14),
        Offset(exudeX - waistHalf * 0.15, dropletY - dy * 0.14),
        Paint()
          ..color = rimStroke
          ..strokeWidth = 1.25
          ..strokeCap = StrokeCap.round,
      );
    } else {
      // Post-snap: two tiny glistening meniscus beads retracting back into edges.
      final snapT = ((p - 0.74) / 0.26).clamp(0.0, 1.0);
      final fade = (1.0 - snapT) * (1.0 - snapT);
      final beadRadius = ui.lerpDouble(3.4, 0.8, snapT)!;
      final beadPaint = Paint()
        ..color = Colors.white.withValues(
          alpha: (_isDark ? 0.55 : 0.88) * fade,
        )
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 0.8);
      canvas.drawCircle(
        Offset(exudeX, anchorY + dir * ui.lerpDouble(dist * 0.32, 1.0, snapT)!),
        beadRadius,
        beadPaint,
      );
      canvas.drawCircle(
        Offset(exudeX, dropletY - dir * ui.lerpDouble(dist * 0.28, 1.0, snapT)!),
        beadRadius * 0.88,
        beadPaint,
      );
    }
  }
}
