import 'package:life_manager/features/shared/anchored_select_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/models.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../shared/dialog_action_bar.dart';

class SessionEditor extends ConsumerStatefulWidget {
  const SessionEditor({
    super.key,
    this.session,
    this.initialTaskId,
    required this.initialDay,
    required this.onClose,
  });
  final WorkSession? session;
  final String? initialTaskId;
  final DateTime initialDay;
  final VoidCallback onClose;

  @override
  ConsumerState<SessionEditor> createState() => _SessionEditorState();
}

class _SessionEditorState extends ConsumerState<SessionEditor> {
  String? taskId;
  late DateTime start;
  late DateTime end;
  late SessionOutcome outcome;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    taskId = widget.session?.taskId ?? widget.initialTaskId;
    start =
        widget.session?.startsAt.toLocal() ??
        DateTime(
          widget.initialDay.year,
          widget.initialDay.month,
          widget.initialDay.day,
          9,
        );
    end =
        widget.session?.endsAt.toLocal() ?? start.add(const Duration(hours: 1));
    outcome = widget.session?.outcome ?? SessionOutcome.upcoming;
  }

  Future<void> _pick(bool isStart, bool dateOnly) async {
    final current = isStart ? start : end;
    DateTime? next;
    if (dateOnly) {
      final date = await showDatePicker(
        context: context,
        initialDate: current,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
      );
      if (date != null) {
        next = DateTime(
          date.year,
          date.month,
          date.day,
          current.hour,
          current.minute,
        );
      }
    } else {
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(current),
      );
      if (time != null) {
        next = DateTime(
          current.year,
          current.month,
          current.day,
          time.hour,
          time.minute,
        );
      }
    }
    if (next != null) {
      setState(() {
        if (isStart) {
          start = next!;
        } else {
          end = next!;
        }
      });
    }
  }

  Future<void> _save() async {
    if (taskId == null || !end.isAfter(start)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Choose a task and an end after the start.',
              '请选择任务，并确保结束时间晚于开始时间。',
            ),
          ),
        ),
      );
      return;
    }
    setState(() => busy = true);
    try {
      final draft = SessionDraft(
        taskId: taskId!,
        startsAt: start,
        endsAt: end,
        outcome: outcome,
      );
      final controller = ref.read(appControllerProvider);
      if (widget.session == null) {
        await controller.addSession(draft);
      } else {
        await controller.updateSession(widget.session!, draft);
      }
      if (mounted) widget.onClose();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(error, 'Could not save session.', '无法保存专注时段。'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _delete() async {
    final session = widget.session;
    if (session == null) return;
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr('Delete planned session?', '删除计划专注时段？')),
            content: Text(
              tr(
                'Move this planned session to Trash? The task remains and the session can be restored.',
                '将此计划专注时段移入回收站？关联任务会保留，且该时段可恢复。',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Cancel', '取消')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('Delete', '删除')),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    setState(() => busy = true);
    try {
      await ref.read(appControllerProvider).deleteSession(session.id);
      if (mounted) widget.onClose();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(error, 'Could not delete session.', '无法删除专注时段。'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final candidates = controller.tasks
        .where((task) => task.isOpen || task.id == taskId)
        .toList();
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.session == null
                      ? tr('Plan work session', '规划专注时段')
                      : tr('Work session', '专注时段'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: tr('Close', '关闭'),
                onPressed: widget.onClose,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(0, 8, 14, 12),
              children: [
                AnchoredSelectField<String>(
                  initialValue: taskId,
                  decoration: InputDecoration(labelText: tr('Task', '任务')),
                  items: candidates
                      .map(
                        (task) => DropdownMenuItem(
                          value: task.id,
                          child: Text(
                            task.title,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => taskId = value),
                ),
                const SizedBox(height: 15),
                Text(
                  tr('Start', '开始时间'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                _dateTimeRow(start, true),
                const SizedBox(height: 12),
                Text(
                  tr('End', '结束时间'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                _dateTimeRow(end, false),
                const SizedBox(height: 16),
                AnchoredSelectField<SessionOutcome>(
                  initialValue: outcome,
                  decoration: InputDecoration(
                    labelText: tr('Outcome', '执行结果'),
                  ),
                  items: SessionOutcome.values
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(sessionOutcomeLabel(value)),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => outcome = value!),
                ),
                const SizedBox(height: 12),
                Text(
                  tr(
                    'Session outcome is manual and does not complete the task.',
                    '专注时段结果需手动记录，不会自动完成任务。',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          DialogActionBar(
            children: [
              if (widget.session != null)
                TextButton.icon(
                  onPressed: busy ? null : _delete,
                  icon: const Icon(Icons.delete_outline),
                  label: Text(tr('Delete', '删除')),
                ),
              FilledButton.icon(
                onPressed: busy ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(
                  busy
                      ? tr('Saving…', '保存中…')
                      : tr('Save session', '保存专注时段'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dateTimeRow(DateTime value, bool isStart) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: () => _pick(isStart, true),
            child: Text(MaterialLocalizations.of(context).formatShortDate(value)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton(
            onPressed: () => _pick(isStart, false),
            child: Text(
              TimeOfDay.fromDateTime(value).format(context),
            ),
          ),
        ),
      ],
    ),
  );
}
