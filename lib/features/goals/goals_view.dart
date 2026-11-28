import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/goals.dart';
import '../../domain/models.dart';
import '../../l10n/app_locale.dart';
import '../shared/date_labels.dart';
import '../shared/about_view_button.dart';
import '../shared/liquid_glass.dart';
import 'goal_dialogs.dart';

class GoalsView extends ConsumerStatefulWidget {
  const GoalsView({super.key});
  @override
  ConsumerState<GoalsView> createState() => _GoalsViewState();
}

class _GoalsViewState extends ConsumerState<GoalsView> {
  bool showArchived = false;
  bool busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => busy = true);
    try {
      await action();
    } catch (failure) {
      if (mounted) {
        final reason = goalFailureMessage(failure);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Goal was not changed: $reason', '未能修改目标：$reason'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _edit(Goal? goal) => showDialog<bool>(
    context: context,
    builder: (_) => GoalEditorDialog(goal: goal),
  );

  Future<void> _manual(Goal goal) async {
    var amount = '';
    var notes = '';
    final result = await showDialog<(double, String)>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Adjust ${goal.title}', '调整“${goal.title}”进度')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr(
                'Enter a positive amount for progress or a negative amount to correct an earlier manual entry. Linked work stays separate.',
                '输入正数增加进度，或输入负数修正此前的手动记录。关联工作进度将独立统计。',
              ),
            ),
            TextField(
              onChanged: (value) => amount = value,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: goal.unit.isEmpty
                    ? tr('Adjustment (units)', '调整量（单位）')
                    : tr('Adjustment ${goal.unit}', '调整量（${goal.unit}）'),
              ),
            ),
            TextField(
              onChanged: (value) => notes = value,
              decoration: InputDecoration(
                labelText: tr('Reason or note', '原因或备注'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () {
              final parsed = double.tryParse(amount.trim());
              if (parsed == null || !parsed.isFinite || parsed == 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(tr('Enter a nonzero number.', '请输入非零数字。')),
                  ),
                );
                return;
              }
              Navigator.pop(context, (parsed, notes));
            },
            child: Text(tr('Save adjustment', '保存调整')),
          ),
        ],
      ),
    );
    if (result == null) return;
    await _run(
      () => ref
          .read(appControllerProvider)
          .addGoalProgress(goal, result.$1, result.$2),
    );
  }

  Future<void> _milestone(Goal goal, [GoalMilestone? previous]) async {
    var title = previous?.title ?? '';
    var threshold = previous?.threshold.toString() ?? '';
    String? deadline = previous?.deadlineDate;
    final result = await showDialog<(String, double, String?)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            previous == null
                ? tr('Milestone for ${goal.title}', '“${goal.title}”的新里程碑')
                : tr('Edit milestone', '编辑里程碑'),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: title,
                onChanged: (value) => title = value,
                decoration: InputDecoration(labelText: tr('Title *', '标题 *')),
              ),
              TextFormField(
                initialValue: threshold,
                onChanged: (value) => threshold = value,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: tr(
                    'Progress threshold (max ${goal.target})',
                    '进度节点值（最高 ${goal.target}）',
                  ),
                ),
              ),
              OutlinedButton(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: deadline == null
                        ? DateTime.now()
                        : DateTime.parse(deadline!),
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) {
                    setDialogState(() => deadline = localDate(picked));
                  }
                },
                child: Text(
                  deadline == null
                      ? tr('Due: None', '截止：无')
                      : tr(
                          'Due: ${localDayLabel(context, deadline!)}',
                          '截止：${localDayLabel(context, deadline!)}',
                        ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel', '取消')),
            ),
            FilledButton(
              onPressed: () {
                final value = double.tryParse(threshold.trim());
                if (title.trim().isEmpty ||
                    value == null ||
                    !value.isFinite ||
                    value <= 0 ||
                    value > goal.target) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        tr(
                          'Enter a title and threshold within the goal target.',
                          '请输入标题，且节点值不得超过目标值。',
                        ),
                      ),
                    ),
                  );
                  return;
                }
                Navigator.pop(context, (title, value, deadline));
              },
              child: Text(
                previous == null
                    ? tr('Add milestone', '添加里程碑')
                    : tr('Save milestone', '保存里程碑'),
              ),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    await _run(
      () => previous == null
          ? ref
                .read(appControllerProvider)
                .addGoalMilestone(goal, result.$1, result.$2, result.$3)
          : ref
                .read(appControllerProvider)
                .updateGoalMilestone(
                  goal,
                  previous,
                  result.$1,
                  result.$2,
                  result.$3,
                ),
    );
  }

  Future<void> _history(Goal goal) async {
    final controller = ref.read(appControllerProvider);
    final history = await controller.goalProgressHistory(goal.id);
    final linked = await controller.goalLinkedEvents(goal);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('${goal.title} progress', '“${goal.title}”进度记录')),
        content: SizedBox(
          width: 490,
          height: 380,
          child: ListView(
            children: [
              ListTile(
                title: Text(tr('Current linked contributions', '当前关联贡献')),
                subtitle: Text(
                  tr(
                    'Tasks: ${goal.progress.tasks} · Habits: ${goal.progress.habits}',
                    '任务：${goal.progress.tasks} · 习惯：${goal.progress.habits}',
                  ),
                ),
              ),
              if (linked.isEmpty)
                ListTile(
                  title: Text(
                    tr('No completed linked work yet.', '暂无已完成的关联工作。'),
                  ),
                ),
              for (final item in linked)
                ListTile(
                  dense: true,
                  title: Text(switch (item.kind) {
                    GoalLinkedKind.task => tr(
                      'Task: ${item.title}',
                      '任务：${item.title}',
                    ),
                    GoalLinkedKind.habit => tr(
                      'Habit: ${item.title}',
                      '习惯：${item.title}',
                    ),
                  }),
                  subtitle: Text(
                    '${localDayLabel(context, item.localDate)} · +${item.units} ${goal.unit}',
                  ),
                ),
              const Divider(),
              Text(tr('Manual adjustment history', '手动调整历史')),
              if (history.isEmpty)
                ListTile(
                  title: Text(tr('No manual adjustments yet.', '暂无手动调整记录。')),
                ),
              for (final item in history)
                ListTile(
                  title: Text(
                    '${item.delta > 0 ? '+' : ''}${item.delta} ${goal.unit}',
                  ),
                  subtitle: Text(
                    '${_historyTime(context, item.createdAt)}${item.notes.isEmpty ? '' : ' · ${item.notes}'}',
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Close', '关闭')),
          ),
        ],
      ),
    );
  }

  String _historyTime(BuildContext context, DateTime timestamp) {
    final local = timestamp.toLocal();
    final material = MaterialLocalizations.of(context);
    final time = material.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '${material.formatShortDate(local)} $time';
  }

  Future<void> _complete(Goal goal) async {
    if (!goal.completed && goal.progress.total < goal.target) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Complete below target?', '未达目标值即标记完成？')),
          content: Text(
            tr(
              'Current progress is ${goal.progress.total} of ${goal.target}. Completion is a separate decision.',
              '当前进度为 ${goal.progress.total} / ${goal.target}。你仍可单独决定是否将目标标记为已完成。',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel', '取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Mark complete', '标记完成')),
            ),
          ],
        ),
      );
      if (accepted != true) return;
    }
    await _run(
      () => ref
          .read(appControllerProvider)
          .setGoalCompleted(goal, !goal.completed),
    );
  }

  Future<void> _archive(Goal goal) async {
    if (!goal.archived) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Archive ${goal.title}?', '归档“${goal.title}”？')),
          content: Text(
            tr(
              'Progress and milestones stay saved. Archived goals can be restored.',
              '进度与里程碑仍会保留，已归档的目标可以随时恢复。',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel', '取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Archive', '归档')),
            ),
          ],
        ),
      );
      if (accepted != true) return;
    }
    await _run(
      () =>
          ref.read(appControllerProvider).setGoalArchived(goal, !goal.archived),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final goals = controller.goals
        .where((item) => item.archived == showArchived)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                tr('Goals', '目标'),
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              AboutViewButton(
                description: tr(
                  'Plan longer-term outcomes with milestones and a deadline. Track progress, complete milestones, and archive goals when they are no longer active.',
                  '规划带有里程碑与截止日期的长期目标。可追踪进度、完成里程碑，并在不再活跃时归档目标。',
                ),
              ),
              LiquidGlassButton(
                tone: LiquidGlassTone.primary,
                onPressed: () => _edit(null),
                icon: Icons.add,
                label: tr('New goal', '新建目标'),
              ),
              FilterChip(
                label: Text(tr('Archived', '已归档')),
                selected: showArchived,
                onSelected: (value) => setState(() => showArchived = value),
              ),
            ],
          ),
        ),
        Expanded(
          child: goals.isEmpty
              ? Center(
                  child: Text(
                    showArchived
                        ? tr('No archived goals.', '暂无已归档目标。')
                        : tr(
                            'No goals yet. Create one to track progress.',
                            '暂无目标，创建一个来追踪进度吧。',
                          ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  itemCount: goals.length,
                  itemBuilder: (context, index) =>
                      _card(context, controller, goals[index]),
                ),
        ),
      ],
    );
  }

  Widget _card(BuildContext context, AppController controller, Goal goal) {
    final today = localDate(DateTime.now());
    final deadline = goal.deadlineDate;
    final overdue =
        !goal.completed &&
        goal.deadlineDate != null &&
        goal.deadlineDate!.compareTo(today) < 0;
    final milestones = controller.goalMilestones
        .where((item) => item.goalId == goal.id)
        .toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    goal.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: tr('Edit goal', '编辑目标'),
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: goal.archived ? null : () => _edit(goal),
                ),
                IconButton(
                  tooltip: goal.archived
                      ? tr('Restore goal', '恢复目标')
                      : tr('Archive goal', '归档目标'),
                  icon: Icon(
                    goal.archived
                        ? Icons.unarchive_outlined
                        : Icons.archive_outlined,
                  ),
                  onPressed: busy ? null : () => _archive(goal),
                ),
              ],
            ),
            if (goal.description.isNotEmpty) Text(goal.description),
            if (deadline != null)
              Text(
                tr(
                  'Deadline: ${localDayLabel(context, deadline)}${overdue ? ' · Overdue' : ''}',
                  '截止日期：${localDayLabel(context, deadline)}${overdue ? ' · 已逾期' : ''}',
                ),
              ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: goal.fraction),
            const SizedBox(height: 6),
            Text(
              tr(
                '${goal.progress.total} / ${goal.target} ${goal.unit} · '
                    'Manual ${goal.progress.manual}, tasks ${goal.progress.tasks}, '
                    'habits ${goal.progress.habits}${goal.completed ? ' · Completed' : ''}',
                '进度 ${goal.progress.total} / ${goal.target} ${goal.unit} · '
                    '手动 ${goal.progress.manual}，任务 ${goal.progress.tasks}，'
                    '习惯 ${goal.progress.habits}${goal.completed ? ' · 已完成' : ''}',
              ),
            ),
            for (final milestone in milestones)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                secondary: IconButton(
                  tooltip: tr('Edit milestone', '编辑里程碑'),
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: busy || goal.archived
                      ? null
                      : () => _milestone(goal, milestone),
                ),
                value: milestone.completedAt != null,
                onChanged: busy || goal.archived
                    ? null
                    : (value) => _run(
                        () => controller.setGoalMilestoneCompleted(
                          milestone,
                          value == true,
                        ),
                      ),
                title: Text(milestone.title),
                subtitle: Text(
                  tr(
                    'Checkpoint at ${milestone.threshold} ${goal.unit}'
                        '${milestone.deadlineDate == null ? '' : ' · due ${localDayLabel(context, milestone.deadlineDate!)}'}'
                        '${goal.progress.total >= milestone.threshold ? ' · reached' : ''}',
                    '节点目标：${milestone.threshold} ${goal.unit}'
                        '${milestone.deadlineDate == null ? '' : ' · 截止 ${localDayLabel(context, milestone.deadlineDate!)}'}'
                        '${goal.progress.total >= milestone.threshold ? ' · 已达成' : ''}',
                  ),
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton(
                  onPressed: goal.archived || busy ? null : () => _manual(goal),
                  child: Text(tr('Adjust progress', '调整进度')),
                ),
                OutlinedButton(
                  onPressed: goal.archived || busy
                      ? null
                      : () => showDialog<bool>(
                          context: context,
                          builder: (_) => GoalLinksDialog(goal: goal),
                        ),
                  child: Text(tr('Link work', '关联工作')),
                ),
                OutlinedButton(
                  onPressed: goal.archived || busy
                      ? null
                      : () => _milestone(goal),
                  child: Text(tr('Add milestone', '添加里程碑')),
                ),
                TextButton(
                  onPressed: () => _history(goal),
                  child: Text(tr('Progress history', '进度历史')),
                ),
                TextButton(
                  onPressed: goal.archived || busy
                      ? null
                      : () => _complete(goal),
                  child: Text(
                    goal.completed
                        ? tr('Reopen goal', '重新开启目标')
                        : tr('Mark complete', '标记完成'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
