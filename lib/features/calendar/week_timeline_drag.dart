part of 'calendar_view.dart';

const _weekDropStepMinutes = 15;

bool _canMoveWeekEntry(_CalendarEntry entry) {
  if (entry.event case final event?) return !event.cancelled;
  final session = entry.session;
  return session?.outcome == SessionOutcome.upcoming &&
      session?.actualStartedAt == null;
}

class _WeekDragData {
  _WeekDragData(this.entry, this.segmentOffset);

  final _CalendarEntry entry;
  final Duration segmentOffset;
  Offset grabOffset = Offset.zero;
}

class _WeekDragCard extends StatefulWidget {
  const _WeekDragCard({
    required this.data,
    required this.child,
    required this.feedback,
  });

  final _WeekDragData data;
  final Widget child;
  final Widget feedback;

  @override
  State<_WeekDragCard> createState() => _WeekDragCardState();
}

class _WeekDragCardState extends State<_WeekDragCard> {
  final _scrollers = <EdgeDraggingAutoScroller>[];

  void _start() {
    for (final axis in Axis.values) {
      final scrollable = Scrollable.maybeOf(context, axis: axis);
      if (scrollable != null) {
        _scrollers.add(EdgeDraggingAutoScroller(scrollable, velocityScalar: 8));
      }
    }
  }

  void _update(DragUpdateDetails details) {
    for (final scroller in _scrollers) {
      final box = scroller.scrollable.context.findRenderObject() as RenderBox;
      final edge = math.min(44.0, box.size.shortestSide);
      final bounds = box.localToGlobal(Offset.zero) & box.size;
      if (bounds.inflate(edge / 2).contains(details.globalPosition)) {
        scroller.startAutoScrollIfNecessary(
          Rect.fromCenter(
            center: details.globalPosition,
            width: edge,
            height: edge,
          ),
        );
      } else {
        scroller.stopAutoScroll();
      }
    }
  }

  void _stop() {
    for (final scroller in _scrollers) {
      scroller.stopAutoScroll();
    }
    _scrollers.clear();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Draggable<_WeekDragData>(
    data: widget.data,
    maxSimultaneousDrags: 1,
    allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
    dragAnchorStrategy: (draggable, context, position) {
      return widget.data.grabOffset = childDragAnchorStrategy(
        draggable,
        context,
        position,
      );
    },
    onDragStarted: _start,
    onDragUpdate: _update,
    onDragEnd: (_) => _stop(),
    feedback: widget.feedback,
    childWhenDragging: Opacity(opacity: 0.28, child: widget.child),
    child: widget.child,
  );
}

typedef _WeekDropSite = ({int day, int minute});
typedef _WeekHover = ({double x, double y, Offset scroll});

class _WeekDropGrid extends StatefulWidget {
  const _WeekDropGrid({
    required this.dates,
    required this.dayWidth,
    required this.padding,
    required this.enabled,
    required this.onDrop,
    required this.child,
  });

  final List<DateTime> dates;
  final double dayWidth;
  final double padding;
  final bool enabled;
  final void Function(_WeekDragData, DateTime) onDrop;
  final Widget child;

  @override
  State<_WeekDropGrid> createState() => _WeekDropGridState();
}

class _WeekDropGridState extends State<_WeekDropGrid> {
  ScrollPosition? _horizontal;
  ScrollPosition? _vertical;
  _WeekHover? _hover;
  _WeekDropSite? _site;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _horizontal?.removeListener(_updateSite);
    _vertical?.removeListener(_updateSite);
    _horizontal = Scrollable.maybeOf(context, axis: Axis.horizontal)?.position;
    _vertical = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    _horizontal?.addListener(_updateSite);
    _vertical?.addListener(_updateSite);
  }

  @override
  void dispose() {
    _horizontal?.removeListener(_updateSite);
    _vertical?.removeListener(_updateSite);
    super.dispose();
  }

  Offset get _scrollOffset =>
      Offset(_horizontal?.pixels ?? 0, _vertical?.pixels ?? 0);

  _WeekHover _hoverAt(DragTargetDetails<_WeekDragData> details) {
    final box = context.findRenderObject() as RenderBox;
    final pointer = box.globalToLocal(details.offset + details.data.grabOffset);
    final top = box.globalToLocal(details.offset);
    return (x: pointer.dx, y: top.dy, scroll: _scrollOffset);
  }

  _WeekDropSite? _siteFor(_WeekHover? hover) {
    if (hover == null) return null;
    final delta = _scrollOffset - hover.scroll;
    final day = ((hover.x + delta.dx) / widget.dayWidth).floor();
    if (day < 0 || day >= widget.dates.length) return null;
    final minute =
        ((hover.y + delta.dy - widget.padding) / _weekDropStepMinutes)
            .round()
            .clamp(0, _dayMinutes ~/ _weekDropStepMinutes - 1) *
        _weekDropStepMinutes;
    return (day: day, minute: minute);
  }

  void _updateSite() {
    final site = _siteFor(_hover);
    if (site != _site) setState(() => _site = site);
  }

  void _clearSite() {
    _hover = null;
    _updateSite();
  }

  void _accept(DragTargetDetails<_WeekDragData> details) {
    final site = _siteFor(_hoverAt(details));
    _clearSite();
    if (site == null || !widget.enabled) return;
    final date = widget.dates[site.day];
    final hour = site.minute ~/ 60;
    final minute = site.minute % 60;
    final destination = DateTime(date.year, date.month, date.day, hour, minute);
    if (destination.hour != hour || destination.minute != minute) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('That time is skipped by a clock change.', '该时刻因时钟切换而跳过。'),
          ),
        ),
      );
      return;
    }
    widget.onDrop(details.data, destination);
  }

  @override
  Widget build(BuildContext context) => DragTarget<_WeekDragData>(
    onWillAcceptWithDetails: (_) => widget.enabled,
    onMove: (details) {
      _hover = _hoverAt(details);
      _updateSite();
    },
    onLeave: (_) => _clearSite(),
    onAcceptWithDetails: _accept,
    builder: (context, candidates, rejected) {
      final site = _site;
      final scheme = Theme.of(context).colorScheme;
      return Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (site != null && candidates.isNotEmpty)
            Positioned(
              left: site.day * widget.dayWidth + 2,
              width: widget.dayWidth - 4,
              height: 22,
              top: widget.padding + site.minute - 11,
              child: IgnorePointer(
                child: Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        child: Text(
                          TimeOfDay(
                            hour: site.minute ~/ 60,
                            minute: site.minute % 60,
                          ).format(context),
                          style: TextStyle(
                            fontSize: 10,
                            color: scheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Divider(color: scheme.primary, thickness: 2),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
