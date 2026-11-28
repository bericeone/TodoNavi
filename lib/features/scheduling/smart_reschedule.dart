import 'package:life_manager/features/shared/anchored_select_field.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../app/app_controller.dart';
import '../../domain/models.dart';
import '../../domain/scheduling_engine.dart';
import '../../domain/series_edit.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../shared/liquid_glass_menu.dart';
import '../shared/weekdays.dart';

class SmartRescheduleDialog extends ConsumerStatefulWidget {
  const SmartRescheduleDialog({
    super.key,
    required this.scope,
    this.taskIds = const [],
    this.sessionIds = const [],
  });

  final String scope;
  final List<String> taskIds;
  final List<String> sessionIds;

  @override
  ConsumerState<SmartRescheduleDialog> createState() =>
      _SmartRescheduleDialogState();
}

class _SmartRescheduleDialogState extends ConsumerState<SmartRescheduleDialog> {
  final engine = const SchedulingEngine();
  final selected = <String>{};
  final included = <String>{};
  ScheduleOperationType operation = ScheduleOperationType.move;
  SchedulingPreview? preview;
  List<SeriesScheduleCollision> seriesCollisions = const [];
  final seriesChoices = <String, SeriesCollisionChoice>{};
  DateTime targetDay = DateTime.now();
  TimeOfDay targetTime = const TimeOfDay(hour: 9, minute: 0);
  int offsetDays = 1;
  int bufferMinutes = 0;
  int splitMinutes = 30;
  bool allowWarnings = false;
  bool allowOverlap = false;
  bool applying = false;

