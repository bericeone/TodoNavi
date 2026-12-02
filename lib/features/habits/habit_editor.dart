import 'package:life_manager/features/shared/anchored_select_field.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../app/app_controller.dart';
import '../../domain/habits.dart';
import '../../domain/models.dart';
import '../../domain/recurrence.dart';
import '../../l10n/app_locale.dart';
import '../shared/weekdays.dart';
import '../shared/dialog_action_bar.dart';
import 'habit_error_message.dart';

const Uuid _editorRuleUuid = Uuid();

class HabitEditorDialog extends ConsumerStatefulWidget {
  const HabitEditorDialog({super.key, this.habit});
  final Habit? habit;

  @override
  ConsumerState<HabitEditorDialog> createState() => _HabitEditorDialogState();
}

class _HabitEditorDialogState extends ConsumerState<HabitEditorDialog> {
  late final TextEditingController title;
  late final TextEditingController notes;
  late final TextEditingController target;
  late final TextEditingController unit;
  late final TextEditingController interval;
  late HabitKind kind;
  late RecurrenceKind scheduleKind;
  late Set<int> weekdays;
  late String startDate;
  String? endDate;
  late bool reminderEnabled;
  late List<HabitTimeWindow> reminderWindows;
  late List<HabitReminderRule> reminderRules;
  bool busy = false;
  Object? error;

  @override
  void initState() {
    super.initState();
    final habit = widget.habit;
    title = TextEditingController(text: habit?.title ?? '');
    notes = TextEditingController(text: habit?.notes ?? '');
    target = TextEditingController(text: habit?.target?.toString() ?? '');
    unit = TextEditingController(text: habit?.unit ?? '');
    interval = TextEditingController(text: '${habit?.rule.interval ?? 1}');
    kind = habit?.kind ?? HabitKind.binary;
    scheduleKind = habit?.rule.kind ?? RecurrenceKind.daily;
    startDate = habit?.rule.startDate ?? localDate(DateTime.now());
    endDate = habit?.rule.endDate;
    weekdays = {...?habit?.rule.weekdays};
    final plan = habit?.reminderPlan ?? const HabitReminderPlan();
    reminderEnabled = plan.enabled;
    reminderWindows = List<HabitTimeWindow>.of(plan.windows);
    reminderRules = List<HabitReminderRule>.of(plan.rules);
  }

