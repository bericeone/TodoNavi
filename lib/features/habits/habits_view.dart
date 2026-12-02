import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/habits.dart';
import '../../domain/models.dart';
import '../../domain/recurrence.dart';
import '../../l10n/app_locale.dart';
import '../shared/date_labels.dart';
import '../shared/about_view_button.dart';
import '../shared/liquid_glass.dart';
import 'habit_editor.dart';
import 'habit_error_message.dart';

class HabitsView extends ConsumerStatefulWidget {
  const HabitsView({super.key});

  @override
  ConsumerState<HabitsView> createState() => _HabitsViewState();
}

class _HabitsViewState extends ConsumerState<HabitsView> {
  String day = localDate(DateTime.now());
  bool showArchived = false;
  bool busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => busy = true);
    try {
      await action();
    } catch (failure) {
      if (mounted) {
        final message = habitErrorMessage(failure);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Habit was not changed: $message', '未能修改习惯：$message'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _edit(Habit? habit) => showDialog<bool>(
    context: context,
    builder: (_) => HabitEditorDialog(habit: habit),
  );

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(day),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => day = localDate(picked));
  }

  Future<void> _numericLog(Habit habit, HabitEntry? previous) async {
    var value = previous?.value.toString() ?? '';
    var notes = previous?.notes ?? '';
    final result = await showDialog<(double, String)>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${habit.title} · ${localDayLabel(context, day)}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: value,
              onChanged: (text) => value = text,
              key: ValueKey('habit-value:${habit.id}:$day'),
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: habit.unit.isEmpty
                    ? tr('Actual value', '实际完成值')
                    : tr('Actual ${habit.unit}', '实际完成（${habit.unit}）'),
              ),
            ),
            TextFormField(
              initialValue: notes,
              onChanged: (text) => notes = text,
              decoration: InputDecoration(
                labelText: tr('Note (optional)', '备注（可选）'),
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
              final parsed = double.tryParse(value.trim());
              if (parsed == null || !parsed.isFinite || parsed < 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      tr('Enter a nonnegative number.', '请输入非负数字。'),
                    ),
                  ),
                );
                return;
              }
              Navigator.pop(context, (parsed, notes));
            },
            child: Text(tr('Save log', '保存打卡')),
          ),
        ],
      ),
    );
    if (result == null) return;
    await _run(
      () => ref
          .read(appControllerProvider)
          .recordHabitDay(
            habit,
            day,
            result.$1,
            notes: result.$2,
            previous: previous,
          ),
    );
  }

  Future<void> _clear(HabitEntry entry) async {
    final date = localDayLabel(context, entry.localDate);
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Clear habit log?', '清除打卡记录？')),
        content: Text(
          tr(
            'Clear the recorded value for $date? The change remains in history.',
            '清除 $date 的打卡数值？变更仍会保留在历史记录中。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Clear log', '清除记录')),
          ),
        ],
      ),
    );
    if (approved == true) {
      await _run(() => ref.read(appControllerProvider).clearHabitDay(entry));
    }
  }

  Future<void> _archive(Habit habit) async {
    if (habit.archivedAt == null) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Archive ${habit.title}?', '归档“${habit.title}”？')),
          content: Text(
            tr(
              'Logs and rest days stay saved. You can show archived habits and restore it.',
              '打卡记录和休息日仍会保留。你可以查看已归档习惯并随时恢复。',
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
      if (approved != true) return;
    }
    await _run(
      () => ref
          .read(appControllerProvider)
          .setHabitArchived(habit, habit.archivedAt == null),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final today = localDate(DateTime.now());
    final habits = controller.habits
        .where(
          (habit) => showArchived
              ? habit.archivedAt != null
              : habit.archivedAt == null,
        )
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
                tr('Habits', '习惯'),
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              AboutViewButton(
                description: tr(
                  'Track repeated routines by day. Record progress toward a target, use rest days without counting a miss, and archive habits you no longer follow.',
                  '按日追踪日常习惯。可记录目标完成进度、标记不计入中断的休息日，以及归档不再继续的习惯。',
                ),
              ),
              LiquidGlassButton(
                tone: LiquidGlassTone.primary,
                onPressed: () => _edit(null),
                icon: Icons.add,
                label: tr('New habit', '新建习惯'),
              ),
              FilterChip(
                label: Text(tr('Archived', '已归档')),
                selected: showArchived,
                onSelected: (value) => setState(() => showArchived = value),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
          child: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              LiquidGlassIconButton(
                size: 36,
                tooltip: tr('Previous day', '前一天'),
                onPressed: () =>
                    setState(() => day = RecurrenceRule.shiftDate(day, -1)),
                icon: const Icon(Icons.chevron_left),
              ),
              LiquidGlassButton(
                tone: LiquidGlassTone.clear,
                onPressed: _pickDay,
                icon: Icons.calendar_today_outlined,
                label: localDayLabel(context, day),
              ),
              LiquidGlassIconButton(
                size: 36,
                tooltip: tr('Next day', '后一天'),
                onPressed: day.compareTo(today) >= 0
                    ? null
                    : () => setState(
                        () => day = RecurrenceRule.shiftDate(day, 1),
                      ),
                icon: const Icon(Icons.chevron_right),
              ),
              Text(
                tr('Rest days do not count as misses.', '休息日不会计为未完成。'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Expanded(
          child: habits.isEmpty
              ? Center(
                  child: Text(
                    showArchived
                        ? tr('No archived habits.', '暂无已归档习惯。')
                        : tr(
                            'No habits yet. Create one to track daily progress.',
                            '暂无习惯，创建一个来记录每日打卡进度吧。',
                          ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  itemCount: habits.length,
                  itemBuilder: (context, index) =>
                      _card(context, controller, habits[index], today),
                ),
        ),
      ],
    );
  }

  Widget _card(
    BuildContext context,
    AppController controller,
    Habit habit,
    String today,
  ) {
    final entry = controller.habitEntries
        .where((item) => item.habitId == habit.id && item.localDate == day)
        .firstOrNull;
    final rest = controller.habitRestDays
        .where((item) => item.habitId == habit.id && item.localDate == day)
        .firstOrNull;
    final scheduled = habit.scheduledOn(day);
    final canLog =
        !busy &&
        habit.archivedAt == null &&
        scheduled &&
        rest == null &&
        day.compareTo(today) <= 0;
    final reference = day.compareTo(today) > 0 ? today : day;
    final todayDate = DateTime.parse(reference);
    final weekStart = localDate(
      todayDate.subtract(
        Duration(days: (todayDate.weekday - controller.firstWeekday + 7) % 7),
      ),
    );
    final monthStart = localDate(DateTime(todayDate.year, todayDate.month));
    final yearStart = localDate(DateTime(todayDate.year));
    HabitStatistics stats(String from) => HabitStatistics.calculate(
      habit: habit,
      entries: controller.habitEntries,
      restDays: controller.habitRestDays,
      fromDate: from,
      throughDate: reference,
      today: today,
    );
    final week = stats(weekStart);
    final month = stats(monthStart);
    final year = stats(yearStart);
    final status = !scheduled
        ? tr('Not scheduled', '无需打卡')
        : rest != null
        ? tr('Rest day', '休息日')
        : entry == null
        ? day.compareTo(today) > 0
              ? tr('Future day', '未来日期')
              : tr('Not logged', '未打卡')
        : habit.succeeds(entry.value)
        ? tr('Target met', '已达标')
        : tr('Target missed', '未达标');
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    habit.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: tr('Edit habit', '编辑习惯'),
                  onPressed: habit.archivedAt == null
                      ? () => _edit(habit)
                      : null,
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: habit.archivedAt == null
                      ? tr('Archive habit', '归档习惯')
                      : tr('Restore habit', '恢复习惯'),
                  onPressed: busy ? null : () => _archive(habit),
                  icon: Icon(
                    habit.archivedAt == null
                        ? Icons.archive_outlined
                        : Icons.unarchive_outlined,
                  ),
                ),
              ],
            ),
            if (habit.notes.isNotEmpty) Text(habit.notes),
            if (habit.reminderPlan.rules.isNotEmpty ||
                habit.reminderPlan.windows.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      habit.reminderPlan.hasActiveRules
                          ? Icons.notifications_active_outlined
                          : Icons.notifications_off_outlined,
                      size: 16,
                      color: habit.reminderPlan.hasActiveRules
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outline,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _reminderSummary(habit.reminderPlan),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            Text(
              '${localDayLabel(context, day)} · $status${entry == null ? '' : ' · ${entry.value}${habit.unit.isEmpty ? '' : ' ${habit.unit}'}'}',
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Chip(
                  label: Text(
                    tr('${year.streak} day streak', '连续打卡 ${year.streak} 天'),
                  ),
                ),
                Chip(label: Text(_progress(tr('Week', '本周'), week))),
                Chip(label: Text(_progress(tr('Month', '本月'), month))),
                Chip(label: Text(_progress(tr('Year', '本年'), year))),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                if (habit.kind == HabitKind.binary && scheduled && rest == null)
                  OutlinedButton(
                    onPressed: canLog
                        ? () => _run(
                            () => controller.recordHabitDay(
                              habit,
                              day,
                              1,
                              previous: entry,
                              notes: entry?.notes ?? '',
                            ),
                          )
                        : null,
                    child: Text(tr('Done', '完成')),
                  ),
                if (habit.kind == HabitKind.binary && scheduled && rest == null)
                  OutlinedButton(
                    onPressed: canLog
                        ? () => _run(
                            () => controller.recordHabitDay(
                              habit,
                              day,
                              0,
                              previous: entry,
                              notes: entry?.notes ?? '',
                            ),
                          )
                        : null,
                    child: Text(tr('Not done', '未完成')),
                  ),
                if (habit.kind != HabitKind.binary && scheduled && rest == null)
                  OutlinedButton(
                    onPressed: canLog ? () => _numericLog(habit, entry) : null,
                    child: Text(
                      entry == null
                          ? tr('Log value', '记录数值')
                          : tr('Edit value', '修改数值'),
                    ),
                  ),
                if (entry != null && habit.archivedAt == null)
                  TextButton(
                    onPressed: busy ? null : () => _clear(entry),
                    child: Text(tr('Clear log', '清除记录')),
                  ),
                if (scheduled && habit.archivedAt == null)
                  TextButton(
                    onPressed: busy || entry != null
                        ? null
                        : () => _run(
                            () => rest == null
                                ? controller.addHabitRestDay(habit, day)
                                : controller.removeHabitRestDay(rest),
                          ),
                    child: Text(
                      rest == null
                          ? tr('Mark rest day', '设为休息日')
                          : tr('Remove rest day', '取消休息日'),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _reminderSummary(HabitReminderPlan plan) {
    final isZh = AppLocale.isZh;
    final windowsText = plan.windows.map((w) => w.rangeLabel).join(', ');
    final activeRules = plan.rules.where((r) => r.enabled).toList();
    final rulesText = activeRules
        .map((r) {
          final tag = r.label.isNotEmpty
              ? (isZh ? '（${r.label}）' : ' (${r.label})')
              : '';
          if (r.mode == HabitReminderMode.interval) {
            return isZh
                ? '每 ${r.intervalMinutes} 分钟$tag'
                : 'Every ${r.intervalMinutes} min$tag';
          }
          final clock = HabitTimeWindow.formatClockMinute(r.localMinute ?? 0);
          return isZh ? '固定 $clock$tag' : 'At $clock$tag';
        })
        .join(isZh ? '、' : ', ');
    final parts = <String>[
      if (!plan.hasActiveRules) tr('Reminders paused', '提醒已暂停'),
      if (windowsText.isNotEmpty) windowsText,
      if (rulesText.isNotEmpty) rulesText,
    ];
    return parts.join(' · ');
  }

  String _progress(String period, HabitStatistics stats) {
    if (stats.due == 0) return tr('$period: no due days', '$period：无应打卡日');
    final completed = '${stats.successful}/${stats.due}';
    final percent = '${(stats.completionRate * 100).round()}%';
    return tr(
      '$period $completed · $percent',
      '$period $completed · 完成率 $percent',
    );
  }
}