  bool get sessionMode => widget.sessionIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    selected.addAll(sessionMode ? widget.sessionIds : widget.taskIds);
  }

  List<ScheduleOperationType> get operations => sessionMode
      ? const [
          ScheduleOperationType.move,
          ScheduleOperationType.shift,
          ScheduleOperationType.push,
          ScheduleOperationType.pull,
          ScheduleOperationType.swap,
          ScheduleOperationType.reorder,
          ScheduleOperationType.repack,
          ScheduleOperationType.split,
        ]
      : const [
          ScheduleOperationType.move,
          ScheduleOperationType.shift,
          ScheduleOperationType.push,
          ScheduleOperationType.pull,
          ScheduleOperationType.swap,
          ScheduleOperationType.reorder,
        ];

  Future<void> _generate(AppController controller) async {
    SchedulingPreview next;
    if (sessionMode) {
      final sessions = controller.sessions
          .where((item) => selected.contains(item.id))
          .toList();
      final others = controller.sessions
          .where((item) => !selected.contains(item.id))
          .toList();
      final tasks = {for (final task in controller.tasks) task.id: task};
      final firstStart = DateTime(
        targetDay.year,
        targetDay.month,
        targetDay.day,
        targetTime.hour,
        targetTime.minute,
      );
      next = switch (operation) {
        ScheduleOperationType.move => engine.moveSessions(
          selected: sessions,
          otherSessions: others,
          fixedEvents: controller.events,
          tasksById: tasks,
          firstStart: firstStart,
          scope: widget.scope,
          buffer: Duration(minutes: bufferMinutes),
          allowOverlap: allowOverlap,
        ),
        ScheduleOperationType.shift => engine.shiftSessions(
          selected: sessions,
          otherSessions: others,
          fixedEvents: controller.events,
          tasksById: tasks,
          days: offsetDays,
          scope: widget.scope,
          allowOverlap: allowOverlap,
        ),
        ScheduleOperationType.push => engine.shiftSessions(
          selected: sessions,
          otherSessions: others,
          fixedEvents: controller.events,
          tasksById: tasks,
          days: offsetDays.abs(),
          scope: widget.scope,
          operation: ScheduleOperationType.push,
          allowOverlap: allowOverlap,
        ),
        ScheduleOperationType.pull => engine.shiftSessions(
          selected: sessions,
          otherSessions: others,
          fixedEvents: controller.events,
          tasksById: tasks,
          days: -offsetDays.abs(),
          scope: widget.scope,
          operation: ScheduleOperationType.pull,
          allowOverlap: allowOverlap,
        ),
        ScheduleOperationType.swap when sessions.length == 2 =>
          engine.swapSessions(
            first: sessions[0],
            second: sessions[1],
            tasksById: tasks,
            scope: widget.scope,
          ),
        ScheduleOperationType.repack => engine.repack(
          selected: sessions,
          otherSessions: others,
          fixedEvents: controller.events,
          tasksById: tasks,
          availability: controller.availability,
          earliest: firstStart,
          scope: widget.scope,
          buffer: Duration(minutes: bufferMinutes),
        ),
        ScheduleOperationType.split when sessions.length == 1 =>
          engine.splitSession(
            session: sessions.single,
            task: tasks[sessions.single.taskId],
            firstMinutes: splitMinutes,
            newSessionId: const Uuid().v4(),
            scope: widget.scope,
            gap: Duration(minutes: bufferMinutes),
          ),
        ScheduleOperationType.reorder => _asOperation(
          engine.moveSessions(
            selected: sessions,
            otherSessions: others,
            fixedEvents: controller.events,
            tasksById: tasks,
            firstStart: firstStart,
            scope: widget.scope,
            buffer: Duration(minutes: bufferMinutes),
            allowOverlap: allowOverlap,
          ),
          ScheduleOperationType.reorder,
        ),
        _ => _invalidPreview(
          operation,
          operation == ScheduleOperationType.swap
              ? tr(
                  'This operation needs exactly two selected sessions.',
                  '此操作需要恰好选择两个专注时段。',
                )
              : tr(
                  'This operation needs exactly one selected sessions.',
                  '此操作需要恰好选择一个专注时段。',
                ),
        ),
      };
    } else {
      final tasksById = {for (final item in controller.tasks) item.id: item};
      final tasks = widget.taskIds
          .where(selected.contains)
          .map((id) => tasksById[id])
          .whereType<LifeTask>()
          .toList();
      next = switch (operation) {
        ScheduleOperationType.move => engine.moveTasks(
          selected: tasks,
          targetDay: targetDay,
          scope: widget.scope,
        ),
        ScheduleOperationType.shift => engine.shiftTasks(
          selected: tasks,
          days: offsetDays,
          scope: widget.scope,
        ),
        ScheduleOperationType.push => engine.shiftTasks(
          selected: tasks,
          days: offsetDays.abs(),
          scope: widget.scope,
          operation: ScheduleOperationType.push,
        ),
        ScheduleOperationType.pull => engine.shiftTasks(
          selected: tasks,
          days: -offsetDays.abs(),
          scope: widget.scope,
          operation: ScheduleOperationType.pull,
        ),
        ScheduleOperationType.swap when tasks.length == 2 => engine.swapTasks(
          first: tasks[0],
          second: tasks[1],
          scope: widget.scope,
        ),
        ScheduleOperationType.reorder => engine.reorderTasks(
          ordered: tasks,
          firstDay: targetDay,
          scope: widget.scope,
        ),
        _ => _invalidPreview(
          operation,
          tr(
            'Swap needs exactly two selected tasks.',
            '交换操作需要恰好选择两个任务。',
          ),
        ),
      };
    }
    final dependencyIssues = <ScheduleIssue>[];
    final tasksById = {for (final task in controller.tasks) task.id: task};
    final sessionsById = {
      for (final session in controller.sessions) session.id: session,
    };
    final proposedTaskDays = <String, String?>{
      for (final change in next.changes)
        if (change.targetKind == ScheduleTargetKind.task)
          change.targetId: change.afterDate,
    };
    for (final change in next.changes) {
      final taskId = change.targetKind == ScheduleTargetKind.task
          ? change.targetId
          : change.taskId ?? sessionsById[change.targetId]?.taskId;
      if (taskId == null) continue;
      final proposedDay = change.targetKind == ScheduleTargetKind.task
          ? change.afterDate
          : change.afterStartsAt == null
          ? null
          : localDate(change.afterStartsAt!.toLocal());
      if (proposedDay == null) continue;
      for (final dependency in controller.dependencies.where(
        (link) => link.taskId == taskId,
      )) {
        final prerequisite = tasksById[dependency.prerequisiteId];
        if (prerequisite == null ||
            prerequisite.status == TaskStatus.completed) {
          continue;
        }
        final prerequisiteDay = proposedTaskDays.containsKey(prerequisite.id)
            ? proposedTaskDays[prerequisite.id]
            : prerequisite.scheduledDate;
        if (prerequisiteDay == null ||
            proposedDay.compareTo(prerequisiteDay) <= 0) {
          dependencyIssues.add(
            ScheduleIssue(
              kind: ScheduleIssueKind.dependencyOrder,
              severity: ScheduleIssueSeverity.warning,
              targetId: change.targetId,
              relatedId: prerequisite.id,
              message: tr(
                '“${tasksById[taskId]?.title ?? 'Task'}” is planned before unfinished prerequisite “${prerequisite.title}”.',
                '“${tasksById[taskId]?.title ?? '任务'}”排在了未完成的前置任务“${prerequisite.title}”之前。',
              ),
            ),
          );
        }
      }
    }
    next = SchedulingPreview(
      operation: next.operation,
      scope: next.scope,
      changes: next.changes,
      issues: [...next.issues, ...dependencyIssues],
      createdAt: next.createdAt,
    );
    final collisions = await controller.scheduleSeriesCollisions(next);
    if (!mounted) return;
    setState(() {
      preview = next;
      seriesCollisions = collisions;
      seriesChoices.clear();
      included
        ..clear()
        ..addAll(next.changes.map((change) => change.targetId));
      allowWarnings = false;
    });
  }

  SchedulingPreview _asOperation(
    SchedulingPreview value,
    ScheduleOperationType type,
  ) => SchedulingPreview(
    operation: type,
    scope: value.scope,
    changes: value.changes,
    issues: value.issues,
    createdAt: value.createdAt,
  );

  SchedulingPreview _invalidPreview(
    ScheduleOperationType type,
    String message,
  ) => SchedulingPreview(
    operation: type,
    scope: widget.scope,
    changes: const [],
    issues: [
      ScheduleIssue(kind: ScheduleIssueKind.invalidSelection, message: message),
    ],
    createdAt: DateTime.now().toUtc(),
  );

  Future<void> _apply(AppController controller) async {
    final reviewed = preview?.including(included);
    if (reviewed == null || !reviewed.canApply) return;
    final reviewedCollisions = seriesCollisions
        .where((item) => included.contains(item.movedTaskId))
        .toList();
    if (reviewedCollisions.any(
      (item) => !seriesChoices.containsKey(item.movedTaskId),
    )) {
      return;
    }
    setState(() => applying = true);
    try {
      await controller.applySchedulingPreview(
        reviewed,
        seriesChoices: seriesChoices,
        expectedSeriesCollisions: reviewedCollisions,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(error, 'Schedule was not applied.', '未能应用重排计划。'),
            ),
          ),
        );
        setState(() {
          preview = null;
          included.clear();
          seriesCollisions = const [];
          seriesChoices.clear();
        });
      }
    } finally {
      if (mounted) setState(() => applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final source = sessionMode
        ? controller.sessions
              .where((item) => widget.sessionIds.contains(item.id))
              .toList()
        : controller.tasks
              .where((item) => widget.taskIds.contains(item.id))
              .toList();
    final reviewed = preview?.including(included);
    final hasWarnings = reviewed?.issues.any((issue) => !issue.isHard) ?? false;
    final unresolvedSeriesCollisions = seriesCollisions.any(
      (item) =>
          included.contains(item.movedTaskId) &&
          !seriesChoices.containsKey(item.movedTaskId),
    );
    return Dialog(
      child: SizedBox(
        width: math.min(880, MediaQuery.sizeOf(context).width - 48),
        height: math.min(720, MediaQuery.sizeOf(context).height - 64),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_fix_high),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('Smart Reschedule', '智能重排'),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => const AvailabilityDialog(),
                    ),
                    icon: const Icon(Icons.access_time),
                    label: Text(tr('Availability', '可用时间')),
                  ),
                  IconButton(
                    tooltip: tr('Close', '关闭'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 190,
                    child: AnchoredSelectField<ScheduleOperationType>(
                      initialValue: operation,
                      decoration: InputDecoration(
                        labelText: tr('Operation', '重排方式'),
                      ),
                      items: operations
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(_operationName(value)),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => setState(() {
                        operation = value!;
                        preview = null;
                        seriesCollisions = const [];
                        seriesChoices.clear();
                      }),
                    ),
                  ),
                  if ({
                    ScheduleOperationType.move,
                    ScheduleOperationType.reorder,
                    ScheduleOperationType.repack,
                  }.contains(operation))
                    OutlinedButton.icon(
                      onPressed: () async {
                        final value = await showDatePicker(
                          context: context,
                          initialDate: targetDay,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (value != null) setState(() => targetDay = value);
                      },
                      icon: const Icon(Icons.calendar_today_outlined),
                      label: Text(localDate(targetDay)),
                    ),
                  if (sessionMode &&
                      {
                        ScheduleOperationType.move,
                        ScheduleOperationType.reorder,
                        ScheduleOperationType.repack,
                      }.contains(operation))
                    OutlinedButton.icon(
                      onPressed: () async {
                        final value = await showTimePicker(
                          context: context,
                          initialTime: targetTime,
                        );
                        if (value != null) setState(() => targetTime = value);
                      },
                      icon: const Icon(Icons.schedule),
                      label: Text(targetTime.format(context)),
                    ),
                  if ({
                    ScheduleOperationType.shift,
                    ScheduleOperationType.push,
                    ScheduleOperationType.pull,
                  }.contains(operation))
                    SizedBox(
                      width: 150,
                      child: TextFormField(
                        initialValue: '$offsetDays',
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: tr('Days', '天数'),
                        ),
                        onChanged: (value) =>
                            offsetDays = int.tryParse(value) ?? 0,
                      ),
                    ),
                  if (sessionMode &&
                      {
                        ScheduleOperationType.move,
                        ScheduleOperationType.reorder,
                        ScheduleOperationType.repack,
                        ScheduleOperationType.split,
                      }.contains(operation))
                    SizedBox(
                      width: 150,
                      child: TextFormField(
                        initialValue: '$bufferMinutes',
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: tr('Buffer minutes', '间隔缓冲（分钟）'),
                        ),
                        onChanged: (value) =>
                            bufferMinutes = int.tryParse(value) ?? 0,
                      ),
                    ),
                  if (operation == ScheduleOperationType.split)
                    SizedBox(
                      width: 170,
                      child: TextFormField(
                        initialValue: '$splitMinutes',
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: tr('First session minutes', '首段时长（分钟）'),
                        ),
                        onChanged: (value) =>
                            splitMinutes = int.tryParse(value) ?? 0,
                      ),
                    ),
                  if (sessionMode &&
                      {
                        ScheduleOperationType.move,
                        ScheduleOperationType.shift,
                        ScheduleOperationType.push,
                        ScheduleOperationType.pull,
                        ScheduleOperationType.reorder,
                      }.contains(operation))
                    FilterChip(
                      selected: allowOverlap,
                      onSelected: (value) =>
                          setState(() => allowOverlap = value),
                      avatar: const Icon(Icons.layers_outlined, size: 18),
                      label: Text(
                        tr('Allow intentional overlap', '允许主动重叠'),
                      ),
                    ),
                  FilledButton.icon(
                    onPressed: selected.isEmpty
                        ? null
                        : () => _generate(controller),
                    icon: const Icon(Icons.preview_outlined),
                    label: Text(tr('Generate preview', '生成预览')),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 280,
                      child: Card(
                        child: ListView(
                          padding: const EdgeInsets.all(8),
                          children: [
                            ListTile(
                              dense: true,
                              title: Text(
                                tr('Included items', '包含的条目'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                tr(
                                  'Changing selection clears the preview.',
                                  '更改所选条目会清空当前预览。',
                                ),
                              ),
                            ),
                            for (final item in source)
                              CheckboxListTile(
                                dense: true,
                                value: selected.contains(_sourceId(item)),
                                title: Text(_sourceTitle(item, controller)),
                                subtitle: Text(_sourceSchedule(item)),
                                onChanged: (value) => setState(() {
                                  value == true
                                      ? selected.add(_sourceId(item))
                                      : selected.remove(_sourceId(item));
                                  preview = null;
                                  seriesCollisions = const [];
                                  seriesChoices.clear();
                                }),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Card(
                        child: preview == null
                            ? Center(
                                child: Text(
                                  tr(
                                    'Generate a preview. Nothing is changed until Apply.',
                                    '请先生成预览。点击“应用”前不会修改任何安排。',
                                  ),
                                ),
                              )
                            : ListView(
                                padding: const EdgeInsets.all(12),
                                children: [
                                  for (final collision
                                      in seriesCollisions.where(
                                        (item) =>
                                            included.contains(item.movedTaskId),
                                      ))
                                    AnchoredSelectField<
                                      SeriesCollisionChoice
                                    >(
                                      key: ValueKey(
                                        'schedule-collision:${collision.movedTaskId}:${seriesChoices[collision.movedTaskId]}',
                                      ),
                                      initialValue:
                                          seriesChoices[collision.movedTaskId],
                                      decoration: InputDecoration(
                                        labelText: tr(
                                          'Recurring collision on ${collision.plannedDate}',
                                          '${collision.plannedDate} 存在重复任务冲突',
                                        ),
                                        helperText: tr(
                                          '${collision.existingTaskIds.length} occurrence(s) already planned. Combine is unavailable for distinct scheduled tasks.',
                                          '当天已有 ${collision.existingTaskIds.length} 个重复项。不同计划任务不支持合并。',
                                        ),
                                      ),
                                      items: [
                                        DropdownMenuItem(
                                          value: SeriesCollisionChoice.keepBoth,
                                          child: Text(
                                            tr(
                                              'Keep both occurrences',
                                              '保留两个重复项',
                                            ),
                                          ),
                                        ),
                                        DropdownMenuItem(
                                          value: SeriesCollisionChoice.skipNew,
                                          enabled: collision.canSkipMoved,
                                          child: Text(
                                            collision.canSkipMoved
                                                ? tr(
                                                    'Skip moved occurrence',
                                                    '跳过移动的重复项',
                                                  )
                                                : tr(
                                                    'Skip unavailable: linked or started work',
                                                    '无法跳过：存在关联或已开始的工作',
                                                  ),
                                          ),
                                        ),
                                        DropdownMenuItem(
                                          value: SeriesCollisionChoice.combine,
                                          enabled: false,
                                          child: Text(
                                            tr(
                                              'Combine unavailable',
                                              '不支持合并',
                                            ),
                                          ),
                                        ),
                                      ],
                                      onChanged: (value) {
                                        if (value != null) {
                                          setState(
                                            () =>
                                                seriesChoices[collision
                                                        .movedTaskId] =
                                                    value,
                                          );
                                        }
                                      },
                                    ),
                                  for (final issue in preview!.issues)
                                    ListTile(
                                      dense: true,
                                      leading: Icon(
                                        issue.isHard
                                            ? Icons.error_outline
                                            : Icons.warning_amber_rounded,
                                        color: issue.isHard
                                            ? Theme.of(context)
                                                  .colorScheme
                                                  .error
                                            : Colors.amber.shade800,
                                      ),
                                      title: Text(issue.message),
                                      subtitle: Text(
                                        issue.isHard
                                            ? tr('Must be resolved', '必须先解决')
                                            : tr('Warning', '警告'),
                                      ),
                                    ),
                                  if (preview!.changes.isEmpty)
                                    ListTile(
                                      title: Text(
                                        tr(
                                          'No eligible scheduling changes.',
                                          '没有符合条件的重排变更。',
                                        ),
                                      ),
                                    ),
                                  for (final change in preview!.changes)
                                    CheckboxListTile(
                                      value: included.contains(change.targetId),
                                      onChanged: (value) => setState(() {
                                        value == true
                                            ? included.add(change.targetId)
                                            : included.remove(change.targetId);
                                      }),
                                      title: Text(
                                        _changeTitle(change, controller),
                                      ),
                                      subtitle: Text(
                                        '${_before(change)}  →  ${_after(change)}',
                                      ),
                                    ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              if (hasWarnings)
                CheckboxListTile(
                  value: allowWarnings,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    tr(
                      'I reviewed the warnings and want to apply these changes.',
                      '我已查看警告并确认应用这些变更。',
                    ),
                  ),
                  onChanged: (value) =>
                      setState(() => allowWarnings = value ?? false),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(tr('Cancel', '取消')),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed:
                        applying ||
                            unresolvedSeriesCollisions ||
                            reviewed == null ||
                            !reviewed.canApply ||
                            (hasWarnings && !allowWarnings)
                        ? null
                        : () => _apply(controller),
                    icon: const Icon(Icons.check),
                    label: Text(
                      applying ? tr('Applying…', '应用中…') : tr('Apply', '应用'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AvailabilityDialog extends ConsumerStatefulWidget {
  const AvailabilityDialog({super.key});

  @override
  ConsumerState<AvailabilityDialog> createState() => _AvailabilityDialogState();
}

class _AvailabilityDialogState extends ConsumerState<AvailabilityDialog> {
  late final Map<int, bool> enabled;
  late final Map<int, TimeOfDay> starts;
  late final Map<int, TimeOfDay> ends;
  late final Map<String, List<AvailabilityWindow>> exceptions;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    final plan = ref.read(appControllerProvider).availability;
    enabled = {};
    starts = {};
    ends = {};
    exceptions = {
      for (final entry in plan.exceptions.entries) entry.key: [...entry.value],
    };
    for (var day = 1; day <= 7; day++) {
      final windows = plan.weekly[day] ?? const [];
      enabled[day] = windows.isNotEmpty;
      final first = windows.isEmpty ? null : windows.first;
      starts[day] = _time(first?.startMinute ?? 9 * 60);
      ends[day] = _time(first?.endMinute ?? 17 * 60);
    }
  }

  TimeOfDay _time(int minute) =>
      TimeOfDay(hour: minute ~/ 60, minute: minute % 60);
  int _minute(TimeOfDay value) => value.hour * 60 + value.minute;

  Future<void> _pick(int day, bool start) async {
    final value = await showTimePicker(
      context: context,
      initialTime: start ? starts[day]! : ends[day]!,
    );
    if (value != null) {
      setState(() => start ? starts[day] = value : ends[day] = value);
    }
  }

  Future<void> _save() async {
    final weekly = <int, List<AvailabilityWindow>>{};
    for (var day = 1; day <= 7; day++) {
      if (enabled[day] != true) continue;
      final start = _minute(starts[day]!);
      final end = _minute(ends[day]!);
      if (end <= start) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                '${_weekday(day)} must end after it starts.',
                '${_weekday(day)}的结束时间必须晚于开始时间。',
              ),
            ),
          ),
        );
        return;
      }
      weekly[day] = [AvailabilityWindow(start, end)];
    }
    setState(() => saving = true);
    try {
      await ref
          .read(appControllerProvider)
          .saveAvailability(
            AvailabilityPlan(weekly: weekly, exceptions: exceptions),
          );
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _addException({required bool unavailable}) async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    if (unavailable) {
      setState(() => exceptions[localDate(date)] = []);
      return;
    }
    final start = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 9, minute: 0),
    );
    if (start == null || !mounted) return;
    final end = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 17, minute: 0),
    );
    if (end == null) return;
    final startMinute = _minute(start);
    final endMinute = _minute(end);
    if (endMinute <= startMinute) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'The exception must end after it starts.',
                '例外日期的结束时间必须晚于开始时间。',
              ),
            ),
          ),
        );
      }
      return;
    }
    setState(() {
      exceptions[localDate(date)] = [
        AvailabilityWindow(startMinute, endMinute),
      ];
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Weekly availability', '每周可用时间')),
    content: SizedBox(
      width: 480,
      child: ListView(
        shrinkWrap: true,
        children: [
          Text(
            tr(
              'No hours are assumed. Repack only uses windows enabled here. Buffer defaults to 0 minutes.',
              '系统不会默认假设可用时段。“重新排布”仅使用此处启用的时间段，默认间隔缓冲为 0 分钟。',
            ),
          ),
          const SizedBox(height: 12),
          for (final day in weekdaysFrom(
            ref.watch(appControllerProvider).firstWeekday,
          ))
            Row(
              children: [
                Checkbox(
                  value: enabled[day],
                  onChanged: (value) =>
                      setState(() => enabled[day] = value ?? false),
                ),
                SizedBox(width: 86, child: Text(_weekday(day))),
                TextButton(
                  onPressed: enabled[day]! ? () => _pick(day, true) : null,
                  child: Text(starts[day]!.format(context)),
                ),
                Text(tr('to', '至')),
                TextButton(
                  onPressed: enabled[day]! ? () => _pick(day, false) : null,
                  child: Text(ends[day]!.format(context)),
                ),
              ],
            ),
          const Divider(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Date exceptions', '例外日期'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              LiquidGlassMenuButton<String>(
                tooltip: tr('Add date exception', '添加例外日期'),
                iconButtonSize: 34,
                preferRightAlign: true,
                onSelected: (value) =>
                    _addException(unavailable: value == 'off'),
                itemBuilder: (_) => [
                  LiquidGlassMenuItem(
                    value: 'off',
                    icon: Icons.event_busy_outlined,
                    label: tr('Unavailable date', '全天不可用'),
                  ),
                  LiquidGlassMenuItem(
                    value: 'custom',
                    icon: Icons.schedule_outlined,
                    label: tr('Custom hours', '自定义时段'),
                  ),
                ],
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          if (exceptions.isEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(tr('No date-specific exceptions.', '暂无特定例外日期。')),
            ),
          for (final entry
              in exceptions.entries.toList()
                ..sort((a, b) => a.key.compareTo(b.key)))
            ListTile(
              dense: true,
              title: Text(entry.key),
              subtitle: Text(
                entry.value.isEmpty
                    ? tr('Unavailable all day', '全天不可用')
                    : '${_formatMinute(entry.value.first.startMinute)} – ${_formatMinute(entry.value.first.endMinute)}',
              ),
              trailing: IconButton(
                tooltip: tr('Remove exception', '移除例外日期'),
                onPressed: () => setState(() => exceptions.remove(entry.key)),
                icon: const Icon(Icons.delete_outline),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel', '取消')),
      ),
      FilledButton(
        onPressed: saving ? null : _save,
        child: Text(saving ? tr('Saving…', '保存中…') : tr('Save', '保存')),
      ),
    ],
  );
}

class ScheduleHistoryDialog extends ConsumerWidget {
  const ScheduleHistoryDialog({super.key});

  Future<void> _restore(
    BuildContext context,
    AppController controller,
    SchedulingOperation operation, {
    bool original = false,
    bool undo = false,
  }) async {
    final preview = await controller.previewRestore(
      operation.id,
      original: original,
      undo: undo,
    );
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _RestorePreviewDialog(preview: preview),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(appControllerProvider);
    return Dialog(
      child: SizedBox(
        width: 760,
        height: 620,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  const Icon(Icons.history),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('Schedule history', '重排历史'),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Close', '关闭'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: controller.schedulingHistory.isEmpty
                  ? Center(
                      child: Text(
                        tr('No scheduling changes yet.', '暂无重排历史记录。'),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: controller.schedulingHistory.length,
                      itemBuilder: (context, index) {
                        final item = controller.schedulingHistory[index];
                        return Card(
                          child: ListTile(
                            leading: Icon(
                              item.source == ScheduleChangeSource.manual
                                  ? Icons.edit_calendar_outlined
                                  : Icons.auto_fix_high,
                            ),
                            title: Text(
                              '${_operationName(item.type)} · ${tr('${item.changes.length} ${item.changes.length == 1 ? 'item' : 'items'}', '${item.changes.length} 项')}',
                            ),
                            subtitle: Text(
                              '${_scopeLabel(item.scope)}\n${item.createdAt.toLocal()}',
                            ),
                            isThreeLine: true,
                            trailing: LiquidGlassMenuButton<String>(
                              bareIcon: true,
                              iconButtonSize: 32,
                              preferRightAlign: true,
                              onSelected: (value) {
                                if (value == 'undo') {
                                  _restore(
                                    context,
                                    controller,
                                    item,
                                    undo: true,
                                  );
                                }
                                if (value == 'previous') {
                                  _restore(context, controller, item);
                                }
                                if (value == 'original') {
                                  _restore(
                                    context,
                                    controller,
                                    item,
                                    original: true,
                                  );
                                }
                              },
                              itemBuilder: (_) => [
                                LiquidGlassMenuItem(
                                  value: 'undo',
                                  icon: Icons.undo_rounded,
                                  label: tr('Undo safely', '安全撤销'),
                                ),
                                LiquidGlassMenuItem(
                                  value: 'previous',
                                  icon: Icons.restore_rounded,
                                  label: tr(
                                    'Restore this previous schedule',
                                    '恢复至此前的排期',
                                  ),
                                ),
                                LiquidGlassMenuItem(
                                  value: 'original',
                                  icon: Icons.history_rounded,
                                  label: tr(
                                    'Restore original schedule',
                                    '恢复初始排期',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RestorePreviewDialog extends ConsumerStatefulWidget {
  const _RestorePreviewDialog({required this.preview});
  final SchedulingPreview preview;

  @override
  ConsumerState<_RestorePreviewDialog> createState() =>
      _RestorePreviewDialogState();
}

class _RestorePreviewDialogState extends ConsumerState<_RestorePreviewDialog> {
  late final Set<String> included = widget.preview.changes
      .map((item) => item.targetId)
      .toSet();
  bool applying = false;

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final reviewed = widget.preview.including(included);
    return AlertDialog(
      title: Text(_operationName(widget.preview.operation)),
      content: SizedBox(
        width: 650,
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(
              tr(
                'Later manual scheduling changes are excluded automatically. Review before applying.',
                '后续手动调整过的排期已自动排除，请在应用前核对。',
              ),
            ),
            for (final issue in widget.preview.issues)
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(issue.message),
              ),
            for (final change in widget.preview.changes)
              CheckboxListTile(
                value: included.contains(change.targetId),
                onChanged: (value) => setState(
                  () => value == true
                      ? included.add(change.targetId)
                      : included.remove(change.targetId),
                ),
                title: Text(_changeTitle(change, controller)),
                subtitle: Text('${_before(change)}  →  ${_after(change)}'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel', '取消')),
        ),
        FilledButton(
          onPressed: applying || !reviewed.canApply
              ? null
              : () async {
                  setState(() => applying = true);
                  try {
                    await controller.applySchedulingPreview(reviewed);
                    if (context.mounted) Navigator.pop(context);
                  } catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            failureMessage(error, 'Restore failed.', '恢复失败。'),
                          ),
                        ),
                      );
                    }
                  } finally {
                    if (mounted) setState(() => applying = false);
                  }
                },
          child: Text(
            applying
                ? tr('Applying…', '应用中…')
                : tr('Apply restoration', '应用恢复'),
          ),
        ),
      ],
    );
  }
}

String _operationName(ScheduleOperationType value) => switch (value) {
  ScheduleOperationType.move => tr('Move', '移动'),
  ScheduleOperationType.shift => tr('Shift', '平移'),
  ScheduleOperationType.push => tr('Push', '顺延'),
  ScheduleOperationType.pull => tr('Pull', '提前'),
  ScheduleOperationType.swap => tr('Swap', '交换'),
  ScheduleOperationType.reorder => tr('Reorder', '重新排序'),
  ScheduleOperationType.repack => tr('Repack', '重新排布'),
  ScheduleOperationType.split => tr('Split', '拆分时段'),
  ScheduleOperationType.restorePrevious =>
    tr('Restore previous schedule', '恢复此前排期'),
  ScheduleOperationType.restoreOriginal =>
    tr('Restore original schedule', '恢复初始排期'),
  ScheduleOperationType.undo => tr('Undo schedule change', '撤销排期变更'),
};

String _scopeLabel(String scope) => switch (scope) {
  'calendar' => tr('calendar', '日历'),
  'today' => tr('today', '今天'),
  'upcoming' => tr('upcoming', '即将到来'),
  'tasks' => tr('tasks', '任务'),
  _ => scope,
};

String _sourceTitle(Object value, AppController controller) {
  if (value is LifeTask) return value.title;
  final session = value as WorkSession;
  return controller.tasks
          .where((task) => task.id == session.taskId)
          .firstOrNull
          ?.title ??
      tr('Work session', '专注时段');
}

String _sourceId(Object value) => switch (value) {
  LifeTask task => task.id,
  WorkSession session => session.id,
  _ => throw ArgumentError('Unsupported scheduling item'),
};

String _sourceSchedule(Object value) {
  if (value is LifeTask) return value.scheduledDate ?? tr('Not planned', '未安排');
  final session = value as WorkSession;
  return '${session.startsAt.toLocal()} – ${session.endsAt.toLocal()}';
}

String _changeTitle(ScheduleChange change, AppController controller) {
  if (change.targetKind == ScheduleTargetKind.task) {
    return controller.tasks
            .where((task) => task.id == change.targetId)
            .firstOrNull
            ?.title ??
        tr('Task', '任务');
  }
  if (change.createsSession) {
    return tr('New split work session', '拆分出的新专注时段');
  }
  final session = controller.sessions
      .where((item) => item.id == change.targetId)
      .firstOrNull;
  return controller.tasks
          .where((task) => task.id == session?.taskId)
          .firstOrNull
          ?.title ??
      tr('Work session', '专注时段');
}

String _before(ScheduleChange change) {
  if (change.targetKind == ScheduleTargetKind.task) {
    return change.beforeDate ?? tr('Unscheduled', '未安排日期');
  }
  if (change.beforeStartsAt == null) return tr('New session', '新建专注时段');
  return '${change.beforeStartsAt!.toLocal()} – ${change.beforeEndsAt!.toLocal()}';
}

String _after(ScheduleChange change) {
  if (change.targetKind == ScheduleTargetKind.task) {
    return change.afterDate ?? tr('Unscheduled', '未安排日期');
  }
  if (change.deleteSession) {
    return tr('Remove generated session', '移除生成的专注时段');
  }
  return '${change.afterStartsAt!.toLocal()} – ${change.afterEndsAt!.toLocal()}';
}

String _weekday(int day) => weekdayFullLabel(day);

String _formatMinute(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';
