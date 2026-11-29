part of 'calendar_view.dart';

const _dayMinutes = 24 * 60;
const _reminderRailWidth = 30.0;
const _reminderSize = 24.0;

typedef _WeekReminder = ({
  DateTime at,
  String title,
  String source,
  VoidCallback open,
});

class _WeekBlock {
  _WeekBlock(this.entry, this.start, this.end, this.bottom, this.segmentOffset);

  final _CalendarEntry entry;
  final double start;
  final double end;
  final double bottom;
  final Duration segmentOffset;
  int lane = 0;
  int laneCount = 1;
}

class _WeekDayLayout {
  _WeekDayLayout(this.date, this.reminders);

  final DateTime date;
  final List<_WeekReminder> reminders;
  final untimed = <_CalendarEntry>[];
  final timed = <_WeekBlock>[];

  void placeEntries(List<_CalendarEntry> entries, double minHeight) {
    final tomorrow = DateTime(date.year, date.month, date.day + 1);
    for (final entry in entries) {
      final startsAt = entry.event?.startsAt ?? entry.session?.startsAt;
      final endsAt = entry.event?.endsAt ?? entry.session?.endsAt;
      if (startsAt == null || endsAt == null || entry.event?.allDay == true) {
        untimed.add(entry);
        continue;
      }
      final continues = startsAt.isBefore(date);
      final start = continues ? 0.0 : _wallMinute(startsAt);
      final end = !endsAt.isBefore(tomorrow)
          ? _dayMinutes.toDouble()
          : _wallMinute(endsAt);
      // On a clock rollback, a real interval can end at an earlier wall time.
      final visibleEnd = end > start
          ? end
          : math.min(
              _dayMinutes.toDouble(),
              start + endsAt.difference(startsAt).inSeconds / 60,
            );
      timed.add(
        _WeekBlock(
          entry,
          start,
          end,
          math.max(visibleEnd, start + minHeight),
          continues ? date.difference(startsAt) : Duration.zero,
        ),
      );
    }
    timed.sort((a, b) {
      final byStart = a.start.compareTo(b.start);
      return byStart != 0 ? byStart : b.bottom.compareTo(a.bottom);
    });

    // Each connected set of overlaps gets its own lane count. Later, unrelated
    // entries can use the full day column again.
    final laneEnds = <double>[];
    var groupStart = 0;
    var groupEnd = 0.0;
    for (var i = 0; i < timed.length; i++) {
      final block = timed[i];
      if (block.start >= groupEnd) {
        for (var j = groupStart; j < i; j++) {
          timed[j].laneCount = laneEnds.length;
        }
        laneEnds.clear();
        groupStart = i;
      }
      final freeLane = laneEnds.indexWhere((end) => end <= block.start);
      if (freeLane < 0) {
        block.lane = laneEnds.length;
        laneEnds.add(block.bottom);
      } else {
        block.lane = freeLane;
        laneEnds[freeLane] = block.bottom;
      }
      groupEnd = math.max(groupEnd, block.bottom);
    }
    for (var i = groupStart; i < timed.length; i++) {
      timed[i].laneCount = laneEnds.length;
    }
  }
}

double _wallMinute(DateTime instant) {
  final local = instant.toLocal();
  return local.hour * 60 + local.minute + local.second / 60;
}

