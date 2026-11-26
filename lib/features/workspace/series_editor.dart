import 'package:life_manager/features/shared/anchored_select_field.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../shared/weekdays.dart';
import '../../domain/models.dart';
import '../../domain/recurrence.dart';
import '../../domain/series_edit.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';

class SeriesEditorDialog extends ConsumerStatefulWidget {
  const SeriesEditorDialog({super.key, required this.selected});
  final LifeTask selected;

  @override
  ConsumerState<SeriesEditorDialog> createState() => _SeriesEditorDialogState();
}

class _SeriesEditorDialogState extends ConsumerState<SeriesEditorDialog> {
  final title = TextEditingController();
  final notes = TextEditingController();
  final interval = TextEditingController(text: '1');
  final count = TextEditingController();
  final deadlineOffset = TextEditingController();
  final plannedMinutes = TextEditingController();
  final remainingMinutes = TextEditingController();
  SeriesEditScope scope = SeriesEditScope.thisAndFuture;
  RecurrenceKind kind = RecurrenceKind.daily;
  Set<int> weekdays = {};
  String? anchorDate;
  String? originalAnchorDate;
  String? endDate;
  String? categoryId;
  String? projectId;
  int priority = 0;
  bool locked = false;
  bool loading = true;
  bool busy = false;
  String? error;
  SeriesEditPreview? preview;
  Map<String, SeriesCollisionChoice> choices = {};

  @override
  void initState() {
    super.initState();
    for (final field in [
      title,
      notes,
      interval,
      count,
      deadlineOffset,
      plannedMinutes,
      remainingMinutes,
    ]) {
      field.addListener(_invalidate);
    }
    _load();
  }

  Future<void> _load() async {
    try {
      final definition = await ref
          .read(appControllerProvider)
          .recurrenceDefinition(widget.selected.id);
      if (!mounted) return;
      final template = definition.template;
      setState(() {
        title.text = template.title;
        notes.text = template.notes;
        interval.text = definition.rule.interval.toString();
        count.text = definition.rule.maxOccurrences?.toString() ?? '';
        kind = definition.rule.kind;
        weekdays = {...definition.rule.weekdays};
        originalAnchorDate = definition.rule.startDate;
        anchorDate = widget.selected.nominalDate;
        if (kind == RecurrenceKind.weekdays &&
            !weekdays.contains(DateTime.parse(anchorDate!).weekday)) {
          for (var offset = 1; offset <= 7; offset++) {
            final candidate = RecurrenceRule.shiftDate(anchorDate!, offset);
            if (weekdays.contains(DateTime.parse(candidate).weekday)) {
              anchorDate = candidate;
              break;
            }
          }
        }
        endDate = definition.rule.endDate;
        categoryId = template.categoryId;
        projectId = template.projectId;
        priority = template.priority;
        locked = template.schedulingLocked;
        plannedMinutes.text = template.plannedDurationMinutes?.toString() ?? '';
        remainingMinutes.text = template.remainingWorkMinutes?.toString() ?? '';
        deadlineOffset.text = template.deadlineDate == null
            ? ''
            : RecurrenceRule.daysBetween(
                template.scheduledDate!,
                template.deadlineDate!,
              ).toString();
        loading = false;
      });
    } catch (failure) {
      if (mounted) {
        setState(() {
          loading = false;
          error = failureMessage(failure, 'Could not load the recurring series.', '无法加载重复系列。');
        });
      }
    }
  }

  void _invalidate() {
    if (!mounted || loading) return;
    setState(() {
      preview = null;
      choices = {};
      error = null;
    });
  }

