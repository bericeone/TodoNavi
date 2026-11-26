import 'package:life_manager/features/shared/anchored_select_field.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/habits.dart';
import '../../domain/models.dart';
import '../../domain/recurrence.dart';
import '../../l10n/app_locale.dart';
import '../shared/weekdays.dart';
import '../shared/dialog_action_bar.dart';
import 'habit_error_message.dart';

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
        widget.habit == null ? 550 : 580,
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
}
