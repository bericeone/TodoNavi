import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../shared/dialog_action_bar.dart';
import '../shared/date_labels.dart';

import '../../app/app_controller.dart';
import '../../domain/goals.dart';
import '../../domain/habits.dart';
import '../../domain/models.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';

String goalFailureMessage(Object failure) {
  final reason = switch (failure) {
    ArgumentError(:final message) => message,
    StateError(:final message) => message,
    FormatException(:final message) => message,
    _ => null,
  };
  return switch (reason) {
    'Goal title is required' => tr('Goal title is required', '请输入目标标题。'),
    'Goal target must be positive' || 'Target must be a positive number' => tr(
      'Target must be a positive number',
      '目标值必须为正数。',
    ),
    'Deadline must follow the goal start' => tr(
      'The deadline cannot be before the start date.',
      '截止日期不能早于开始日期。',
    ),
    'Goal target cannot fall below an existing milestone' => tr(
      'Goal target cannot fall below an existing milestone',
      '目标值不能低于已有的里程碑节点值。',
    ),
    'Goal changed. Reopen it before editing.' ||
    'Goal changed. Reopen it first.' => tr(
      'The goal changed. Reopen it to continue.',
      '目标已发生变化，请重新打开后再试。',
    ),
    'Enter a nonzero adjustment' => tr(
      'Enter a nonzero adjustment',
      '请输入非零的调整量。',
    ),
    'Manual progress cannot become negative' => tr(
      'Manual progress cannot become negative',
      '调整后的手动进度不能为负数。',
    ),
    'Milestone needs a title and threshold within the goal target' ||
    'Milestone needs a valid title and threshold' => tr(
      'Enter a title and a positive threshold within the goal target.',
      '请输入里程碑标题，节点值必须大于零且不能超过目标值。',
    ),
    'Milestone changed. Reopen it first.' => tr(
      'Milestone changed. Reopen it first.',
      '里程碑已发生变化，请重新打开后再试。',
    ),
    'Only Yes/No habits can link to goals' => tr(
      'Only Yes/No habits can link to goals',
      '仅可关联“是/否”类型的习惯。',
    ),
    'A linked task changed or was deleted' => tr(
      'A linked task changed or was deleted',
      '关联的任务已更改或删除。',
    ),
    'A linked project changed or was deleted' => tr(
      'A linked project changed or was deleted',
      '关联的项目已更改或删除。',
    ),
    'A linked habit changed or was deleted' => tr(
      'A linked habit changed or was deleted',
      '关联的习惯已更改或删除。',
    ),
    _ => failureMessage(failure, 'Could not update the goal.', '无法更新目标。'),
  };
}

class GoalEditorDialog extends ConsumerStatefulWidget {
  const GoalEditorDialog({super.key, this.goal});
  final Goal? goal;
  @override
  ConsumerState<GoalEditorDialog> createState() => _GoalEditorDialogState();
}

