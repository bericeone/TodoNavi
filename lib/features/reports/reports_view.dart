import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/models.dart';
import '../../domain/recurrence.dart';
import '../../l10n/app_locale.dart';
import '../shared/about_view_button.dart';
import '../shared/anchored_select_field.dart';

enum _Period { week, month, quarter, custom }

class ReportsView extends ConsumerStatefulWidget {
  const ReportsView({super.key});

  @override
  ConsumerState<ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends ConsumerState<ReportsView> {
  final _periodFieldKey = GlobalKey<FormFieldState<_Period>>();
  _Period period = _Period.month;
  DateTimeRange? customRange;

  Future<void> _setPeriod(_Period next) async {
    if (next != _Period.custom) {
      setState(() => period = next);
      return;
    }
    final today = DateTime.now();
    final chosen = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year, today.month, today.day),
      initialDateRange:
          customRange ??
          DateTimeRange(
            start: today.subtract(const Duration(days: 29)),
            end: today,
          ),
      helpText: tr(
        'Report date range (up to 366 days)',
        '报表日期范围（最多 366 天）',
      ),
    );
    if (!mounted) return;
    if (chosen == null) {
      _periodFieldKey.currentState?.reset();
      return;
    }
    final span = RecurrenceRule.daysBetween(
      localDate(chosen.start),
      localDate(chosen.end),
    );
    if (span > 365) {
      _periodFieldKey.currentState?.reset();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Choose a range of at most 366 days.', '请选择不超过 366 天的日期范围。'),
          ),
        ),
      );
      return;
    }
    setState(() {
      customRange = chosen;
      period = _Period.custom;
    });
  }

  String _duration(Duration value) {
    final minutes = value.inMinutes;
    final hours = minutes ~/ 60;
    return hours == 0
        ? tr('${minutes}m', '$minutes分钟')
        : tr('${hours}h ${minutes % 60}m', '$hours小时 ${minutes % 60}分钟');
  }

  Widget _metric(String label, String value, String detail, IconData icon) {
    return SizedBox(
      width: 180,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 12),
              Text(value, style: Theme.of(context).textTheme.headlineSmall),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(detail, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final today = localDate(DateTime.now());
    final through = period == _Period.custom && customRange != null
        ? localDate(customRange!.end)
        : today;
    final from = switch (period) {
      _Period.week => RecurrenceRule.shiftDate(through, -6),
      _Period.month => RecurrenceRule.shiftDate(through, -29),
      _Period.quarter => RecurrenceRule.shiftDate(through, -89),
      _Period.custom =>
        customRange == null
            ? RecurrenceRule.shiftDate(through, -29)
            : localDate(customRange!.start),
    };
    final report = controller.report(from, through);
    final dates = MaterialLocalizations.of(context);
    String displayDate(String isoDate) =>
        dates.formatCompactDate(DateTime.parse(isoDate));
    final maxCompleted = math.max(
      1,
      report.days.map((day) => day.completed).fold(0, math.max),
    );
    final projectNames = {
      for (final project in controller.projects) project.id: project.name,
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 26, 28, 30),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 8,
          children: [
            Text(
              tr('Statistics and reports', '统计报表'),
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            AboutViewButton(
              description: tr(
                'Review completed tasks and work over a selected date range. Choose a recent period or a custom range to compare daily activity.',
                '回顾选定日期范围内的已完成任务与专注投入。可选择近期时段或自定义范围来对比每日活动。',
              ),
            ),
            SizedBox(
              width: 170,
              child: AnchoredSelectField<_Period>(
                key: _periodFieldKey,
                initialValue: period,
                onChanged: (value) {
                  if (value != null) _setPeriod(value);
                },
                items: [
                  DropdownMenuItem(
                    value: _Period.week,
                    child: Text(tr('Last 7 days', '最近 7 天')),
                  ),
                  DropdownMenuItem(
                    value: _Period.month,
                    child: Text(tr('Last 30 days', '最近 30 天')),
                  ),
                  DropdownMenuItem(
                    value: _Period.quarter,
                    child: Text(tr('Last 90 days', '最近 90 天')),
                  ),
                  DropdownMenuItem(
                    value: _Period.custom,
                    child: Text(tr('Custom range', '自定义范围')),
                  ),
                ],
              ),
            ),
          ],
        ),
        Text(
          tr(
            '${displayDate(from)} to ${displayDate(through)} · Local calendar days',
            '${displayDate(from)} 至 ${displayDate(through)} · 本地自然日',
          ),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _metric(
              tr('Completed tasks', '已完成任务'),
              '${report.completed}',
              tr('Actual completion date', '按实际完成日期统计'),
              Icons.task_alt_outlined,
            ),
            _metric(
              tr('Created tasks', '新建任务'),
              '${report.created}',
              tr('Creation date', '按创建日期统计'),
              Icons.add_task_outlined,
            ),
            _metric(
              tr('Planned tasks', '计划任务'),
              '${report.planned}',
              tr(
                'Planned date, independent of completion',
                '按计划日期统计，与是否完成无关',
              ),
              Icons.event_outlined,
            ),
            _metric(
              tr('Actual work', '专注时长'),
              _duration(report.work),
              tr('Overlaps counted once', '重叠时段不重复计算'),
              Icons.timer_outlined,
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          tr('Daily activity', '每日动态'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        Text(
          tr(
            'Completed tasks and confirmed work time. Archived tasks remain in history; Trash is excluded.',
            '包含已完成任务与已确认的专注时长。已归档任务保留在历史统计中，回收站内容不计入。',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: math.min(430.0, report.days.length * 54.0),
          child: ListView.builder(
            itemCount: report.days.length,
            itemBuilder: (context, index) {
              final day = report.days[report.days.length - index - 1];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(width: 96, child: Text(displayDate(day.date))),
                    Expanded(
                      child: LinearProgressIndicator(
                        value: day.completed / maxCompleted,
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 132,
                      child: Text(
                        tr(
                          '${day.completed} done · ${_duration(day.work)}',
                          '完成 ${day.completed} · ${_duration(day.work)}',
                        ),
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 20),
        Text(
          tr('Habits in range', '习惯打卡统计'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        Text(
          report.habitDue == 0
              ? tr('No scheduled habit days in this range.', '该时间范围内没有应打卡的习惯日程。')
              : tr(
                  '${report.habitSuccess} successful of ${report.habitDue} due days '
                      '(${(report.habitSuccess / report.habitDue * 100).round()}%). '
                      '${report.habitRecorded} days recorded.',
                  '应打卡 ${report.habitDue} 天，达标 ${report.habitSuccess} 天'
                      '（完成率 ${(report.habitSuccess / report.habitDue * 100).round()}%），'
                      '已记录 ${report.habitRecorded} 天。',
                ),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 20),
        Text(
          tr('Completions by project', '各项目完成数'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (report.projects.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              tr('No completed tasks in this range.', '该时间范围内没有已完成的任务。'),
            ),
          ),
        for (final project in report.projects)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(
              project.projectId == null
                  ? tr('No project', '无所属项目')
                  : projectNames[project.projectId] ??
                        tr('Former project', '原所属项目'),
            ),
            trailing: Text('${project.completed}'),
          ),
        const SizedBox(height: 14),
        Text(
          tr('Goals now', '当前目标概览'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        Text(
          tr(
            '${report.currentCompletedGoals} completed of ${report.currentGoals} active goals. '
                'This is the current state, independent of the report range.',
            '当前共有 ${report.currentGoals} 个未归档目标，已完成 ${report.currentCompletedGoals} 个。'
                '此项按当前状态统计，与所选日期范围无关。',
          ),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    );
  }
}