extension _CalendarWeekTimeline on _CalendarViewState {
  Widget _weekGrid(AppController controller) {
    final start = weekStart;
    final ot = OnetakeTheme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final scale = scaler.scale(13) / 13;
    final gutter = math.max(66.0, 64 * scale);
    final padding = math.max(15.0, 10 * scale);
    final minBlockHeight = math.max(19.0, scaler.scale(11) * 1.2 + 5);
    final spanning = _spanningTaskBars(controller, start);
    final spanningIds = {for (final bar in spanning) bar.task.id};
    final reminders = _weekReminders(controller, start);
    final days = List.generate(7, (index) {
      final date = DateTime(start.year, start.month, start.day + index);
      return _WeekDayLayout(date, reminders[localDate(date)] ?? const [])
        ..placeEntries(
          _entries(controller, date, excludeTaskIds: spanningIds),
          minBlockHeight,
        );
    });
    final hasUntimedEntries = days.any((day) => day.untimed.isNotEmpty);
    final firstMinute = [
      8 * 60.0,
      for (final day in days) ...[
        if (day.timed.isNotEmpty) day.timed.first.start,
        if (day.reminders.isNotEmpty) _wallMinute(day.reminders.first.at),
      ],
    ].reduce(math.min);

    return LayoutBuilder(
      builder: (context, bounds) {
        final minDayWidth = math.max(108.0, 96 * scale);
        final width = math.max(bounds.maxWidth, gutter + minDayWidth * 7);
        final dayWidth = (width - gutter) / 7;
        final label = Padding(
          padding: const EdgeInsets.fromLTRB(4, 7, 8, 0),
          child: Text(
            tr('All day', '全天'),
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 11, color: ot.mute),
          ),
        );
        return _WeekTimelineViewport(
          width: width,
          height: bounds.maxHeight,
          initialOffset: (firstMinute / 60).floor() * 60.0,
          header: Column(
            children: [
              Row(
                children: [
                  SizedBox(width: gutter),
                  for (final day in days)
                    Expanded(child: _weekDayHeader(day.date, ot)),
                ],
              ),
              if (hasUntimedEntries || spanning.isNotEmpty)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: ot.deepSurface.withValues(alpha: 0.26),
                    border: Border(bottom: BorderSide(color: ot.hairline)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: gutter, child: label),
                      Expanded(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: math.min(112, bounds.maxHeight / 3),
                          ),
                          child: SingleChildScrollView(
                            primary: false,
                            child: Column(
                              children: [
                                if (spanning.isNotEmpty)
                                  _weekSpanningBand(
                                    spanning,
                                    width - gutter,
                                    ot,
                                  ),
                                if (hasUntimedEntries)
                                  IntrinsicHeight(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        for (final day in days)
                                          Expanded(
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                border: Border(
                                                  right: BorderSide(
                                                    color: ot.hairline,
                                                  ),
                                                ),
                                              ),
                                              child: Padding(
                                                padding: const EdgeInsets.all(
                                                  3,
                                                ),
                                                child: Column(
                                                  children: day.untimed
                                                      .map(_monthEntry)
                                                      .toList(),
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          timeline: SizedBox(
            height: _dayMinutes + padding + math.max(padding, minBlockHeight),
            child: Stack(
              children: [
                for (var minute = 0; minute <= _dayMinutes; minute += 30)
                  Positioned(
                    top: padding + minute,
                    left: gutter,
                    right: 0,
                    child: ColoredBox(
                      color: minute % 60 == 0
                          ? ot.hairline
                          : ot.hairline.withValues(alpha: ot.hairline.a * 0.4),
                      child: const SizedBox(height: 1),
                    ),
                  ),
                for (var hour = 0; hour < 24; hour++)
                  Positioned(
                    left: 0,
                    width: gutter - 9,
                    top: padding + hour * 60 - 10 * scale,
                    height: 20 * scale,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        _formatWeekMinute(hour * 60.0),
                        maxLines: 1,
                        style: ot.monoStyle.copyWith(
                          fontSize: 11,
                          color: ot.mute,
                        ),
                      ),
                    ),
                  ),
                Positioned.fill(
                  left: gutter,
                  child: _WeekDropGrid(
                    dates: [for (final date in days) date.date],
                    dayWidth: dayWidth,
                    padding: padding,
                    enabled: !_savingWeekMove,
                    onDrop: _saveWeekMove,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final date in days)
                          Expanded(
                            child: _weekDayColumn(date, dayWidth, padding, ot),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _weekDayColumn(
    _WeekDayLayout day,
    double width,
    double padding,
    OnetakeTheme ot,
  ) {
    final today = DateUtils.isSameDay(day.date, DateTime.now());
    final weekend = day.date.weekday >= DateTime.saturday;
    final reminderWidth = day.reminders.isEmpty ? 0.0 : _reminderRailWidth;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: () => _showDayPreview(day.date),
            onSecondaryTapDown: (details) {
              final minute =
                  ((details.localPosition.dy - padding) / 15).floor().clamp(
                    0,
                    95,
                  ) *
                  15;
              _showCreateMenu(
                day.date,
                details.globalPosition,
                time: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
              );
            },
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: today
                    ? ot.accent.withValues(alpha: 0.055)
                    : weekend
                    ? ot.deepSurface.withValues(alpha: 0.22)
                    : null,
                border: Border(right: BorderSide(color: ot.hairline)),
              ),
            ),
          ),
        ),
        for (final block in day.timed)
          _positionWeekBlock(block, width, reminderWidth, padding, ot),
        if (day.reminders.isNotEmpty)
          ..._weekReminderMarkers(day.reminders, padding),
      ],
    );
  }

  Widget _positionWeekBlock(
    _WeekBlock block,
    double width,
    double leadingInset,
    double padding,
    OnetakeTheme ot,
  ) {
    final laneWidth = (width - leadingInset) / block.laneCount;
    final margin = math.min(3.0, laneWidth / 5);
    final cardWidth = laneWidth - 2 * margin;
    final height = block.bottom - block.start;
    final draggable = !_savingWeekMove && _canMoveWeekEntry(block.entry);
    final card = _weekTimedCard(block, ot, draggable: draggable);
    return Positioned(
      left: leadingInset + block.lane * laneWidth + margin,
      width: cardWidth,
      top: padding + block.start,
      height: height,
      child: draggable
          ? _WeekDragCard(
              data: _WeekDragData(block.entry, block.segmentOffset),
              feedback: SizedBox(
                width: cardWidth,
                height: math.min(height, 62),
                child: Opacity(opacity: 0.84, child: card),
              ),
              child: card,
            )
          : card,
    );
  }

  Widget _weekTimedCard(
    _WeekBlock block,
    OnetakeTheme ot, {
    required bool draggable,
  }) {
    final entry = block.entry;
    final event = entry.event;
    final cancelled = event?.cancelled == true;
    final conflicts = event == null || cancelled
        ? 0
        : _eventConflictCount(event);
    final scheme = Theme.of(context).colorScheme;
    final eventColor = event == null
        ? null
        : ref.read(appControllerProvider).effectiveEventColor(event);
    final accent = event == null
        ? scheme.tertiary
        : eventColor == null
        ? ot.accent
        : Color(eventColor);
    final startTime = _formatWeekMinute(block.start);
    final endTime = _formatWeekMinute(block.end);
    final range = '$startTime – $endTime';
    final tooltip =
        '$range\n${entry.label.replaceAll('\n', ' · ')}'
        '${cancelled ? '\n${tr('Cancelled', '已取消')}' : ''}'
        '${conflicts > 0 ? '\n${tr('Overlapping items: $conflicts', '冲突条目：$conflicts')}' : ''}'
        '${draggable ? '\n${tr('Drag to change the time', '拖动可改时间')}' : ''}';
    final title = event?.title ?? entry.sessionTitle!;
    final radius = BorderRadius.circular(5);
    final scaler = MediaQuery.textScalerOf(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Color.alphaBlend(
          accent.withValues(alpha: cancelled ? 0.08 : 0.17),
          ot.cardSurface,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: accent.withValues(alpha: 0.38)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: draggable ? SystemMouseCursors.grab : null,
          onTap: () => _openEntry(entry),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final showTitle = bounds.maxWidth >= 25;
              final showTime =
                  bounds.maxHeight >= scaler.scale(24) * 1.2 + 4 &&
                  bounds.maxWidth >= scaler.scale(30) + 10;
              final wrapTitle =
                  bounds.maxHeight >= scaler.scale(35) * 1.2 + 4 &&
                  bounds.maxWidth >= scaler.scale(72);
              final timeLabel =
                  bounds.maxWidth >= scaler.scale(range.length * 6) + 10
                  ? range
                  : bounds.maxWidth >= scaler.scale(60) + 10 &&
                        bounds.maxHeight >= scaler.scale(45) * 1.2 + 4
                  ? '$startTime\n– $endTime'
                  : _formatWeekMinute(block.start, compact: true);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: math.min(3, bounds.maxWidth),
                    height: bounds.maxHeight,
                    child: ColoredBox(color: cancelled ? ot.mute : accent),
                  ),
                  if (showTitle)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 2, 3, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    title,
                                    maxLines: wrapTitle ? 2 : 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      height: 1.2,
                                      fontWeight: FontWeight.w600,
                                      color: cancelled ? ot.mute : ot.ink,
                                      decoration: cancelled
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                ),
                                if (conflicts > 0 && bounds.maxWidth >= 56)
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    size: 12,
                                    color: scheme.error,
                                  ),
                              ],
                            ),
                            if (showTime)
                              Text(
                                timeLabel,
                                softWrap: false,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: ot.monoStyle.copyWith(
                                  fontSize: 10,
                                  height: 1.2,
                                  color: ot.mute,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Map<String, List<_WeekReminder>> _weekReminders(
    AppController controller,
    DateTime weekStart,
  ) {
    final reminders = <String, List<_WeekReminder>>{};
    final nextWeek = DateTime(
      weekStart.year,
      weekStart.month,
      weekStart.day + 7,
    );
    void add(DateTime at, String title, String source, VoidCallback open) {
      if (at.isBefore(weekStart) || !at.isBefore(nextWeek)) return;
      reminders.putIfAbsent(localDate(at.toLocal()), () => []).add((
        at: at,
        title: title,
        source: source,
        open: open,
      ));
    }

    if (controller.calendarContent != CalendarContent.tasksOnly) {
      for (final event in controller.events) {
        final minutes = event.reminderMinutes;
        if (event.cancelled || minutes == null || minutes < 0) continue;
        add(
          event.startsAt.subtract(Duration(minutes: minutes)),
          event.title,
          'event:${event.id}',
          () => _editEvent(event),
        );
      }
    }
    if (controller.calendarContent != CalendarContent.eventsOnly) {
      final now = DateTime.now();
      final nextSessions = <String, DateTime>{};
      for (final session in controller.sessions) {
        if (session.outcome != SessionOutcome.upcoming ||
            !session.endsAt.isAfter(now)) {
          continue;
        }
        final current = nextSessions[session.taskId];
        if (current == null || session.startsAt.isBefore(current)) {
          nextSessions[session.taskId] = session.startsAt;
        }
      }
      for (final task in controller.tasks) {
        if (!task.isOpen) continue;
        final notification = task.notification;
        final at = switch (notification.mode) {
          'custom' => notification.at,
          'session' => nextSessions[task.id]?.subtract(
            Duration(minutes: notification.minutesBefore),
          ),
          _ => null,
        };
        if (at != null) {
          add(at, task.title, 'task:${task.id}', () => widget.onTaskTap(task));
        }
      }
    }
    for (final day in reminders.values) {
      day.sort((a, b) => _wallMinute(a.at).compareTo(_wallMinute(b.at)));
    }
    return reminders;
  }

  Iterable<Widget> _weekReminderMarkers(
    List<_WeekReminder> reminders,
    double padding,
  ) sync* {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = dark ? const Color(0xfff4d17d) : const Color(0xffae6c23);
    var i = 0;
    while (i < reminders.length) {
      final markerMinute = _wallMinute(reminders[i].at);
      var end = i + 1;
      while (end < reminders.length &&
          _wallMinute(reminders[end].at) - markerMinute < _reminderSize) {
        end++;
      }
      final group = reminders.sublist(i, end);
      final grouped = group.length > 1;
      final goldCurl = !grouped && _showsGoldCurl(group.single);
      final label = group.length == 1
          ? '${tr('Reminder', '提醒')} · ${_reminderTime(group.single)}\n${group.single.title}'
          : '${tr('${group.length} reminders', '${group.length} 条提醒')}\n'
                '${group.map((item) => '${_reminderTime(item)} · ${item.title}').join('\n')}';
      if (grouped) {
        for (final reminder in group) {
          yield Positioned(
            left: _reminderRailWidth - 4,
            top: padding + _wallMinute(reminder.at) - 1.5,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(color: gold, shape: BoxShape.circle),
                child: const SizedBox.square(dimension: 3),
              ),
            ),
          );
        }
      }
      yield Positioned(
        top: padding + markerMinute - _reminderSize / 2,
        left: 1,
        width: _reminderSize,
        height: _reminderSize,
        child: Tooltip(
          message: label,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: group.length == 1
                  ? group.single.open
                  : () => _showReminderGroup(group),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Image.asset(
                    goldCurl
                        ? 'assets/calendar/hestus-gift.png'
                        : 'assets/calendar/korok-seed.png',
                    key: ValueKey(
                      goldCurl
                          ? 'calendar-reminder-easter-egg'
                          : 'calendar-reminder-seed',
                    ),
                    width: 19,
                    height: 19,
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                  ),
                  if (grouped)
                    Positioned(
                      top: 4,
                      right: 4,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: gold,
                          shape: BoxShape.circle,
                        ),
                        child: const SizedBox.square(dimension: 3),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      i = end;
    }
  }

  bool _showsGoldCurl(_WeekReminder reminder) {
    // Use the saved source and UTC trigger so reopening the calendar keeps the
    // same icon. Eight values of the first digest byte give a 1-in-32 chance.
    final identity =
        '${reminder.source}:${reminder.at.toUtc().toIso8601String()}';
    return sha256.convert(utf8.encode(identity)).bytes.first < 8;
  }

  String _reminderTime(_WeekReminder reminder) =>
      TimeOfDay.fromDateTime(reminder.at.toLocal()).format(context);

  Future<void> _showReminderGroup(List<_WeekReminder> reminders) async {
    final open = await showDialog<VoidCallback>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Reminders', '提醒')),
        content: SizedBox(
          width: 300,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final reminder in reminders)
                ListTile(
                  title: Text(reminder.title),
                  subtitle: Text(_reminderTime(reminder)),
                  onTap: () => Navigator.pop(dialogContext, reminder.open),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted) open?.call();
  }

  String _formatWeekMinute(double minute, {bool compact = false}) {
    final time = TimeOfDay(
      hour: minute.floor() ~/ 60 % 24,
      minute: minute.floor() % 60,
    );
    return compact
        ? MaterialLocalizations.of(context)
              .formatTimeOfDay(time, alwaysUse24HourFormat: true)
        : time.format(context);
  }
}

class _WeekTimelineViewport extends StatefulWidget {
  const _WeekTimelineViewport({
    required this.width,
    required this.height,
    required this.initialOffset,
    required this.header,
    required this.timeline,
  });

  final double width;
  final double height;
  final double initialOffset;
  final Widget header;
  final Widget timeline;

  @override
  State<_WeekTimelineViewport> createState() => _WeekTimelineViewportState();
}

class _WeekTimelineViewportState extends State<_WeekTimelineViewport> {
  final horizontal = ScrollController();
  late final vertical = ScrollController(
    initialScrollOffset: widget.initialOffset,
  );

  @override
  void didUpdateWidget(covariant _WeekTimelineViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialOffset != oldWidget.initialOffset &&
        vertical.hasClients &&
        vertical.offset == oldWidget.initialOffset) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            vertical.hasClients &&
            vertical.offset == oldWidget.initialOffset) {
          vertical.jumpTo(
            widget.initialOffset.clamp(0, vertical.position.maxScrollExtent),
          );
        }
      });
    }
  }

  @override
  void dispose() {
    horizontal.dispose();
    vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final contents = SizedBox(
        width: widget.width,
        height: widget.height,
        child: Column(
          children: [
            widget.header,
            Expanded(
              child: SingleChildScrollView(
                controller: vertical,
                child: widget.timeline,
              ),
            ),
          ],
        ),
      );
      if (widget.width <= bounds.maxWidth) return contents;
      return Scrollbar(
        controller: horizontal,
        thumbVisibility: true,
        notificationPredicate: (notification) =>
            notification.metrics.axis == Axis.horizontal,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: SingleChildScrollView(
            controller: horizontal,
            scrollDirection: Axis.horizontal,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context),
              child: contents,
            ),
          ),
        ),
      );
    },
  );
}
