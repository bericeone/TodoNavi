import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/time_tracking.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../shared/liquid_glass_menu.dart';

String _duration(Duration value) {
  return formatWorkClock(value);
}

String _stamp(DateTime value) {
  final local = value.toLocal();
  return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} '
      '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}:${local.second.toString().padLeft(2, '0')}';
}

class TimeTrackingDialog extends ConsumerStatefulWidget {
  const TimeTrackingDialog({super.key, required this.taskId, this.now});
  final String taskId;
  final DateTime Function()? now;

  @override
  ConsumerState<TimeTrackingDialog> createState() => _TimeTrackingDialogState();
}

class _TimeTrackingDialogState extends ConsumerState<TimeTrackingDialog> {
  bool busy = false;
  String? error;
  Timer? clock;

  @override
  void initState() {
    super.initState();
    clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    clock?.cancel();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (failure) {
      if (mounted) setState(() => error = failureMessage(failure, 'Could not update work time.', '无法更新工作时长。'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _edit([TimeEntry? entry]) async {
    final changed = await showDialog<_TimeDraft>(
      context: context,
      builder: (_) => _TimeEntryEditor(entry: entry),
    );
    if (changed == null || !mounted) return;
    final controller = ref.read(appControllerProvider);
    await _run(
      () => entry == null
          ? controller.addManualTime(
              widget.taskId,
              changed.start,
              changed.end,
              changed.notes,
            )
          : controller.updateManualTime(
              entry,
              changed.start,
              changed.end,
              changed.notes,
            ),
    );
  }

  Future<void> _clear(TimeEntry entry) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Clear manual work log?', '清除手动工时记录？')),
        content: Text(
          tr(
            'The change will remain in the correction history.',
            '此次清除操作仍会保留在修订历史中。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr('Clear log', '清除记录')),
          ),
        ],
      ),
    );
    if (approved == true && mounted) {
      await _run(() => ref.read(appControllerProvider).clearManualTime(entry));
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final task = controller.tasks
        .where((item) => item.id == widget.taskId)
        .firstOrNull;
    final taskTitle = task?.title ?? tr('Deleted task', '已删除的任务');
    final run = controller.activeTimer;
    final thisRun = run?.taskId == widget.taskId ? run : null;
    final now = widget.now?.call() ?? DateTime.now();
    final recovery = run?.needsReview(now) ?? false;
    final entries = controller.timeEntries
        .where((item) => item.taskId == widget.taskId)
        .toList();
    final confirmedEnd = recovery ? run!.lastSeenAt : now;
    final total = TimeEntry.distinctDuration(entries, confirmedEnd);
    final session = thisRun == null
        ? Duration.zero
        : TimeEntry.distinctDuration(
            entries.where((item) => item.timerRunId == thisRun.id),
            confirmedEnd,
          );
    return Dialog(
      child: SizedBox(
        width: math.min(550, MediaQuery.sizeOf(context).width - 48),
        height: math.min(630, MediaQuery.sizeOf(context).height - 64),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('Focus: $taskTitle', '专注：$taskTitle'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Close actual work', '关闭时间记录'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                tr(
                  'Actual work is recorded independently of the task schedule.',
                  '实际工作时长独立于任务计划排期进行记录。',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.surfaceContainer,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 18,
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            recovery
                                ? Icons.warning_amber_rounded
                                : thisRun?.state == TimerState.running
                                ? Icons.circle
                                : Icons.pause_circle_outline,
                            size: 15,
                            color: recovery
                                ? Theme.of(context).colorScheme.error
                                : thisRun?.state == TimerState.running
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            thisRun == null
                                ? tr('Stopped', '已停止')
                                : recovery
                                ? tr('Needs review', '待确认')
                                : thisRun.state == TimerState.running
                                ? tr('Running', '计时中')
                                : tr('Paused', '已暂停'),
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _duration(session),
                        style: Theme.of(context).textTheme.displaySmall
                            ?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                      Text(
                        tr('Current focus session', '当前专注时段'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  tr(
                    'Total recorded: ${_duration(total)} · overlaps counted once',
                    '累计记录：${_duration(total)} · 重叠时段仅计一次',
                  ),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (controller.timerError != null)
                Text(
                  controller.timerError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (recovery && thisRun != null) ...[
                const SizedBox(height: 12),
                Text(
                  tr(
                    'Timer needs review. Last confirmed running at ${_stamp(thisRun.lastSeenAt)}.',
                    '计时器需要确认。上次确认运行时间为 ${_stamp(thisRun.lastSeenAt)}。',
                  ),
                ),
                Text(
                  tr(
                    'Choose whether work continued while the app was away.',
                    '请选择在应用未运行期间工作是否仍在继续。',
                  ),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => _run(controller.keepRecoveredTimer),
                      child: Text(tr('Keep elapsed time', '保留经过的时间')),
                    ),
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () =>
                                _run(controller.stopRecoveredTimerAtCheckpoint),
                      child: Text(
                        tr('Stop at last checkpoint', '在最后检查点停止'),
                      ),
                    ),
                  ],
                ),
              ] else if (thisRun != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => _run(
                              thisRun.state == TimerState.running
                                  ? controller.pauseTimer
                                  : controller.resumeTimer,
                            ),
                      icon: Icon(
                        thisRun.state == TimerState.running
                            ? Icons.pause
                            : Icons.play_arrow,
                      ),
                      label: Text(
                        thisRun.state == TimerState.running
                            ? tr('Pause', '暂停')
                            : tr('Resume', '继续'),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => _run(controller.stopTimer),
                      icon: const Icon(Icons.stop),
                      label: Text(tr('Stop', '停止')),
                    ),
                  ],
                ),
              ] else if (run == null) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: busy || task == null
                        ? null
                        : () =>
                              _run(() => controller.startTimer(widget.taskId)),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(tr('Start focus stopwatch', '开始专注计时')),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 12),
                Text(
                  tr(
                    'A timer is active for another task. Pause or stop it there first.',
                    '另一个任务的计时器正在运行，请先前往该任务暂停或停止。',
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('Work log', '时间记录'),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: busy || task == null ? null : () => _edit(),
                    icon: const Icon(Icons.add),
                    label: Text(tr('Add manual time', '手动补录工时')),
                  ),
                ],
              ),
              Expanded(
                child: entries.isEmpty
                    ? Center(
                        child: Text(
                          tr('No actual work recorded yet.', '暂无已记录的实际工时。'),
                        ),
                      )
                    : ListView.builder(
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          return ListTile(
                            dense: true,
                            title: Text(
                              '${_duration(entry.durationAt(confirmedEnd))} · ${entry.source == TimeEntrySource.manual ? tr('Manual', '手动记录') : tr('Timer', '计时器')}${entry.endsAt == null ? tr(' · Running', ' · 计时中') : ''}',
                            ),
                            subtitle: Text(
                              '${_stamp(entry.startsAt)} – ${entry.endsAt == null ? tr('now', '现在') : _stamp(entry.endsAt!)}${entry.notes.isEmpty ? '' : '\n${entry.notes}'}',
                            ),
                            isThreeLine: entry.notes.isNotEmpty,
                            trailing: entry.source == TimeEntrySource.manual
                                ? LiquidGlassMenuButton<String>(
                                    tooltip: tr(
                                      'Manual log actions',
                                      '手动记录操作',
                                    ),
                                    bareIcon: true,
                                    iconButtonSize: 32,
                                    preferRightAlign: true,
                                    onSelected: (value) => value == 'edit'
                                        ? _edit(entry)
                                        : _clear(entry),
                                    itemBuilder: (_) => [
                                      LiquidGlassMenuItem(
                                        value: 'edit',
                                        icon: Icons.edit_outlined,
                                        label: tr('Edit', '编辑'),
                                      ),
                                      LiquidGlassMenuItem(
                                        value: 'clear',
                                        icon: Icons.delete_outline,
                                        label: tr('Clear', '清除'),
                                        danger: true,
                                      ),
                                    ],
                                  )
                                : null,
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimeDraft {
  const _TimeDraft(this.start, this.end, this.notes);
  final DateTime start;
  final DateTime end;
  final String notes;
}

class _TimeEntryEditor extends StatefulWidget {
  const _TimeEntryEditor({this.entry});
  final TimeEntry? entry;

  @override
  State<_TimeEntryEditor> createState() => _TimeEntryEditorState();
}

class _TimeEntryEditorState extends State<_TimeEntryEditor> {
  late DateTime start =
      widget.entry?.startsAt.toLocal() ??
      DateTime.now().subtract(const Duration(hours: 1));
  late DateTime end = widget.entry?.endsAt?.toLocal() ?? DateTime.now();
  late String notes = widget.entry?.notes ?? '';
  String? error;

  Future<void> _pick(bool forStart) async {
    final current = forStart ? start : end;
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return;
    setState(() {
      final value = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
      if (forStart) {
        start = value;
      } else {
        end = value;
      }
      error = null;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.entry == null
          ? tr('Add actual work', '添加实际工时')
          : tr('Correct actual work', '修正实际工时'),
    ),
    content: SizedBox(
      width: 380,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton(
            onPressed: () => _pick(true),
            child: Text(tr('Start: ${_stamp(start)}', '开始：${_stamp(start)}')),
          ),
          OutlinedButton(
            onPressed: () => _pick(false),
            child: Text(tr('End: ${_stamp(end)}', '结束：${_stamp(end)}')),
          ),
          TextFormField(
            initialValue: notes,
            onChanged: (value) => notes = value,
            decoration: InputDecoration(
              labelText: tr('Notes (optional)', '备注（可选）'),
            ),
            maxLines: 2,
          ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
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
        onPressed: () {
          if (!end.isAfter(start) ||
              end.isAfter(DateTime.now().add(const Duration(minutes: 1)))) {
            setState(
              () => error = tr(
                'End must follow start and cannot be in the future.',
                '结束时间必须晚于开始时间，且不能晚于当前时间。',
              ),
            );
            return;
          }
          Navigator.pop(context, _TimeDraft(start, end, notes.trim()));
        },
        child: Text(tr('Save work log', '保存时间记录')),
      ),
    ],
  );
}