  @override
  void dispose() {
    title.dispose();
    notes.dispose();
    target.dispose();
    unit.dispose();
    interval.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool start}) async {
    final current = start ? startDate : endDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: current == null ? DateTime.now() : DateTime.parse(current),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        startDate = localDate(picked);
        if (scheduleKind == RecurrenceKind.weekdays) {
          weekdays.add(picked.weekday);
        }
      } else {
        endDate = localDate(picked);
      }
    });
  }

  Future<void> _addWindow() async {
    var start = reminderWindows.isEmpty
        ? const TimeOfDay(hour: 9, minute: 0)
        : reminderWindows.length == 1
        ? const TimeOfDay(hour: 14, minute: 0)
        : TimeOfDay(
            hour: (reminderWindows.last.endMinute ~/ 60).clamp(0, 22),
            minute: reminderWindows.last.endMinute % 60,
          );
    var end = reminderWindows.isEmpty
        ? const TimeOfDay(hour: 11, minute: 40)
        : reminderWindows.length == 1
        ? const TimeOfDay(hour: 18, minute: 0)
        : TimeOfDay(hour: (start.hour + 2).clamp(1, 23), minute: start.minute);
    String? localError;
    final added = await showDialog<HabitTimeWindow>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final startMinute = start.hour * 60 + start.minute;
          final endMinute = end.hour * 60 + end.minute;
          return AlertDialog(
            title: Text(tr('Add active window', '添加生效时段')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton(
                  onPressed: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: start,
                    );
                    if (picked != null) {
                      setDialogState(() {
                        start = picked;
                        localError = null;
                      });
                    }
                  },
                  child: Text(
                    tr(
                      'Start: ${HabitTimeWindow.formatClockMinute(startMinute)}',
                      '开始时间：${HabitTimeWindow.formatClockMinute(startMinute)}',
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: end,
                    );
                    if (picked != null) {
                      setDialogState(() {
                        end = picked;
                        localError = null;
                      });
                    }
                  },
                  child: Text(
                    tr(
                      'End: ${HabitTimeWindow.formatClockMinute(endMinute)}',
                      '结束时间：${HabitTimeWindow.formatClockMinute(endMinute)}',
                    ),
                  ),
                ),
                if (localError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    localError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(tr('Cancel', '取消')),
              ),
              FilledButton(
                onPressed: () {
                  if (endMinute <= startMinute) {
                    setDialogState(
                      () => localError = tr(
                        'End time must be after start time.',
                        '结束时间必须晚于开始时间。',
                      ),
                    );
                    return;
                  }
                  final candidate = HabitTimeWindow(startMinute, endMinute);
                  if (reminderWindows.any((w) => w.overlaps(candidate))) {
                    setDialogState(
                      () => localError = tr(
                        'This window overlaps an existing active window.',
                        '该时段与已有生效时段重叠。',
                      ),
                    );
                    return;
                  }
                  Navigator.pop(dialogContext, candidate);
                },
                child: Text(tr('Add', '添加')),
              ),
            ],
          );
        },
      ),
    );
    if (added == null) return;
    setState(() {
      reminderWindows = [...reminderWindows, added]
        ..sort((a, b) => a.startMinute.compareTo(b.startMinute));
      error = null;
    });
  }

  Future<void> _addRule() async {
    var mode = reminderWindows.isNotEmpty
        ? HabitReminderMode.interval
        : HabitReminderMode.fixed;
    var intervalText = '45';
    var labelText = '';
    var fixedTime = const TimeOfDay(hour: 9, minute: 0);
    var includeWindowStart = false;
    var stopWhenCompleted = mode == HabitReminderMode.fixed;
    String? localError;

    final added = await showDialog<HabitReminderRule>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final fixedMinute = fixedTime.hour * 60 + fixedTime.minute;
          return AlertDialog(
            title: Text(tr('Add reminder rule', '添加提醒规则')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<HabitReminderMode>(
                    segments: [
                      ButtonSegment(
                        value: HabitReminderMode.interval,
                        label: Text(tr('Interval', '间隔提醒')),
                      ),
                      ButtonSegment(
                        value: HabitReminderMode.fixed,
                        label: Text(tr('Fixed time', '定时提醒')),
                      ),
                    ],
                    selected: {mode},
                    onSelectionChanged: (selection) {
                      setDialogState(() {
                        mode = selection.first;
                        stopWhenCompleted = mode == HabitReminderMode.fixed;
                        localError = null;
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  if (mode == HabitReminderMode.interval) ...[
                    TextFormField(
                      key: const ValueKey('habit-rule-interval-input'),
                      initialValue: intervalText,
                      keyboardType: TextInputType.number,
                      onChanged: (v) => intervalText = v,
                      decoration: InputDecoration(
                        labelText: tr(
                          'Every N minutes (5–720)',
                          '每隔 N 分钟（5–720）',
                        ),
                      ),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: includeWindowStart,
                      onChanged: (v) => setDialogState(
                        () => includeWindowStart = v ?? false,
                      ),
                      title: Text(
                        tr('Also remind at window start', '时段开始时也提醒一次'),
                      ),
                    ),
                  ] else ...[
                    OutlinedButton(
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: fixedTime,
                        );
                        if (picked != null) {
                          setDialogState(() {
                            fixedTime = picked;
                            localError = null;
                          });
                        }
                      },
                      child: Text(
                        tr(
                          'Time: ${HabitTimeWindow.formatClockMinute(fixedMinute)}',
                          '提醒时刻：${HabitTimeWindow.formatClockMinute(fixedMinute)}',
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextFormField(
                    key: const ValueKey('habit-rule-label-input'),
                    initialValue: labelText,
                    onChanged: (v) => labelText = v,
                    decoration: InputDecoration(
                      labelText: tr(
                        'Reminder prompt (optional)',
                        '提醒文案（可选，如：站起来活动 / 喝水）',
                      ),
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: stopWhenCompleted,
                    onChanged: (v) =>
                        setDialogState(() => stopWhenCompleted = v ?? false),
                    title: Text(
                      tr(
                        'Stop reminding once completed today',
                        '当天打卡达标后停止提醒',
                      ),
                    ),
                  ),
                  if (localError != null)
                    Text(
                      localError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(tr('Cancel', '取消')),
              ),
              FilledButton(
                onPressed: () {
                  if (mode == HabitReminderMode.interval) {
                    final parsed = int.tryParse(intervalText.trim());
                    if (parsed == null ||
                        parsed < HabitReminderRule.minIntervalMinutes ||
                        parsed > HabitReminderRule.maxIntervalMinutes) {
                      setDialogState(
                        () => localError = tr(
                          'Enter an interval between 5 and 720 minutes.',
                          '请输入 5 到 720 之间的分钟数。',
                        ),
                      );
                      return;
                    }
                    Navigator.pop(
                      dialogContext,
                      HabitReminderRule(
                        id: _editorRuleUuid.v4(),
                        mode: HabitReminderMode.interval,
                        intervalMinutes: parsed,
                        includeWindowStart: includeWindowStart,
                        stopWhenCompletedToday: stopWhenCompleted,
                        label: labelText.trim(),
                      ),
                    );
                  } else {
                    Navigator.pop(
                      dialogContext,
                      HabitReminderRule(
                        id: _editorRuleUuid.v4(),
                        mode: HabitReminderMode.fixed,
                        localMinute: fixedMinute,
                        stopWhenCompletedToday: stopWhenCompleted,
                        label: labelText.trim(),
                      ),
                    );
                  }
                },
                child: Text(tr('Add', '添加')),
              ),
            ],
          );
        },
      ),
    );
    if (added == null) return;
    setState(() {
      reminderRules = [...reminderRules, added];
      if (!reminderEnabled) reminderEnabled = true;
      error = null;
    });
  }

  Future<void> _save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final count = int.tryParse(interval.text.trim());
      if (count == null || count < 1) {
        throw const FormatException('Repeat interval must be positive');
      }
      final numericTarget = kind == HabitKind.binary
          ? null
          : double.tryParse(target.text.trim());
      if (kind != HabitKind.binary &&
          (numericTarget == null ||
              !numericTarget.isFinite ||
              numericTarget <= 0)) {
        throw const FormatException('Enter a positive numeric target');
      }
      final plan = HabitReminderPlan(
        enabled: reminderEnabled,
        windows: reminderWindows,
        rules: reminderRules,
      ).validated();
      final draft = HabitDraft(
        title: title.text,
        notes: notes.text,
        kind: kind,
        target: numericTarget,
        unit: kind == HabitKind.binary ? '' : unit.text,
        rule: RecurrenceRule(
          kind: scheduleKind,
          startDate: startDate,
          interval: count,
          weekdays: scheduleKind == RecurrenceKind.weekdays
              ? weekdays
              : const {},
          endDate: endDate,
        ),
        reminderPlan: plan,
      );
      final controller = ref.read(appControllerProvider);
      if (widget.habit == null) {
        await controller.addHabit(draft);
      } else {
        await controller.updateHabit(widget.habit!, draft);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (failure) {
      if (mounted) setState(() => error = failure);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: SizedBox(
      width: math.min(MediaQuery.sizeOf(context).width - 48, 560),
      height: math.min(
        MediaQuery.sizeOf(context).height - 48,
        widget.habit == null ? 620 : 650,
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.habit == null
                  ? tr('New habit', '新建习惯')
                  : tr('Edit habit', '编辑习惯'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (widget.habit != null)
              Text(
                tr(
                  'Changing the schedule preserves earlier logs and rest days.',
                  '修改重复计划会保留此前的打卡记录和休息日。',
                ),
              ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView(
                key: const ValueKey('habit-editor-form-list'),
                padding: const EdgeInsets.fromLTRB(0, 8, 14, 12),
                children: [
                  TextField(
                    key: const ValueKey('habit-editor-title'),
                    controller: title,
                    decoration: InputDecoration(
                      labelText: tr('Title *', '标题 *'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: notes,
                    maxLines: 2,
                    decoration: InputDecoration(labelText: tr('Notes', '备注')),
                  ),
                  const SizedBox(height: 12),
                  AnchoredSelectField<HabitKind>(
                    isExpanded: true,
                    initialValue: kind,
                    decoration: InputDecoration(
                      labelText: tr('Measurement', '衡量方式'),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: HabitKind.binary,
                        child: Text(tr('Yes / No', '是 / 否（打卡）')),
                      ),
                      DropdownMenuItem(
                        value: HabitKind.minimum,
                        child: Text(tr('At least a target', '至少达到目标值')),
                      ),
                      DropdownMenuItem(
                        value: HabitKind.maximum,
                        child: Text(tr('At most a limit', '不超过上限值')),
                      ),
                    ],
                    onChanged: busy
                        ? null
                        : (value) {
                            if (value != null) setState(() => kind = value);
                          },
                  ),
                  if (kind != HabitKind.binary) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: target,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: tr('Target *', '目标值 *'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: unit,
                      decoration: InputDecoration(
                        labelText: tr('Unit (optional)', '单位（可选）'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  AnchoredSelectField<RecurrenceKind>(
                    isExpanded: true,
                    key: ValueKey(scheduleKind),
                    initialValue: scheduleKind,
                    decoration: InputDecoration(
                      labelText: tr('Schedule', '重复周期'),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: RecurrenceKind.daily,
                        child: Text(recurrenceKindLabel(RecurrenceKind.daily)),
                      ),
                      DropdownMenuItem(
                        value: RecurrenceKind.weekly,
                        child: Text(recurrenceKindLabel(RecurrenceKind.weekly)),
                      ),
                      DropdownMenuItem(
                        value: RecurrenceKind.weekdays,
                        child: Text(
                          recurrenceKindLabel(RecurrenceKind.weekdays),
                        ),
                      ),
                      DropdownMenuItem(
                        value: RecurrenceKind.monthly,
                        child: Text(
                          recurrenceKindLabel(RecurrenceKind.monthly),
                        ),
                      ),
                      DropdownMenuItem(
                        value: RecurrenceKind.yearly,
                        child: Text(recurrenceKindLabel(RecurrenceKind.yearly)),
                      ),
                    ],
                    onChanged: busy
                        ? null
                        : (value) {
                            if (value == null) return;
                            setState(() {
                              scheduleKind = value;
                              if (value == RecurrenceKind.weekdays &&
                                  weekdays.isEmpty) {
                                weekdays.add(DateTime.parse(startDate).weekday);
                              }
                            });
                          },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: interval,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: tr(
                        'Repeat every N days, weeks, months, or years',
                        '每 N 天 / 周 / 月 / 年重复一次',
                      ),
                    ),
                  ),
                  if (scheduleKind == RecurrenceKind.weekdays) ...[
                    const SizedBox(height: 12),
                    WeekdayPickerRow(
                      firstWeekday: ref
                          .watch(appControllerProvider)
                          .firstWeekday,
                      selected: weekdays,
                      onSelected: (day, selected) => setState(() {
                        if (selected) {
                          weekdays.add(day);
                        } else {
                          weekdays.remove(day);
                        }
                      }),
                    ),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: busy ? null : () => _pickDate(start: true),
                    child: Text(
                      tr('First scheduled day: $startDate', '开始日期：$startDate'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => _pickDate(start: false),
                          child: Text(
                            tr(
                              'End day: ${endDate ?? 'None'}',
                              '结束日期：${endDate ?? '无'}',
                            ),
                          ),
                        ),
                      ),
                      if (endDate != null)
                        IconButton(
                          tooltip: tr('Clear end day', '清除结束日期'),
                          onPressed: busy
                              ? null
                              : () => setState(() => endDate = null),
                          icon: const Icon(Icons.close),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Divider(),
                  SwitchListTile(
                    key: const ValueKey('habit-reminder-enabled-switch'),
                    contentPadding: EdgeInsets.zero,
                    value: reminderEnabled,
                    onChanged: busy
                        ? null
                        : (value) => setState(() => reminderEnabled = value),
                    title: Text(tr('Routine reminders', '习惯定时 / 间隔提醒')),
                    subtitle: Text(
                      tr(
                        'Configure active time windows and fixed or interval Navi reminders.',
                        '配置每日生效时段与定时或间隔提醒，到点由 Navi 飞出提示。',
                      ),
                    ),
                  ),
                  if (reminderEnabled ||
                      reminderWindows.isNotEmpty ||
                      reminderRules.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr('Active time windows', '每日生效时段'),
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                        TextButton.icon(
                          key: const ValueKey('habit-add-window-button'),
                          onPressed:
                              busy ||
                                  reminderWindows.length >=
                                      HabitReminderPlan.maxWindows
                              ? null
                              : _addWindow,
                          icon: const Icon(Icons.add, size: 16),
                          label: Text(tr('Add window', '添加时段')),
                        ),
                      ],
                    ),
                    if (reminderWindows.isEmpty)
                      Text(
                        tr(
                          'No active windows yet (required for interval reminders, e.g. 09:00–11:40, 14:00–18:00).',
                          '尚未设置生效时段（间隔提醒需至少添加一个时段，如 09:00–11:40、14:00–18:00）。',
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (var i = 0; i < reminderWindows.length; i++)
                            InputChip(
                              label: Text(reminderWindows[i].rangeLabel),
                              onDeleted: busy
                                  ? null
                                  : () => setState(() {
                                      reminderWindows = [...reminderWindows]
                                        ..removeAt(i);
                                    }),
                            ),
                        ],
                      ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr('Reminder rules', '提醒规则'),
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                        TextButton.icon(
                          key: const ValueKey('habit-add-rule-button'),
                          onPressed:
                              busy ||
                                  reminderRules.length >=
                                      HabitReminderPlan.maxRules
                              ? null
                              : _addRule,
                          icon: const Icon(Icons.add_alarm_outlined, size: 16),
                          label: Text(tr('Add rule', '添加规则')),
                        ),
                      ],
                    ),
                    if (reminderRules.isEmpty)
                      Text(
                        tr(
                          'No reminder rules yet. Add an interval (e.g. every 45 min) or fixed-time reminder.',
                          '尚未添加提醒规则，可添加间隔提醒（如每 45 分钟）或定时提醒。',
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      )
                    else
                      for (var i = 0; i < reminderRules.length; i++)
                        _buildRuleTile(context, i, reminderRules[i]),
                    _buildPreviewLine(context),
                  ],
                ],
              ),
            ),
            if (error != null)
              Text(
                habitErrorMessage(error!),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            DialogActionBar(
              children: [
                TextButton(
                  onPressed: busy ? null : () => Navigator.pop(context, false),
                  child: Text(tr('Cancel', '取消')),
                ),
                FilledButton(
                  onPressed: busy ? null : _save,
                  child: Text(
                    widget.habit == null
                        ? tr('Create habit', '创建习惯')
                        : tr('Save habit', '保存习惯'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildRuleTile(
    BuildContext context,
    int index,
    HabitReminderRule rule,
  ) {
    final isZh = AppLocale.isZh;
    final primary = rule.mode == HabitReminderMode.interval
        ? (isZh
              ? '每 ${rule.intervalMinutes} 分钟'
              : 'Every ${rule.intervalMinutes} min')
        : (isZh
              ? '固定 ${HabitTimeWindow.formatClockMinute(rule.localMinute ?? 0)}'
              : 'At ${HabitTimeWindow.formatClockMinute(rule.localMinute ?? 0)}');
    final label = rule.label.isNotEmpty ? '$primary · ${rule.label}' : primary;
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          children: [
            Icon(
              rule.mode == HabitReminderMode.interval
                  ? Icons.timelapse_outlined
                  : Icons.alarm_outlined,
              size: 16,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: rule.enabled
                      ? null
                      : Theme.of(context).colorScheme.outline,
                ),
              ),
            ),
            Switch(
              value: rule.enabled,
              onChanged: busy
                  ? null
                  : (v) => setState(() {
                      final updated = [...reminderRules];
                      updated[index] = rule.copyWith(enabled: v);
                      reminderRules = updated;
                    }),
            ),
            IconButton(
              tooltip: tr('Remove rule', '删除规则'),
              onPressed: busy
                  ? null
                  : () => setState(() {
                      reminderRules = [...reminderRules]..removeAt(index);
                    }),
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewLine(BuildContext context) {
    if (!reminderEnabled || reminderRules.isEmpty) {
      return const SizedBox.shrink();
    }
    try {
      final preview = HabitReminderSchedule.previewMinutesForPlan(
        HabitReminderPlan(
          enabled: reminderEnabled,
          windows: reminderWindows,
          rules: reminderRules,
        ).validated(),
      );
      if (preview.isEmpty) return const SizedBox.shrink();
      final formatted = [
        for (final m in preview.take(10)) HabitTimeWindow.formatClockMinute(m),
      ].join(', ');
      final suffix = preview.length > 10 ? ' … (${preview.length})' : '';
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          tr(
            'Daily trigger times: $formatted$suffix',
            '每日提醒点：$formatted$suffix',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    } on FormatException {
      return const SizedBox.shrink();
    }
  }
}
