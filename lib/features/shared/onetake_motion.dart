import 'package:flutter/material.dart';

/// Refined `onetake` `expoOut` / critically-damped motion curves.
///
/// Fast initial response with a smooth, magnetic landing and zero rubbery
/// overshoot — tuned for calm, responsive desktop productivity software.
abstract final class OnetakeSpringCurve {
  /// Primary smooth magnetic landing (`expoOut` feel, zero overshoot).
  static const Curve bouncy = Cubic(0.16, 1.0, 0.30, 1.0);

  /// Crisp deceleration for compact controls, hovers, and indicator bars.
  static const Curve snappyBounce = Cubic(0.20, 1.0, 0.32, 1.0);
}

/// Shared refined motion durations and helpers.
abstract final class OnetakeMotion {
  static const Duration viewEnter = Duration(milliseconds: 290);
  static const Duration viewExit = Duration(milliseconds: 180);
  static const Duration dialogEnter = Duration(milliseconds: 200);
  static const Duration dialogExit = Duration(milliseconds: 130);
  static const Duration selection = Duration(milliseconds: 160);
  static const Duration inspector = Duration(milliseconds: 210);
  static const Duration staggerTotal = Duration(milliseconds: 230);
  static const Duration themeMorph = Duration(milliseconds: 260);

  /// Smooth bounded animation style for Flutter's [PopupMenuButton] menus.
  static AnimationStyle popupAnimation(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return AnimationStyle.noAnimation;
    }
    return const AnimationStyle(
      duration: Duration(milliseconds: 180),
      reverseDuration: Duration(milliseconds: 110),
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
  }
}

/// Smooth directional view/tab switcher for workspace pages, calendar modes,
/// and settings tabs. Uses GPU-cached [RepaintBoundary] layers so heavy views
/// cross-glide at full frame rate, and becomes instant when reduced motion is on.
class OnetakeViewTransition extends StatelessWidget {
  const OnetakeViewTransition({
    super.key,
    required this.child,
    this.slideOffset = const Offset(0, 0.022),
    this.beginScale = 0.986,
    this.direction = 1,
  });

  final Widget child;
  final Offset slideOffset;
  final double beginScale;

  /// Spatial travel direction: `1` = moving down a rail (new view rises from
  /// below), `-1` = moving up a rail (new view glides down from above).
  final int direction;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final dir = direction < 0 ? -1.0 : 1.0;
    final enterOffset = Offset(slideOffset.dx, slideOffset.dy * dir);
    final exitOffset = Offset(-slideOffset.dx * 0.4, -slideOffset.dy * 0.55 * dir);

    return AnimatedSwitcher(
      duration: OnetakeMotion.viewEnter,
      reverseDuration: OnetakeMotion.viewExit,
      switchInCurve: Curves.linear,
      switchOutCurve: Curves.linear,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        fit: StackFit.expand,
        children: [
          ...previousChildren,
          ?currentChild,
        ],
      ),
      transitionBuilder: (widget, animation) {
        final isEntering = widget.key == child.key;
        final cached = RepaintBoundary(child: widget);
        if (!isEntering) {
          final outCurve = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return IgnorePointer(
            child: FadeTransition(
              opacity: outCurve,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: exitOffset,
                  end: Offset.zero,
                ).animate(outCurve),
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.990, end: 1.0).animate(outCurve),
                  child: cached,
                ),
              ),
            ),
          );
        }
        final glide = CurvedAnimation(
          parent: animation,
          curve: OnetakeSpringCurve.bouncy,
        );
        final fade = CurvedAnimation(
          parent: animation,
          curve: const Interval(0.0, 0.65, curve: Curves.easeOutCubic),
        );
        return FadeTransition(
          opacity: fade,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: enterOffset,
              end: Offset.zero,
            ).animate(glide),
            child: ScaleTransition(
              scale: Tween<double>(begin: beginScale, end: 1.0).animate(glide),
              child: cached,
            ),
          ),
        );
      },
      child: child,
    );
  }
}

/// Timer-free staggered entrance (`maskRise`) for initial list rows and menu items.
class OnetakeStaggeredEntry extends StatefulWidget {
  const OnetakeStaggeredEntry({
    super.key,
    required this.index,
    required this.child,
    this.offsetY = 6.0,
    this.duration = OnetakeMotion.staggerTotal,
  });

  final int index;
  final Widget child;
  final double offsetY;
  final Duration duration;

  @override
  State<OnetakeStaggeredEntry> createState() => _OnetakeStaggeredEntryState();
}

class _OnetakeStaggeredEntryState extends State<OnetakeStaggeredEntry>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context) || widget.index >= 8) {
      return widget.child;
    }
    final start = (widget.index * 0.055).clamp(0.0, 0.38);
    final glide = CurvedAnimation(
      parent: _controller,
      curve: Interval(start, 1.0, curve: OnetakeSpringCurve.bouncy),
    );
    final fade = CurvedAnimation(
      parent: _controller,
      curve: Interval(
        start,
        (start + 0.55).clamp(0.0, 1.0),
        curve: Curves.easeOutCubic,
      ),
    );
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final v = glide.value;
        final dy = (1.0 - v) * widget.offsetY;
        return Opacity(
          opacity: fade.value.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, dy),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Smooth right-edge reveal for the desktop inspector panel.
class OnetakeInspectorReveal extends StatelessWidget {
  const OnetakeInspectorReveal({
    super.key,
    required this.visible,
    required this.width,
    required this.child,
  });

  final bool visible;
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      return visible ? SizedBox(width: width, child: child) : const SizedBox();
    }
    return ClipRect(
      child: AnimatedSize(
        duration: OnetakeMotion.inspector,
        curve: OnetakeSpringCurve.bouncy,
        alignment: Alignment.centerLeft,
        child: visible
            ? TweenAnimationBuilder<double>(
                key: const ValueKey('inspector-open'),
                tween: Tween(begin: 0.0, end: 1.0),
                duration: OnetakeMotion.inspector,
                curve: OnetakeSpringCurve.bouncy,
                builder: (context, value, content) => Transform.translate(
                  offset: Offset((1.0 - value) * 12.0, 0),
                  child: Opacity(
                    opacity: value.clamp(0.0, 1.0),
                    child: content,
                  ),
                ),
                child: SizedBox(width: width, child: child),
              )
            : const SizedBox(width: 0, height: double.infinity),
      ),
    );
  }
}

/// Shows a modal dialog with a calm, magnetic `expoOut` entrance.
Future<T?> showOnetakeDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  if (reduced) {
    return showDialog<T>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
      useRootNavigator: useRootNavigator,
    );
  }
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    useRootNavigator: useRootNavigator,
    transitionDuration: OnetakeMotion.dialogEnter,
    pageBuilder: (dialogContext, _, _) => builder(dialogContext),
    transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
      final isEntering = animation.status != AnimationStatus.reverse;
      final glide = CurvedAnimation(
        parent: animation,
        curve: isEntering ? OnetakeSpringCurve.bouncy : Curves.easeInCubic,
      );
      final fade = CurvedAnimation(
        parent: animation,
        curve: isEntering
            ? const Interval(0.0, 0.65, curve: Curves.easeOutCubic)
            : Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: fade,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.014),
            end: Offset.zero,
          ).animate(glide),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.975, end: 1.0).animate(glide),
            child: child,
          ),
        ),
      );
    },
  );
}
