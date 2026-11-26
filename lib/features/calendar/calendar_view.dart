import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/models.dart';
import '../../l10n/app_locale.dart';
import '../../theme/onetake_theme.dart';
import '../shared/onetake_controls.dart';
import '../shared/onetake_motion.dart';
import '../../l10n/failure_message.dart';
import 'event_editor.dart';
import '../shared/icon_picker.dart';
import '../shared/about_view_button.dart';
import '../shared/weekdays.dart';
import 'session_editor.dart';

enum CalendarMode { day, week, month }

int monthEntryCapacity(double cellHeight, double textScale) {
  final rowHeight = 32.0 * textScale.clamp(1.0, 2.0);
  return ((cellHeight - 34) / rowHeight).floor().clamp(0, 30);
}

class CalendarView extends ConsumerStatefulWidget {
  const CalendarView({
    super.key,
    this.initialDate,
    required this.onTaskTap,
    required this.onSmartReschedule,
    required this.onAddTask,
  });
  final DateTime? initialDate;
  final void Function(LifeTask task) onTaskTap;
  final VoidCallback onSmartReschedule;
  final void Function(DateTime date) onAddTask;

  @override
  ConsumerState<CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends ConsumerState<CalendarView> {
  DateTime selected = DateTime.now();
  CalendarMode mode = CalendarMode.week;

  @override
  void initState() {
    super.initState();
    selected = widget.initialDate ?? selected;
    final controller = ref.read(appControllerProvider);
    mode = CalendarMode.values.byName(
      controller.lastCalendarMode ??
          controller.customization.calendarDefaultView,
    );
  }

  DateTime get day => DateTime(selected.year, selected.month, selected.day);
  DateTime get weekStart {
    final first = ref.read(appControllerProvider).firstWeekday;
    return DateTime(
      day.year,
      day.month,
      day.day - (day.weekday - first + 7) % 7,
    );
  }

  void _setMode(CalendarMode value) {
    setState(() => mode = value);
    ref.read(appControllerProvider).setLastCalendarMode(value.name);
  }

  Future<void> _move(int direction) async {
    setState(() {
      selected = switch (mode) {
        CalendarMode.day => DateTime(day.year, day.month, day.day + direction),
        CalendarMode.week => DateTime(
          day.year,
          day.month,
          day.day + 7 * direction,
        ),
        CalendarMode.month => _shiftMonth(direction),
      };
    });
    await _loadSelectedMonth();
  }

  Future<void> _loadSelectedMonth() async {
    try {
      await ref.read(appControllerProvider).ensureRecurringMonth(selected);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(
                error,
                'Could not load recurring tasks.',
                '无法加载重复任务。',
              ),
            ),
          ),
        );
      }
    }
  }

  DateTime _shiftMonth(int direction) {
    final first = DateTime(day.year, day.month + direction);
    final lastDay = DateUtils.getDaysInMonth(first.year, first.month);
    return DateTime(first.year, first.month, day.day.clamp(1, lastDay));
  }

  Future<void> _editEvent([FixedEvent? event, DateTime? initialDate]) async {
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: SizedBox(
          width: 500,
          height: (MediaQuery.sizeOf(context).height - 48).clamp(0.0, 650.0),
          child: EventEditor(
            event: event,
            initialDay: initialDate ?? day,
            onClose: () => Navigator.pop(context),
          ),
        ),
      ),
    );
    if (mounted) await _loadSelectedMonth();
  }

  Future<void> _showCreateMenu(DateTime date, Offset position) async {
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: [
        PopupMenuItem(
          value: 'event',
          child: Text(
            date.hour == 0
                ? tr('Add Event', '添加日程事件')
                : tr('Add Event at this time', '在此时间添加日程事件'),
          ),
        ),
        PopupMenuItem(value: 'task', child: Text(tr('Add Task', '添加任务'))),
      ],
    );
    if (!mounted) return;
    if (action == 'event') await _editEvent(null, date);
    if (action == 'task') widget.onAddTask(date);
  }

  Future<void> _showDayPreview(DateTime date) async {
    final entries = _entries(ref.read(appControllerProvider), date);
    await showDialog<void>(
      context: context,
      builder: (popupContext) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 350, maxHeight: 440),
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              ListTile(
                title: Text(
                  MaterialLocalizations.of(popupContext).formatFullDate(date),
                ),
                trailing: IconButton(
                  tooltip: tr('Close preview', '关闭预览'),
                  onPressed: () => Navigator.pop(popupContext),
                  icon: const Icon(Icons.close),
                ),
              ),
              for (final entry in entries)
                ListTile(
                  dense: true,
                  leading: Icon(
                    entry.event != null
                        ? Icons.event_outlined
                        : entry.session != null
                        ? Icons.schedule
                        : Icons.task_alt_outlined,
                  ),
                  title: Text(
                    entry.label,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: entry.event?.cancelled == true
                      ? Text(tr('Cancelled', '已取消'))
                      : entry.event != null && entry.event!.details.isNotEmpty
                      ? Text(
                          entry.event!.details
                              .map(
                                (item) =>
                                    '${eventDetailTypeLabel(item.typeId, item.label)}${tr(': ', '：')}${item.value}',
                              )
                              .join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        )
                      : entry.task == null
                      ? null
                      : Text(taskStatusLabel(entry.task!.status)),
                  onTap: () {
                    Navigator.pop(popupContext);
                    if (entry.event != null) {
                      _editEvent(entry.event);
                    } else if (entry.session != null) {
                      _editSession(entry.session);
                    } else {
                      widget.onTaskTap(entry.task!);
                    }
                  },
                ),
              const Divider(height: 1),
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    onPressed: () {
                      Navigator.pop(popupContext);
                      _editEvent(null, date);
                    },
                    child: Text(tr('Add Event', '添加日程事件')),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(popupContext);
                      widget.onAddTask(date);
                    },
                    child: Text(tr('Add Task', '添加任务')),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(popupContext);
                      setState(() {
                        selected = date;
                        mode = CalendarMode.day;
                      });
                      ref
                          .read(appControllerProvider)
                          .setLastCalendarMode('day');
                    },
                    child: Text(tr('Open Day View', '打开日视图')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editSession([WorkSession? session]) async {
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: SizedBox(
          width: 460,
          height: 550,
          child: SessionEditor(
            session: session,
            initialDay: day,
            onClose: () => Navigator.pop(context),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 14),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text(
                tr('Calendar', '日历'),
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              AboutViewButton(
                description: tr(
                  'See planned tasks, fixed events, and work sessions by day, week, or month. Move between dates and open an item to inspect or edit it.',
                  '按日、周或月查看计划任务、日程事件和专注时段。可在日期间切换并打开条目进行查看或编辑。',
                ),
              ),
              OnetakePressScale(
                child: OutlinedButton(
                  onPressed: () {
                    setState(() => selected = DateTime.now());
                    _loadSelectedMonth();
                  },
                  child: Text(tr('Today', '今天')),
                ),
              ),
              OnetakePressScale(
                scaleDown: 0.93,
                hoverScale: 1.04,
                child: IconButton(
                  tooltip: tr('Previous period', '上一时段'),
                  onPressed: () => _move(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
              ),
              OnetakePressScale(
                scaleDown: 0.93,
                hoverScale: 1.04,
                child: IconButton(
                  tooltip: tr('Next period', '下一时段'),
                  onPressed: () => _move(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ),
              SizedBox(
                width: 240,
                child: Text(
                  _periodLabel(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              SegmentedButton<CalendarMode>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: CalendarMode.day,
                    label: SizedBox(
                      width: 48,
                      child: Center(child: Text(tr('Day', '日'))),
                    ),
                  ),
                  ButtonSegment(
                    value: CalendarMode.week,
                    label: SizedBox(
                      width: 48,
                      child: Center(child: Text(tr('Week', '周'))),
                    ),
                  ),
                  ButtonSegment(
                    value: CalendarMode.month,
                    label: SizedBox(
                      width: 48,
                      child: Center(child: Text(tr('Month', '月'))),
                    ),
                  ),
                ],
                selected: {mode},
                onSelectionChanged: (value) => _setMode(value.first),
              ),
              SegmentedButton<CalendarContent>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: CalendarContent.both,
                    label: Text(tr('Both', '全部')),
                  ),
                  ButtonSegment(
                    value: CalendarContent.eventsOnly,
                    label: Text(tr('Events only', '仅事件')),
                  ),
                  ButtonSegment(
                    value: CalendarContent.tasksOnly,
                    label: Text(tr('Tasks only', '仅任务')),
                  ),
                ],
                selected: {controller.calendarContent},
                onSelectionChanged: (value) async {
                  try {
                    await controller.setCalendarContent(value.first);
                  } catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            failureMessage(
                              error,
                              'Could not save calendar filter.',
                              '无法保存日历筛选。',
                            ),
                          ),
                        ),
                      );
                    }
                  }
                },
              ),
              OnetakePressScale(
                child: FilledButton.icon(
                  onPressed: () => _editEvent(),
                  icon: const Icon(Icons.add),
                  label: Text(tr('Event', '日程事件')),
                ),
              ),
              OnetakePressScale(
                child: OutlinedButton.icon(
                  onPressed: controller.tasks.any((task) => task.isOpen)
                      ? () => _editSession()
                      : null,
                  icon: const Icon(Icons.schedule),
                  label: Text(tr('Work session', '专注时段')),
                ),
              ),
              OnetakePressScale(
                child: OutlinedButton.icon(
                  onPressed: controller.sessions.isEmpty
                      ? null
                      : widget.onSmartReschedule,
                  icon: const Icon(Icons.auto_fix_high),
                  label: Text(tr('Reschedule', '智能重排')),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: OnetakeViewTransition(
            child: KeyedSubtree(
              key: ValueKey('${mode.name}:${localDate(day)}'),
              child: switch (mode) {
                CalendarMode.day => _dayList(controller, day),
                CalendarMode.week => _weekGrid(controller),
                CalendarMode.month => _monthGrid(controller),
              },
            ),
          ),
        ),
      ],
    );
  }

  String _periodLabel() {
    final dates = MaterialLocalizations.of(context);
    if (mode == CalendarMode.day) return dates.formatShortDate(day);
    if (mode == CalendarMode.week) {
      final last = DateTime(weekStart.year, weekStart.month, weekStart.day + 6);
      return '${dates.formatCompactDate(weekStart)} – ${dates.formatCompactDate(last)}';
    }
    return monthYearLabel(day.year, day.month);
  }

  Widget _dayList(AppController controller, DateTime date) {
    final entries = _entries(controller, date);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              tr(
                'No planned tasks, deadlines, or events on this day.',
                '当天没有计划任务、截止项或日程事件。',
              ),
            ),
          ),
        ...entries.map((entry) => _entryTile(entry)),
        const SizedBox(height: 12),
        Text(
          tr('Time slots', '时间段'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        for (var hour = 7; hour <= 22; hour++)
          GestureDetector(
            onSecondaryTapDown: (details) => _showCreateMenu(
              DateTime(date.year, date.month, date.day, hour),
              details.globalPosition,
            ),
            child: Container(
              height: 42,
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
              ),
              child: Text(
                TimeOfDay(hour: hour, minute: 0).format(context),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
      ],
    );
  }

  Widget _weekGrid(AppController controller) => LayoutBuilder(
    builder: (context, bounds) {
      if (bounds.maxWidth < 650) {
        return ListView(
          children: List.generate(7, (index) {
            final date = DateTime(
              weekStart.year,
              weekStart.month,
              weekStart.day + index,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GestureDetector(
                  onSecondaryTapDown: (details) =>
                      _showCreateMenu(date, details.globalPosition),
                  child: InkWell(
                    onTap: () => _showDayPreview(date),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                      child: Text(
                        MaterialLocalizations.of(context).formatFullDate(date),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ),
                ),
                ..._entries(controller, date).map(_entryTile),
              ],
            );
          }),
        );
      }
      final spanningBars = _spanningTaskBars(controller, weekStart);
      final spanningIds = {for (final bar in spanningBars) bar.task.id};
      final ot = OnetakeTheme.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: List.generate(7, (index) {
              final date = DateTime(
                weekStart.year,
                weekStart.month,
                weekStart.day + index,
              );
              return Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(
                      right: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                  child: _weekDayHeader(date, ot),
                ),
              );
            }),
          ),
          if (spanningBars.isNotEmpty)
            _weekSpanningBand(spanningBars, bounds.maxWidth, ot),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: List.generate(7, (index) {
                final date = DateTime(
                  weekStart.year,
                  weekStart.month,
                  weekStart.day + index,
                );
                final entries = _entries(
                  controller,
                  date,
                  excludeTaskIds: spanningIds,
                );
                return Expanded(
                  child: GestureDetector(
                    onSecondaryTapDown: (details) =>
                        _showCreateMenu(date, details.globalPosition),
                    onTap: () => _showDayPreview(date),
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border(
                          right: BorderSide(
                            color: Theme.of(context).colorScheme.outlineVariant,
                          ),
                        ),
                      ),
                      child: ListView(
                        children: entries
                            .map((entry) => _entryTile(entry, compact: true))
                            .toList(),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      );
    },
  );

  Widget _weekDayHeader(DateTime date, OnetakeTheme ot) {
    final isToday = localDate(date) == localDate(DateTime.now());
    return GestureDetector(
      onSecondaryTapDown: (details) =>
          _showCreateMenu(date, details.globalPosition),
      child: InkWell(
        onTap: () => _showDayPreview(date),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: isToday ? ot.cardSurface : null,
            border: Border(
              top: BorderSide(
                color: isToday ? ot.accent : Colors.transparent,
                width: 2,
              ),
              bottom: BorderSide(color: ot.hairline),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                weekdayShortLabel(date.weekday),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: isToday ? FontWeight.w600 : FontWeight.w500,
                  color: isToday ? ot.accent : ot.mute,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: isToday ? 7 : 2,
                  vertical: 1.5,
                ),
                decoration: isToday
                    ? BoxDecoration(
                        color: ot.accent,
                        borderRadius: BorderRadius.circular(999),
                      )
                    : null,
                child: Text(
                  '${date.day}',
                  style: ot.monoStyle.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: isToday
                        ? OnetakeTheme.readableOn(ot.accent)
                        : ot.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _weekSpanningBand(
    List<_SpanningTaskBar> bars,
    double totalWidth,
    OnetakeTheme ot,
  ) {
    final laneCount = bars.fold<int>(
      0,
      (maxLane, bar) => bar.lane + 1 > maxLane ? bar.lane + 1 : maxLane,
    );
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final laneHeight = (28.0 * textScale).clamp(28.0, 42.0);
    const laneGap = 4.0;
    const verticalPadding = 6.0;
    final contentHeight =
        verticalPadding * 2 +
        laneCount * laneHeight +
        (laneCount > 1 ? (laneCount - 1) * laneGap : 0);
    final colWidth = totalWidth / 7;

    final stack = SizedBox(
      height: contentHeight,
      child: Stack(
        children: [
          Positioned.fill(
            child: Row(
              children: List.generate(
                7,
                (_) => Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border(
                        right: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          for (final bar in bars)
            Positioned(
              left: bar.startCol * colWidth + (bar.clippedLeft ? 0 : 4),
              width:
                  (bar.endCol - bar.startCol + 1) * colWidth -
                  (bar.clippedLeft ? 0 : 4) -
                  (bar.clippedRight ? 0 : 5),
              top: verticalPadding + bar.lane * (laneHeight + laneGap),
              height: laneHeight,
              child: _spanningBarWidget(bar, ot, compact: false),
            ),
        ],
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: ot.deepSurface.withValues(alpha: 0.45),
        border: Border(bottom: BorderSide(color: ot.hairline)),
      ),
      child: contentHeight > 148
          ? SizedBox(height: 148, child: SingleChildScrollView(child: stack))
          : stack,
    );
  }

  Widget _spanningBarWidget(
    _SpanningTaskBar bar,
    OnetakeTheme ot, {
    required bool compact,
  }) {
    final task = bar.task;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final completed = task.status == TaskStatus.completed;
    final fillColor = completed
        ? ot.cardSurface
        : Color.lerp(ot.cardSurface, ot.accent, isDark ? 0.20 : 0.12)!;
    final borderColor = completed
        ? ot.hairline
        : ot.accent.withValues(alpha: isDark ? 0.45 : 0.35);
    final radius = BorderRadius.horizontal(
      left: bar.clippedLeft ? Radius.zero : Radius.circular(compact ? 5 : 8),
      right: bar.clippedRight ? Radius.zero : Radius.circular(compact ? 5 : 8),
    );
    final rangeLabel = _shortDateRange(task.scheduledDate!, task.deadlineDate!);
    final displayTitle = bar.parentTitle == null
        ? task.title
        : '${bar.parentTitle} · ${task.title}';
    final tooltipText =
        '$displayTitle\n${tr('Plan', '计划')}: ${task.scheduledDate} → ${tr('Deadline', '截止')}: ${task.deadlineDate}';

    return Tooltip(
      message: tooltipText,
      child: Material(
        color: fillColor,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: borderColor, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('calendar-spanning-task-${task.id}'),
          onTap: () => widget.onTaskTap(task),
          child: Row(
            children: [
              if (!bar.clippedLeft)
                Container(
                  width: compact ? 2.5 : 3.5,
                  color: completed ? ot.mute : ot.accent,
                ),
              SizedBox(width: compact ? 4 : 7),
              if (bar.clippedLeft) ...[
                Icon(
                  Icons.chevron_left_rounded,
                  size: compact ? 12 : 14,
                  color: ot.mute,
                ),
                const SizedBox(width: 2),
              ],
              Icon(
                completed ? Icons.check_circle : Icons.check_circle_outline,
                size: compact ? 11.5 : 14,
                color: completed ? ot.mute : ot.accent,
              ),
              SizedBox(width: compact ? 4 : 6),
              Expanded(
                child: Text(
                  displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 10.5 : 12,
                    fontWeight: FontWeight.w600,
                    color: completed ? ot.mute : ot.ink,
                    decoration: completed ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              if (!compact) ...[
                const SizedBox(width: 6),
                Text(
                  rangeLabel,
                  style: ot.monoStyle.copyWith(
                    fontSize: 10.5,
                    color: completed
                        ? ot.mute.withValues(alpha: 0.7)
                        : ot.accent,
                  ),
                ),
              ],
              if (bar.clippedRight) ...[
                const SizedBox(width: 2),
                Icon(
                  Icons.chevron_right_rounded,
                  size: compact ? 12 : 14,
                  color: ot.mute,
                ),
              ],
              SizedBox(width: compact ? 4 : 8),
            ],
          ),
        ),
      ),
    );
  }

  static String _shortDateRange(String startYmd, String endYmd) {
    final s = startYmd.length >= 10 ? startYmd.substring(5) : startYmd;
    final e = endYmd.length >= 10 ? endYmd.substring(5) : endYmd;
    return '${s.replaceAll('-', '/')} → ${e.replaceAll('-', '/')}';
  }

  static DateTime _parseUtcDate(String ymd) {
    final parts = ymd.split('-');
    return DateTime.utc(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  List<_SpanningTaskBar> _spanningTaskBars(
    AppController controller,
    DateTime rowStartDate,
  ) {
    if (controller.calendarContent == CalendarContent.eventsOnly) {
      return const [];
    }
    final rowStartUtc = DateTime.utc(
      rowStartDate.year,
      rowStartDate.month,
      rowStartDate.day,
    );
    final rowStartKey = localDate(rowStartDate);
    final rowEndKey = localDate(
      DateTime(rowStartDate.year, rowStartDate.month, rowStartDate.day + 6),
    );

    final raw =
        <
          ({
            LifeTask task,
            int startCol,
            int endCol,
            bool clippedLeft,
            bool clippedRight,
            String? parentTitle,
          })
        >[];

    for (final task in controller.tasks) {
      final sd = task.scheduledDate;
      final dd = task.deadlineDate;
      if (sd == null || dd == null || dd.compareTo(sd) <= 0) continue;
      if (sd.compareTo(rowEndKey) > 0 || dd.compareTo(rowStartKey) < 0) {
        continue;
      }
      final rawStart = _parseUtcDate(sd).difference(rowStartUtc).inDays;
      final rawEnd = _parseUtcDate(dd).difference(rowStartUtc).inDays;
      final parentId = controller.taskParents[task.id];
      final parentTitle = parentId == null
          ? null
          : controller.tasks
                .where((item) => item.id == parentId)
                .firstOrNull
                ?.title;
      raw.add((
        task: task,
        startCol: rawStart.clamp(0, 6),
        endCol: rawEnd.clamp(0, 6),
        clippedLeft: rawStart < 0,
        clippedRight: rawEnd > 6,
        parentTitle: parentTitle,
      ));
    }

    raw.sort((a, b) {
      final startCmp = a.startCol.compareTo(b.startCol);
      if (startCmp != 0) return startCmp;
      final spanCmp = (b.endCol - b.startCol).compareTo(a.endCol - a.startCol);
      if (spanCmp != 0) return spanCmp;
      final prioCmp = b.task.priority.compareTo(a.task.priority);
      if (prioCmp != 0) return prioCmp;
      return a.task.title.compareTo(b.task.title);
    });

    final laneEnds = <int>[];
    final result = <_SpanningTaskBar>[];
    for (final item in raw) {
      var assigned = -1;
      for (var lane = 0; lane < laneEnds.length; lane++) {
        if (laneEnds[lane] < item.startCol) {
          assigned = lane;
          laneEnds[lane] = item.endCol;
          break;
        }
      }
      if (assigned == -1) {
        assigned = laneEnds.length;
        laneEnds.add(item.endCol);
      }
      result.add(
        _SpanningTaskBar(
          task: item.task,
          startCol: item.startCol,
          endCol: item.endCol,
          lane: assigned,
          clippedLeft: item.clippedLeft,
          clippedRight: item.clippedRight,
          parentTitle: item.parentTitle,
        ),
      );
    }
    return result;
  }

  Widget _monthGrid(AppController controller) {
    final first = DateTime(day.year, day.month);
    final offset =
        (first.weekday - ref.read(appControllerProvider).firstWeekday + 7) % 7;
    final days = DateUtils.getDaysInMonth(day.year, day.month);
    final cellCount = ((offset + days + 6) ~/ 7) * 7;
    return LayoutBuilder(
      builder: (context, bounds) {
        final rows = cellCount ~/ 7;
        final cellHeight = (bounds.maxHeight - 62) / rows;
        final previewCount = monthEntryCapacity(
          cellHeight,
          MediaQuery.textScalerOf(context).scale(1),
        );
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  for (final weekday in weekdaysFrom(
                    ref.read(appControllerProvider).firstWeekday,
                  ))
                    Expanded(
                      child: Text(
                        weekdayShortLabel(weekday),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: rows,
                itemBuilder: (context, rowIndex) {
                  final rowStart = DateTime(
                    first.year,
                    first.month,
                    first.day + rowIndex * 7 - offset,
                  );
                  final ot = OnetakeTheme.of(context);
                  final rowHeight = cellHeight.clamp(90.0, double.infinity);
                  final textScale = MediaQuery.textScalerOf(context).scale(1);
                  final barHeight = (20.0 * textScale).clamp(20.0, 30.0);
                  const barGap = 2.0;
                  final allRowBars = _spanningTaskBars(controller, rowStart);
                  final maxSpanLanes = previewCount <= 0
                      ? 0
                      : (previewCount - 1).clamp(1, 3);
                  final visibleBars = allRowBars
                      .where((b) => b.lane < maxSpanLanes)
                      .toList();
                  final usedLanes = visibleBars.fold<int>(
                    0,
                    (m, b) => b.lane + 1 > m ? b.lane + 1 : m,
                  );
                  final spannedTaskIds = {
                    for (final b in visibleBars) b.task.id,
                  };
                  final remainingSlots = (previewCount - usedLanes).clamp(
                    0,
                    30,
                  );
                  final spanTopOffset = (28.0 * textScale).clamp(26.0, 40.0);
                  final rowWidth = (bounds.maxWidth - 24).clamp(
                    70.0,
                    double.infinity,
                  );
                  final colWidth = rowWidth / 7;

                  return SizedBox(
                    height: rowHeight,
                    child: Stack(
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: List.generate(7, (colIndex) {
                            final date = DateTime(
                              rowStart.year,
                              rowStart.month,
                              rowStart.day + colIndex,
                            );
                            final inMonth = date.month == day.month;
                            final entries = _entries(
                              controller,
                              date,
                              excludeTaskIds: spannedTaskIds,
                            );
                            final isToday =
                                localDate(date) == localDate(DateTime.now());
                            final isSelected =
                                date.year == selected.year &&
                                date.month == selected.month &&
                                date.day == selected.day;
                            return Expanded(
                              child: GestureDetector(
                                onSecondaryTapDown: (details) =>
                                    _showCreateMenu(
                                      date,
                                      details.globalPosition,
                                    ),
                                child: InkWell(
                                  onTap: () => _showDayPreview(date),
                                  child: Container(
                                    margin: const EdgeInsets.all(2),
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: inMonth
                                          ? ot.cardSurface
                                          : ot.deepSurface,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: isSelected || isToday
                                            ? ot.accent
                                            : ot.hairline,
                                        width: isSelected ? 1.5 : 1,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: isToday ? 6 : 1,
                                            vertical: isToday ? 1 : 0,
                                          ),
                                          decoration: isToday
                                              ? BoxDecoration(
                                                  color: ot.accent,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        999,
                                                      ),
                                                )
                                              : null,
                                          child: Text(
                                            '${date.day}',
                                            style: ot.monoStyle.copyWith(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: isToday
                                                  ? OnetakeTheme.readableOn(
                                                      ot.accent,
                                                    )
                                                  : inMonth
                                                  ? ot.ink
                                                  : ot.mute.withValues(
                                                      alpha: 0.65,
                                                    ),
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          height:
                                              3 +
                                              usedLanes * (barHeight + barGap),
                                        ),
                                        for (final entry in entries.take(
                                          entries.length > remainingSlots
                                              ? (remainingSlots - 1).clamp(
                                                  0,
                                                  30,
                                                )
                                              : remainingSlots,
                                        ))
                                          _monthEntry(entry),
                                        if (entries.length > remainingSlots)
                                          TextButton(
                                            style: TextButton.styleFrom(
                                              padding: EdgeInsets.zero,
                                              minimumSize: const Size(0, 22),
                                              alignment: Alignment.centerLeft,
                                            ),
                                            onPressed: () =>
                                                _showDayPreview(date),
                                            child: Text(
                                              tr(
                                                '+${entries.length - (remainingSlots - 1).clamp(0, 30)} more',
                                                '还有 ${entries.length - (remainingSlots - 1).clamp(0, 30)} 项',
                                              ),
                                              style: const TextStyle(
                                                fontSize: 11,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                        for (final bar in visibleBars)
                          Positioned(
                            left:
                                bar.startCol * colWidth +
                                (bar.clippedLeft ? 2 : 7),
                            width:
                                ((bar.endCol - bar.startCol + 1) * colWidth -
                                        (bar.clippedLeft ? 2 : 7) -
                                        (bar.clippedRight ? 2 : 7))
                                    .clamp(24.0, double.infinity),
                            top:
                                spanTopOffset + bar.lane * (barHeight + barGap),
                            height: barHeight,
                            child: _spanningBarWidget(bar, ot, compact: true),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  List<_CalendarEntry> _entries(
    AppController controller,
    DateTime date, {
    Set<String> excludeTaskIds = const {},
  }) {
    final key = localDate(date);
    final list = <_CalendarEntry>[];
    if (controller.calendarContent != CalendarContent.tasksOnly) {
      for (final event in controller.events) {
        final start = event.startsAt.toLocal();
        final end = event.endsAt.toLocal();
        final dayStart = DateTime(date.year, date.month, date.day);
        final dayEnd = DateTime(date.year, date.month, date.day + 1);
        if (start.isBefore(dayEnd) && end.isAfter(dayStart)) {
          final time = localDate(start) == key
              ? TimeOfDay.fromDateTime(start).format(context)
              : tr('Continues', '跨日延续');
          list.add(
            _CalendarEntry(
              '${tr('Event', '日程事件')} · '
              '${event.allDay ? tr('All day', '全天') : time} · ${event.title}'
              '${event.location.isEmpty ? '' : ' · ${event.location}'}',
              event: event,
            ),
          );
        }
      }
    }
    if (controller.calendarContent != CalendarContent.eventsOnly) {
      for (final task in controller.tasks) {
        if (excludeTaskIds.contains(task.id)) continue;
        final parentId = controller.taskParents[task.id];
        final parent = controller.tasks
            .where((item) => item.id == parentId)
            .firstOrNull;
        final parentTitle = parent?.title;
        if (task.scheduledDate == key) {
          final activity = controller.progressiveAssignments[task.id]?.title;
          list.add(
            _CalendarEntry(
              '${tr('Plan', '计划任务')} · ${parentTitle == null ? task.title : '$parentTitle\n${task.title}'}${activity == null ? '' : '\n${tr('Current step: ', '当前步骤：')}$activity'}',
              task: task,
              parentTitle: parentTitle,
            ),
          );
        }
        if (task.deadlineDate == key && task.scheduledDate != key) {
          list.add(
            _CalendarEntry(
              '${tr('Deadline', '截止')} · ${parentTitle == null ? task.title : '$parentTitle\n${task.title}'}',
              task: task,
              parentTitle: parentTitle,
            ),
          );
        }
      }
      for (final session in controller.sessions) {
        final start = session.startsAt.toLocal();
        final end = session.endsAt.toLocal();
        final dayStart = DateTime(date.year, date.month, date.day);
        final dayEnd = DateTime(date.year, date.month, date.day + 1);
        if (start.isBefore(dayEnd) && end.isAfter(dayStart)) {
          final task = controller.tasks
              .where((item) => item.id == session.taskId)
              .firstOrNull;
          final state = session.needsConfirmation
              ? tr('Needs confirmation', '待确认')
              : session.lateStart
              ? tr('Late start', '延迟开始')
              : sessionOutcomeLabel(session.outcome);
          list.add(
            _CalendarEntry(
              '${tr('Work', '专注时段')} · ${task?.title ?? tr('Task', '任务')} · $state',
              session: session,
            ),
          );
        }
      }
    }
    return list;
  }

  Widget _monthEntry(_CalendarEntry entry) {
    final scheme = Theme.of(context).colorScheme;
    final event = entry.event;
    final eventColor = event == null
        ? null
        : ref.read(appControllerProvider).effectiveEventColor(event);
    final accent = eventColor == null ? scheme.primary : Color(eventColor);
    final text = event == null
        ? entry.label.replaceAll('\n', ' · ')
        : event.title;
    return Tooltip(
      message: event?.cancelled == true
          ? tr('Cancelled event: ${entry.label}', '已取消的日程事件：${entry.label}')
          : entry.label,
      child: GestureDetector(
        onSecondaryTapDown: (_) {},
        child: InkWell(
          onTap: () {
            if (event != null) {
              _editEvent(event);
            } else if (entry.session != null) {
              _editSession(entry.session);
            } else {
              widget.onTaskTap(entry.task!);
            }
          },
          child: Container(
            height: 29 * MediaQuery.textScalerOf(context).scale(1),
            margin: const EdgeInsets.only(bottom: 2),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: event != null
                  ? Color.lerp(
                      scheme.surface,
                      accent,
                      event.cancelled ? 0.12 : 0.17,
                    )
                  : entry.session != null
                  ? scheme.tertiaryContainer.withValues(alpha: 0.55)
                  : scheme.surfaceContainerHigh,
              border: Border(
                left: BorderSide(
                  color: event != null
                      ? accent
                      : entry.session != null
                      ? scheme.tertiary
                      : scheme.outline,
                  width: 2,
                ),
              ),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Row(
              children: [
                Icon(
                  event != null
                      ? Icons.event_outlined
                      : entry.session != null
                      ? Icons.schedule_outlined
                      : Icons.task_alt_outlined,
                  size: 12,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 3),
                Expanded(
                  child: entry.parentTitle == null
                      ? Text(
                          text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: event?.cancelled == true
                                ? Color.lerp(
                                    scheme.onSurfaceVariant,
                                    scheme.onSurface,
                                    0.45,
                                  )
                                : scheme.onSurface,
                            decoration: event?.cancelled == true
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              entry.parentTitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              entry.task!.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9,
                                color: scheme.onSurfaceVariant,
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
    );
  }

  Widget _entryTile(_CalendarEntry entry, {bool compact = false}) {
    final event = entry.event;
    final session = entry.session;
    final conflicts = event == null || event.cancelled
        ? 0
        : _eventConflictCount(event);
    final scheme = Theme.of(context).colorScheme;
    final eventColor = event == null
        ? null
        : ref.read(appControllerProvider).effectiveEventColor(event);
    final accent = eventColor == null ? scheme.primary : Color(eventColor);
    return Card(
      color: event == null
          ? null
          : Color.lerp(scheme.surface, accent, event.cancelled ? 0.12 : 0.17),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: event == null
            ? BorderSide.none
            : BorderSide(color: accent.withValues(alpha: 0.55)),
      ),
      margin: EdgeInsets.symmetric(horizontal: compact ? 3 : 10, vertical: 3),
      child: GestureDetector(
        onSecondaryTapDown: (_) {},
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: event != null
              ? () => _editEvent(event)
              : session != null
              ? () => _editSession(session)
              : () => widget.onTaskTap(entry.task!),
          child: Padding(
            padding: EdgeInsets.all(compact ? 6 : 12),
            child: Row(
              children: [
                Icon(
                  event != null
                      ? iconForKey(event.iconName, Icons.event_outlined)
                      : session != null
                      ? Icons.schedule
                      : Icons.check_circle_outline,
                  size: compact ? 14 : 18,
                  color: accent,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: event != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              event.title,
                              maxLines: compact ? 2 : null,
                              overflow: compact ? TextOverflow.ellipsis : null,
                              style: TextStyle(
                                fontSize: compact ? 11 : 14,
                                fontWeight: FontWeight.w600,
                                color: event.cancelled
                                    ? Color.lerp(
                                        scheme.onSurfaceVariant,
                                        scheme.onSurface,
                                        0.45,
                                      )
                                    : scheme.onSurface,
                                decoration: event.cancelled
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            Text(
                              '${event.allDay ? tr('All day', '全天') : TimeOfDay.fromDateTime(event.startsAt.toLocal()).format(context)}${event.cancelled ? ' · ${tr('Cancelled', '已取消')}' : ''}',
                              style: TextStyle(
                                fontSize: compact ? 10 : 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (!compact && event.details.isNotEmpty)
                              Text(
                                event.details
                                    .map(
                                      (item) =>
                                          '${eventDetailTypeLabel(item.typeId, item.label)}${tr(': ', '：')}${item.value}',
                                    )
                                    .join(' · '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        )
                      : entry.parentTitle != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.parentTitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: compact ? 11 : 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              entry.task!.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: compact ? 10 : 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        )
                      : Text(
                          entry.label,
                          maxLines: compact ? 3 : null,
                          overflow: compact ? TextOverflow.ellipsis : null,
                          style: TextStyle(fontSize: compact ? 11 : 14),
                        ),
                ),
                if (conflicts > 0)
                  Tooltip(
                    message: tr(
                      'Overlaps $conflicts other event${conflicts == 1 ? '' : 's'} or work session${conflicts == 1 ? '' : 's'}',
                      '与其他 $conflicts 个日程事件或专注时段冲突',
                    ),
                    child: Icon(
                      Icons.warning_amber_rounded,
                      size: compact ? 14 : 18,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  int _eventConflictCount(FixedEvent event) {
    final controller = ref.read(appControllerProvider);
    final otherEvents = controller.events
        .where(
          (other) =>
              !other.cancelled &&
              !(other.id == event.id &&
                  other.nominalDate == event.nominalDate) &&
              other.startsAt.isBefore(event.endsAt) &&
              other.endsAt.isAfter(event.startsAt),
        )
        .length;
    final sessions = controller.sessions
        .where(
          (session) =>
              session.outcome != SessionOutcome.skipped &&
              session.startsAt.isBefore(event.endsAt) &&
              session.endsAt.isAfter(event.startsAt),
        )
        .length;
    return otherEvents + sessions;
  }
}

class _SpanningTaskBar {
  const _SpanningTaskBar({
    required this.task,
    required this.startCol,
    required this.endCol,
    required this.lane,
    required this.clippedLeft,
    required this.clippedRight,
    this.parentTitle,
  });

  final LifeTask task;
  final int startCol;
  final int endCol;
  final int lane;
  final bool clippedLeft;
  final bool clippedRight;
  final String? parentTitle;
}

class _CalendarEntry {
  const _CalendarEntry(
    this.label, {
    this.event,
    this.task,
    this.session,
    this.parentTitle,
  });
  final String label;
  final FixedEvent? event;
  final LifeTask? task;
  final WorkSession? session;
  final String? parentTitle;
}