class _GoalEditorDialogState extends ConsumerState<GoalEditorDialog> {
  late final TextEditingController title;
  late final TextEditingController description;
  late final TextEditingController target;
  late final TextEditingController unit;
  late String startDate;
  String? deadlineDate;
  Object? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    final goal = widget.goal;
    title = TextEditingController(text: goal?.title ?? '');
    description = TextEditingController(text: goal?.description ?? '');
    target = TextEditingController(text: goal?.target.toString() ?? '');
    unit = TextEditingController(text: goal?.unit ?? '');
    startDate = goal?.startDate ?? localDate(DateTime.now());
    deadlineDate = goal?.deadlineDate;
  }

  @override
  void dispose() {
    title.dispose();
    description.dispose();
    target.dispose();
    unit.dispose();
    super.dispose();
  }

  Future<void> _pick({required bool start}) async {
    final current = start ? startDate : deadlineDate;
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
      } else {
        deadlineDate = localDate(picked);
      }
    });
  }

  Future<void> _save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final amount = double.tryParse(target.text.trim());
      if (amount == null || !amount.isFinite || amount <= 0) {
        throw const FormatException('Target must be a positive number');
      }
      final draft = GoalDraft(
        title: title.text,
        description: description.text,
        target: amount,
        unit: unit.text,
        startDate: startDate,
        deadlineDate: deadlineDate,
      );
      final controller = ref.read(appControllerProvider);
      if (widget.goal == null) {
        await controller.addGoal(draft);
      } else {
        await controller.updateGoal(widget.goal!, draft);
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
      width: math.min(MediaQuery.sizeOf(context).width - 48, 520),
      height: math.min(MediaQuery.sizeOf(context).height - 48, 440),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.goal == null
                  ? tr('New goal', '新建目标')
                  : tr('Edit goal', '编辑目标'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                key: const ValueKey('goal-editor-form-list'),
                padding: const EdgeInsets.fromLTRB(0, 8, 14, 12),
                children: [
                  TextField(
                    key: const ValueKey('goal-editor-title'),
                    controller: title,
                    decoration: InputDecoration(
                      labelText: tr('Title *', '标题 *'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: description,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: tr('Description', '描述'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('goal-editor-target'),
                          controller: target,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: tr('Target *', '目标值 *'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: unit,
                          decoration: InputDecoration(
                            labelText: tr('Unit', '单位'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: busy ? null : () => _pick(start: true),
                    child: Text(
                      tr(
                        'Start day: ${localDayLabel(context, startDate)}',
                        '开始日期：${localDayLabel(context, startDate)}',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: busy ? null : () => _pick(start: false),
                          child: Text(
                            deadlineDate == null
                                ? tr('Deadline: None', '截止日期：无')
                                : tr(
                                    'Deadline: ${localDayLabel(context, deadlineDate!)}',
                                    '截止日期：${localDayLabel(context, deadlineDate!)}',
                                  ),
                          ),
                        ),
                      ),
                      if (deadlineDate != null)
                        IconButton(
                          tooltip: tr('Clear deadline', '清除截止日期'),
                          icon: const Icon(Icons.close),
                          onPressed: busy
                              ? null
                              : () => setState(() => deadlineDate = null),
                        ),
                    ],
                  ),
                  if (error != null)
                    Text(
                      goalFailureMessage(error!),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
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
                    widget.goal == null
                        ? tr('Create goal', '创建目标')
                        : tr('Save goal', '保存目标'),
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

class GoalLinksDialog extends ConsumerStatefulWidget {
  const GoalLinksDialog({super.key, required this.goal});
  final Goal goal;
  @override
  ConsumerState<GoalLinksDialog> createState() => _GoalLinksDialogState();
}

class _GoalLinksDialogState extends ConsumerState<GoalLinksDialog> {
  Set<String> taskIds = {};
  Set<String> projectIds = {};
  Set<String> habitIds = {};
  String filter = '';
  bool loading = true;
  bool busy = false;
  Object? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final links = await ref
          .read(appControllerProvider)
          .goalLinks(widget.goal.id);
      if (!mounted) return;
      setState(() {
        taskIds = {...links.taskIds};
        projectIds = {...links.projectIds};
        habitIds = {...links.habitIds};
        loading = false;
      });
    } catch (failure) {
      if (mounted) {
        setState(() {
          error = failure;
          loading = false;
        });
      }
    }
  }

  Future<void> _save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(appControllerProvider)
          .setGoalLinks(
            widget.goal,
            GoalLinks(
              taskIds: taskIds,
              projectIds: projectIds,
              habitIds: habitIds,
            ),
          );
      if (mounted) Navigator.pop(context, true);
    } catch (failure) {
      if (mounted) setState(() => error = failure);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final options = <(String, String, String, Set<String>)>[
      for (final task in controller.tasks)
        (tr('Task', '任务'), task.id, task.title, taskIds),
      for (final project in controller.projects)
        (tr('Project', '项目'), project.id, project.name, projectIds),
      for (final habit in controller.habits.where(
        (item) => item.kind == HabitKind.binary,
      ))
        (tr('Yes/No habit', '是/否习惯'), habit.id, habit.title, habitIds),
    ].where((item) => item.$3.toLowerCase().contains(filter)).toList();
    return Dialog(
      child: SizedBox(
        width: math.min(MediaQuery.sizeOf(context).width - 48, 600),
        height: math.min(MediaQuery.sizeOf(context).height - 48, 650),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Linked progress', '关联进度'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(
                tr(
                  'A completed task counts once, even when linked directly and through a project. Each completed task and successful Yes/No habit day adds one unit.',
                  '已完成的任务即使同时直接关联并通过项目关联，也只计入一次。每完成一项任务或达成一天“是/否”习惯，进度将增加 1 个单位。',
                ),
              ),
              TextField(
                decoration: InputDecoration(
                  labelText: tr(
                    'Filter tasks, projects, and habits',
                    '筛选任务、项目和习惯',
                  ),
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (value) =>
                    setState(() => filter = value.toLowerCase()),
              ),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : options.isEmpty && error == null
                    ? Center(
                        child: Text(
                          filter.isEmpty
                              ? tr(
                                  'No tasks, projects, or Yes/No habits to link.',
                                  '暂无可关联的任务、项目或“是/否”习惯。',
                                )
                              : tr('No matching items.', '没有匹配的项目。'),
                        ),
                      )
                    : ListView.builder(
                        itemCount: options.length,
                        itemBuilder: (context, index) {
                          final item = options[index];
                          return CheckboxListTile(
                            dense: true,
                            value: item.$4.contains(item.$2),
                            title: Text(item.$3),
                            subtitle: Text(item.$1),
                            onChanged: busy
                                ? null
                                : (selected) => setState(() {
                                    selected == true
                                        ? item.$4.add(item.$2)
                                        : item.$4.remove(item.$2);
                                  }),
                          );
                        },
                      ),
              ),
              if (error != null)
                Text(
                  goalFailureMessage(error!),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => Navigator.pop(context, false),
                    child: Text(tr('Cancel', '取消')),
                  ),
                  FilledButton(
                    onPressed: busy || loading ? null : _save,
                    child: Text(tr('Save links', '保存关联')),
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