  @override
  void dispose() {
    for (final field in [
      title,
      notes,
      interval,
      count,
      deadlineOffset,
      plannedMinutes,
      remainingMinutes,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  int _positive(TextEditingController field, String label) {
    final value = int.tryParse(field.text.trim());
    if (value == null || value < 1) {
      throw UserFacingFormatException(tr('$label must be positive', '$label必须为正整数'));
    }
    return value;
  }

  int? _optional(
    TextEditingController field,
    String label, {
    bool zero = false,
  }) {
    if (field.text.trim().isEmpty) return null;
    final value = int.tryParse(field.text.trim());
    if (value == null || value < (zero ? 0 : 1)) {
      throw UserFacingFormatException(
        tr(
          '$label must be ${zero ? 'zero or positive' : 'positive'}',
          '$label必须为${zero ? '零或正整数' : '正整数'}',
        ),
      );
    }
    return value;
  }

  RecurrenceRule _rule() => RecurrenceRule(
    kind: kind,
    startDate: anchorDate ?? widget.selected.nominalDate!,
    interval: _positive(interval, tr('Repeat interval', '重复间隔')),
    weekdays: kind == RecurrenceKind.weekdays ? weekdays : const {},
    endDate: endDate,
    maxOccurrences: _optional(count, tr('Occurrence count', '重复次数')),
  );

  TaskDraft _draft(String effective) {
    final offset = deadlineOffset.text.trim().isEmpty
        ? null
        : int.tryParse(deadlineOffset.text.trim());
    if (deadlineOffset.text.trim().isNotEmpty && offset == null) {
      throw UserFacingFormatException(
        tr(
          'Deadline offset must be a whole number',
          '截止日期偏移天数必须为整数',
        ),
      );
    }
    return TaskDraft(
      title: title.text,
      notes: notes.text,
      priority: priority,
      categoryId: categoryId,
      projectId: projectId,
      scheduledDate: effective,
      deadlineDate: offset == null
          ? null
          : RecurrenceRule.shiftDate(effective, offset),
      plannedDurationMinutes: _optional(
        plannedMinutes,
        tr('Planned minutes', '预计分钟数'),
      ),
      remainingWorkMinutes: _optional(
        remainingMinutes,
        tr('Remaining minutes', '剩余分钟数'),
        zero: true,
      ),
      schedulingLocked: locked,
    );
  }

  Future<void> _pickDate({required bool anchor}) async {
    final current = anchor ? anchorDate : endDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: current == null ? DateTime.now() : DateTime.parse(current),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      if (anchor) {
        anchorDate = localDate(picked);
        if (kind == RecurrenceKind.weekdays) weekdays.add(picked.weekday);
      } else {
        endDate = localDate(picked);
      }
    });
    _invalidate();
  }

  Future<void> _generatePreview() async {
    setState(() {
      busy = true;
      error = null;
      preview = null;
      choices = {};
    });
    try {
      final controller = ref.read(appControllerProvider);
      final rule = _rule();
      final preliminary = await controller.previewSeriesEdit(
        selected: widget.selected,
        scope: scope,
        draft: _draft(widget.selected.nominalDate!),
        rule: rule,
      );
      final reviewed = preliminary.effectiveDate == widget.selected.nominalDate
          ? preliminary
          : await controller.previewSeriesEdit(
              selected: widget.selected,
              scope: scope,
              draft: _draft(preliminary.effectiveDate),
              rule: rule,
            );
      if (mounted) setState(() => preview = reviewed);
    } catch (failure) {
      if (mounted) {
        setState(() => error = switch (failure) {
          ArgumentError(message: 'Recurrence end is before its start') =>
            tr('The end date cannot be before the start date.', '结束日期不能早于开始日期。'),
          ArgumentError(message: 'Select at least one valid weekday') =>
            tr('Select at least one weekday.', '请至少选择一个星期。'),
          ArgumentError(message: 'The first planned day must be selected') =>
            tr('Select the weekday of the first planned day.', '请选择计划开始日期所在的星期。'),
          _ => failureMessage(failure, 'Could not generate a preview.', '无法生成预览。'),
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _apply() async {
    final reviewed = preview;
    if (reviewed == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref.read(appControllerProvider).applySeriesEdit(reviewed, choices);
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (failure) {
      if (mounted) {
        setState(() {
          error = failureMessage(failure, 'Could not apply the series changes.', '无法应用系列更改。');
          preview = null;
          choices = {};
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final canApply =
        !busy &&
        preview != null &&
        preview!.collisions.every(
          (collision) => choices.containsKey(collision.nominalDate),
        );
    final projectChoices = controller.projects
        .where((item) => item.categoryId == categoryId)
        .toList();
    return Dialog(
      child: SizedBox(
        width: math.min(MediaQuery.sizeOf(context).width - 48, 760),
        height: math.min(MediaQuery.sizeOf(context).height - 48, 760),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Edit recurring series', '编辑循环系列'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                tr(
                  'Completed work, recorded time, individual edits, and linked records stay with their original occurrences. Review every date collision.',
                  '已完成的工作、时间记录、单独修改及关联记录都会保留在原任务实例中。请仔细确认每一处日期冲突。',
                ),
              ),
              const SizedBox(height: 12),
              if (loading)
                const Expanded(
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(0, 8, 14, 12),
                    children: [
                      AnchoredSelectField<SeriesEditScope>(
                        initialValue: scope,
                        decoration: InputDecoration(
                          labelText: tr('Edit scope', '编辑范围'),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: SeriesEditScope.thisAndFuture,
                            child: Text(
                              tr(
                                'This and future occurrences',
                                '本次及未来任务',
                              ),
                            ),
                          ),
                          DropdownMenuItem(
                            value: SeriesEditScope.entireSeries,
                            child: Text(
                              tr(
                                'Entire series (pending occurrences)',
                                '整个系列（所有未完成任务）',
                              ),
                            ),
                          ),
                        ],
                        onChanged: busy
                            ? null
                            : (value) {
                                if (value != null) {
                                  setState(() {
                                    scope = value;
                                    anchorDate =
                                        value == SeriesEditScope.thisAndFuture
                                        ? widget.selected.nominalDate
                                        : originalAnchorDate;
                                  });
                                  _invalidate();
                                }
                              },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: title,
                        decoration: InputDecoration(
                          labelText: tr('Shared title', '系列共享标题'),
                        ),
                      ),
                      TextField(
                        controller: notes,
                        maxLines: 2,
                        decoration: InputDecoration(
                          labelText: tr('Shared notes', '系列共享备注'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      AnchoredSelectField<RecurrenceKind>(
                        key: ValueKey('kind:$kind'),
                        initialValue: kind,
                        decoration: InputDecoration(
                          labelText: tr('Repeat rule', '重复规则'),
                        ),
                        items: [
                          for (final value in RecurrenceKind.values)
                            DropdownMenuItem(
                              value: value,
                              child: Text(recurrenceKindLabel(value)),
                            ),
                        ],
                        onChanged: busy
                            ? null
                            : (value) {
                                if (value != null) {
                                  setState(() {
                                    kind = value;
                                    if (kind == RecurrenceKind.weekdays &&
                                        weekdays.isEmpty) {
                                      weekdays = {
                                        DateTime.parse(
                                          anchorDate ??
                                              widget.selected.nominalDate!,
                                        ).weekday,
                                      };
                                    }
                                  });
                                  _invalidate();
                                }
                              },
                      ),
                      TextField(
                        controller: interval,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: tr('Repeat interval', '重复间隔'),
                        ),
                      ),
                      if (kind == RecurrenceKind.weekdays)
                        WeekdayPickerRow(
                          firstWeekday: ref
                              .watch(appControllerProvider)
                              .firstWeekday,
                          selected: weekdays,
                          onSelected: (day, selected) {
                            setState(() {
                              if (selected) {
                                weekdays.add(day);
                              } else {
                                weekdays.remove(day);
                              }
                            });
                            _invalidate();
                          },
                        ),
                      _dateButton(
                        tr('Rule anchor day', '规则起始基准日'),
                        anchorDate,
                        () => _pickDate(anchor: true),
                      ),
                      _dateButton(
                        tr('Repeat until', '重复截止至'),
                        endDate,
                        () => _pickDate(anchor: false),
                        clear: () {
                          setState(() => endDate = null);
                          _invalidate();
                        },
                      ),
                      TextField(
                        controller: count,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: tr(
                            'Stop after this many occurrences (optional)',
                            '重复指定次数后停止（可选）',
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      AnchoredSelectField<String?>(
                        key: ValueKey('category:$categoryId'),
                        initialValue: categoryId,
                        decoration: InputDecoration(
                          labelText: tr('Shared category', '系列共享分类'),
                        ),
                        items: [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text(tr('None', '无')),
                          ),
                          for (final item in controller.categories)
                            DropdownMenuItem(
                              value: item.id,
                              child: Text(item.name),
                            ),
                        ],
                        onChanged: (value) {
                          setState(() {
                            categoryId = value;
                            projectId = null;
                          });
                          _invalidate();
                        },
                      ),
                      AnchoredSelectField<String?>(
                        key: ValueKey('project:$categoryId:$projectId'),
                        initialValue: projectId,
                        decoration: InputDecoration(
                          labelText: tr('Shared project', '系列共享项目'),
                        ),
                        items: [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text(tr('None', '无')),
                          ),
                          for (final item in projectChoices)
                            DropdownMenuItem(
                              value: item.id,
                              child: Text(item.name),
                            ),
                        ],
                        onChanged: categoryId == null
                            ? null
                            : (value) {
                                setState(() => projectId = value);
                                _invalidate();
                              },
                      ),
                      AnchoredSelectField<int>(
                        initialValue: priority,
                        decoration: InputDecoration(
                          labelText: tr('Shared priority', '系列共享优先级'),
                        ),
                        items: [
                          for (final p in [0, 1, 2, 3])
                            DropdownMenuItem(
                              value: p,
                              child: Text(priorityLabel(p)),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => priority = value);
                            _invalidate();
                          }
                        },
                      ),
                      TextField(
                        controller: deadlineOffset,
                        keyboardType: const TextInputType.numberWithOptions(
                          signed: true,
                        ),
                        decoration: InputDecoration(
                          labelText: tr(
                            'Deadline days after each planned day (optional)',
                            '每次计划日期后的截止偏移天数（可选）',
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: plannedMinutes,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: tr('Planned minutes', '预计分钟数'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: remainingMinutes,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: tr('Remaining minutes', '剩余分钟数'),
                              ),
                            ),
                          ),
                        ],
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(tr('Protect schedule', '锁定排期保护')),
                        value: locked,
                        onChanged: (value) {
                          setState(() => locked = value);
                          _invalidate();
                        },
                      ),
                      const SizedBox(height: 12),
                      if (preview != null) ...[
                        Text(
                          tr(
                            'Preview from ${preview!.effectiveDate}',
                            '自 ${preview!.effectiveDate} 起的变更预览',
                          ),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          tr(
                            '${preview!.impacts.where((i) => i.kind == SeriesImpactKind.preserve).length} preserved, '
                            '${preview!.impacts.where((i) => i.kind == SeriesImpactKind.exclude).length} excluded, '
                            '${preview!.impacts.where((i) => i.kind == SeriesImpactKind.create).length} new; '
                            '${preview!.collisions.length} collisions',
                            '保留 ${preview!.impacts.where((i) => i.kind == SeriesImpactKind.preserve).length} 项，'
                            '移除未修改 ${preview!.impacts.where((i) => i.kind == SeriesImpactKind.exclude).length} 项，'
                            '新建 ${preview!.impacts.where((i) => i.kind == SeriesImpactKind.create).length} 项；'
                            '冲突 ${preview!.collisions.length} 处',
                          ),
                        ),
                        if (preview!.collisions.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: [
                              TextButton(
                                onPressed: () => setState(() {
                                  for (final item in preview!.collisions) {
                                    choices[item.nominalDate] =
                                        SeriesCollisionChoice.keepBoth;
                                  }
                                }),
                                child: Text(
                                  tr('Keep both on all', '全部保留两者'),
                                ),
                              ),
                              TextButton(
                                onPressed: () => setState(() {
                                  for (final item in preview!.collisions) {
                                    choices[item.nominalDate] =
                                        SeriesCollisionChoice.skipNew;
                                  }
                                }),
                                child: Text(
                                  tr('Skip new on all', '全部跳过新生成项'),
                                ),
                              ),
                              TextButton(
                                onPressed: () => setState(() {
                                  for (final item in preview!.collisions.where(
                                    (c) => c.canCombine,
                                  )) {
                                    choices[item.nominalDate] =
                                        SeriesCollisionChoice.combine;
                                  }
                                }),
                                child: Text(
                                  tr('Combine compatible', '合并所有兼容项'),
                                ),
                              ),
                            ],
                          ),
                          for (final collision in preview!.collisions)
                            AnchoredSelectField<SeriesCollisionChoice>(
                              key: ValueKey(
                                'collision:${collision.nominalDate}:${choices[collision.nominalDate]}',
                              ),
                              initialValue: choices[collision.nominalDate],
                              decoration: InputDecoration(
                                labelText: tr(
                                  '${collision.nominalDate} • ${collision.existingTaskIds.length} existing',
                                  '${collision.nominalDate} • 已有 ${collision.existingTaskIds.length} 项',
                                ),
                              ),
                              items: [
                                DropdownMenuItem(
                                  value: SeriesCollisionChoice.keepBoth,
                                  child: Text(tr('Keep both', '保留两者')),
                                ),
                                DropdownMenuItem(
                                  value: SeriesCollisionChoice.skipNew,
                                  child: Text(
                                    tr('Skip new occurrence', '跳过新生成项'),
                                  ),
                                ),
                                if (collision.canCombine)
                                  DropdownMenuItem(
                                    value: SeriesCollisionChoice.combine,
                                    child: Text(
                                      tr(
                                        'Combine into existing',
                                        '合并到现有任务',
                                      ),
                                    ),
                                  ),
                              ],
                              onChanged: (value) {
                                if (value != null) {
                                  setState(
                                    () =>
                                        choices[collision.nominalDate] = value,
                                  );
                                }
                              },
                            ),
                        ],
                        ExpansionTile(
                          title: Text(
                            tr(
                              'Review affected occurrences',
                              '查看受影响的任务实例',
                            ),
                          ),
                          children: [
                            for (final impact in preview!.impacts)
                              ListTile(
                                dense: true,
                                title: Text(
                                  '${impact.nominalDate} • ${switch (impact.kind) {
                                    SeriesImpactKind.preserve => tr('Preserve existing', '保留现有项'),
                                    SeriesImpactKind.exclude => tr('Exclude unmodified', '移除未修改项'),
                                    SeriesImpactKind.create => tr('Create new', '新建任务项'),
                                    SeriesImpactKind.collision => tr('Collision: choose outcome', '日期冲突：请选择处理方式'),
                                  }}',
                                ),
                                subtitle: Text(impact.reason),
                              ),
                          ],
                        ),
                      ],
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => Navigator.pop(context, false),
                    child: Text(tr('Cancel', '取消')),
                  ),
                  OutlinedButton(
                    onPressed: busy || loading ? null : _generatePreview,
                    child: Text(tr('Generate preview', '生成预览')),
                  ),
                  FilledButton(
                    onPressed: canApply ? _apply : null,
                    child: Text(tr('Apply series edit', '应用系列修改')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dateButton(
    String label,
    String? date,
    VoidCallback pick, {
    VoidCallback? clear,
  }) => Row(
    children: [
      Expanded(
        child: OutlinedButton(
          onPressed: pick,
          child: Text('$label: ${date ?? tr('None', '无')}'),
        ),
      ),
      if (date != null && clear != null)
        IconButton(
          tooltip: tr('Clear $label', '清除$label'),
          onPressed: clear,
          icon: const Icon(Icons.close),
        ),
    ],
  );
}
