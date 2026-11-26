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
        PopupMenuItem(
          value: 'task',
          child: Text(tr('Add Task', '添加任务')),
        ),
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
                      : entry.event != null &&
                            entry.event!.details.isNotEmpty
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
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: List.generate(7, (index) {
          final date = DateTime(
            weekStart.year,
            weekStart.month,
            weekStart.day + index,
          );
          final entries = _entries(controller, date);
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
                child: Column(
                  children: [
                    Builder(
                      builder: (context) {
                        final ot = OnetakeTheme.of(context);
                        final isToday =
                            localDate(date) == localDate(DateTime.now());
                        return InkWell(
                          onTap: () => _showDayPreview(date),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isToday ? ot.cardSurface : null,
                              border: Border(
                                top: BorderSide(
                                  color: isToday
                                      ? ot.accent
                                      : Colors.transparent,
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
                                    fontWeight: isToday
                                        ? FontWeight.w600
                                        : FontWeight.w500,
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
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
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
                        );
                      },
                    ),
                    Expanded(
                      child: ListView(
                        children: entries
                            .map((entry) => _entryTile(entry, compact: true))
                            .toList(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      );
    },
  );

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
              child: GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisExtent: cellHeight.clamp(90.0, double.infinity),
                ),
                itemCount: cellCount,
                itemBuilder: (context, index) {
                  final date = DateTime(
                    first.year,
                    first.month,
                    first.day + index - offset,
                  );
                  final inMonth = date.month == day.month;
                  final entries = _entries(controller, date);
                  final ot = OnetakeTheme.of(context);
                  final isToday = localDate(date) == localDate(DateTime.now());
                  final isSelected =
                      date.year == selected.year &&
                      date.month == selected.month &&
                      date.day == selected.day;
                  return GestureDetector(
                    onSecondaryTapDown: (details) =>
                        _showCreateMenu(date, details.globalPosition),
                    child: InkWell(
                      onTap: () => _showDayPreview(date),
                      child: Container(
                        margin: const EdgeInsets.all(2),
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: inMonth ? ot.cardSurface : ot.deepSurface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected || isToday
                                ? ot.accent
                                : ot.hairline,
                            width: isSelected ? 1.5 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: isToday ? 6 : 1,
                                vertical: isToday ? 1 : 0,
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
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: isToday
                                      ? OnetakeTheme.readableOn(ot.accent)
                                      : inMonth
                                      ? ot.ink
                                      : ot.mute.withValues(alpha: 0.65),
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            for (final entry in entries.take(
                              entries.length > previewCount
                                  ? (previewCount - 1).clamp(0, 30)
                                  : previewCount,
                            ))
                              _monthEntry(entry),
                            if (entries.length > previewCount)
                              TextButton(
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  minimumSize: const Size(0, 22),
                                  alignment: Alignment.centerLeft,
                                ),
                                onPressed: () => _showDayPreview(date),
                                child: Text(
                                  tr(
                                    '+${entries.length - (previewCount - 1).clamp(0, 30)} more',
                                    '还有 ${entries.length - (previewCount - 1).clamp(0, 30)} 项',
                                  ),
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                          ],
                        ),
                      ),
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

  List<_CalendarEntry> _entries(AppController controller, DateTime date) {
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
