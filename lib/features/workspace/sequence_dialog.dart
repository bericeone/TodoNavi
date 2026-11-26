import 'package:life_manager/features/shared/anchored_select_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/models.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../scheduling/smart_reschedule.dart';

class SequenceDialog extends ConsumerStatefulWidget {
  const SequenceDialog({super.key});

  @override
  ConsumerState<SequenceDialog> createState() => _SequenceDialogState();
}

class _SequenceDialogState extends ConsumerState<SequenceDialog> {
  String? selectedId;
  bool busy = false;

  Future<String?> _askName(String title, [String initial = '']) async {
    final field = TextEditingController(text: initial);
    try {
      return await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: TextField(
            controller: field,
            autofocus: true,
            decoration: InputDecoration(
              labelText: tr('Sequence name', '序列名称'),
            ),
            onSubmitted: (_) => Navigator.pop(context, field.text),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel', '取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, field.text),
              child: Text(tr('Save', '保存')),
            ),
          ],
        ),
      );
    } finally {
      field.dispose();
    }
  }

  Future<void> _run(Future<void> Function(AppController) action) async {
    setState(() => busy = true);
    try {
      await action(ref.read(appControllerProvider));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(error, 'Sequence change failed.', '任务序列更新失败。'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _create() async {
    final name = await _askName(tr('New sequence', '新建任务序列'));
    if (name == null) return;
    await _run((controller) async {
      final before = controller.sequences.map((item) => item.id).toSet();
      await controller.addSequence(name);
      selectedId = controller.sequences
          .firstWhere((item) => !before.contains(item.id))
          .id;
    });
  }

  Future<void> _addTask(TaskSequence sequence, AppController controller) async {
    final available = controller.tasks
        .where(
          (task) => !controller.sequences.any(
            (item) => item.taskIds.contains(task.id),
          ),
        )
        .toList();
    final taskId = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(tr('Add task to sequence', '添加任务到序列')),
        children: available.isEmpty
            ? [
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    tr(
                      'No unassigned tasks available.',
                      '没有可添加的未分配任务。',
                    ),
                  ),
                ),
              ]
            : available
                  .map(
                    (task) => SimpleDialogOption(
                      onPressed: () => Navigator.pop(context, task.id),
                      child: Text(task.title),
                    ),
                  )
                  .toList(),
      ),
    );
    if (taskId == null) return;
    await _run(
      (value) =>
          value.setSequenceTasks(sequence, [...sequence.taskIds, taskId]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final selected = controller.sequences
        .where((item) => item.id == selectedId)
        .firstOrNull;
    final byId = {for (final task in controller.tasks) task.id: task};
    return Dialog(
      child: SizedBox(
        width: 650,
        height: 560,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('Task sequences', '任务序列'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Close', '关闭'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(
                tr(
                  'Sequences keep an explicit order. They do not make tasks prerequisites.',
                  '任务序列用于保持明确的先后顺序，不会将任务设为强制前置任务。',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: AnchoredSelectField<String?>(
                      key: ValueKey(selectedId),
                      initialValue: selectedId,
                      decoration: InputDecoration(
                        labelText: tr('Sequence', '任务序列'),
                      ),
                      items: [
                        DropdownMenuItem<String?>(
                          value: null,
                          child: Text(
                            tr('Choose a sequence', '选择一个任务序列'),
                          ),
                        ),
                        ...controller.sequences.map(
                          (item) => DropdownMenuItem<String?>(
                            value: item.id,
                            child: Text(item.name),
                          ),
                        ),
                      ],
                      onChanged: busy
                          ? null
                          : (value) => setState(() => selectedId = value),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('New sequence', '新建任务序列'),
                    onPressed: busy ? null : _create,
                    icon: const Icon(Icons.add),
                  ),
                  if (selected != null) ...[
                    IconButton(
                      tooltip: tr('Rename sequence', '重命名任务序列'),
                      onPressed: busy
                          ? null
                          : () async {
                              final name = await _askName(
                                tr('Rename sequence', '重命名任务序列'),
                                selected.name,
                              );
                              if (name != null) {
                                await _run(
                                  (value) =>
                                      value.renameSequence(selected, name),
                                );
                              }
                            },
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: tr('Delete sequence', '删除任务序列'),
                      onPressed: busy
                          ? null
                          : () async {
                              final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (context) => AlertDialog(
                                  title: Text(
                                    tr('Delete sequence?', '删除任务序列？'),
                                  ),
                                  content: Text(
                                    tr(
                                      'The tasks themselves will be kept.',
                                      '序列中的任务本身会被保留。',
                                    ),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(context, false),
                                      child: Text(tr('Cancel', '取消')),
                                    ),
                                    FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(context, true),
                                      child: Text(tr('Delete', '删除')),
                                    ),
                                  ],
                                ),
                              );
                              if (confirmed == true) {
                                await _run(
                                  (value) => value.deleteSequence(selected),
                                );
                                if (mounted) setState(() => selectedId = null);
                              }
                            },
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              if (selected != null) ...[
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => _addTask(selected, controller),
                      icon: const Icon(Icons.add),
                      label: Text(tr('Add task', '添加任务')),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: busy || selected.taskIds.isEmpty
                          ? null
                          : () => showDialog<bool>(
                              context: context,
                              barrierDismissible: false,
                              builder: (_) => SmartRescheduleDialog(
                                scope: 'sequence:${selected.id}',
                                taskIds: selected.taskIds,
                              ),
                            ),
                      icon: const Icon(Icons.auto_fix_high),
                      label: Text(tr('Reschedule sequence', '重排任务序列')),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: selected.taskIds.isEmpty
                      ? Center(
                          child: Text(
                            tr('No tasks in this sequence.', '此序列中暂无任务。'),
                          ),
                        )
                      : ListView.builder(
                          itemCount: selected.taskIds.length,
                          itemBuilder: (context, index) {
                            final taskId = selected.taskIds[index];
                            final task = byId[taskId];
                            return ListTile(
                              leading: Text('${index + 1}'),
                              title: Text(
                                task?.title ?? tr('Task removed', '任务已移除'),
                              ),
                              subtitle: task?.status == TaskStatus.completed
                                  ? Text(tr('Completed', '已完成'))
                                  : null,
                              trailing: Wrap(
                                children: [
                                  IconButton(
                                    tooltip: tr('Move up', '上移'),
                                    onPressed: busy || index == 0
                                        ? null
                                        : () => _move(selected, index, -1),
                                    icon: const Icon(Icons.arrow_upward),
                                  ),
                                  IconButton(
                                    tooltip: tr('Move down', '下移'),
                                    onPressed:
                                        busy ||
                                            index == selected.taskIds.length - 1
                                        ? null
                                        : () => _move(selected, index, 1),
                                    icon: const Icon(Icons.arrow_downward),
                                  ),
                                  IconButton(
                                    tooltip: tr(
                                      'Remove from sequence',
                                      '从序列中移除',
                                    ),
                                    onPressed: busy
                                        ? null
                                        : () => _run(
                                            (value) => value.setSequenceTasks(
                                              selected,
                                              [...selected.taskIds]
                                                ..removeAt(index),
                                            ),
                                          ),
                                    icon: const Icon(
                                      Icons.remove_circle_outline,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ] else
                Expanded(
                  child: Center(
                    child: Text(
                      tr(
                        'Create or choose a sequence.',
                        '请新建或选择一个任务序列。',
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _move(TaskSequence sequence, int index, int offset) async {
    final ids = [...sequence.taskIds];
    final id = ids.removeAt(index);
    ids.insert(index + offset, id);
    await _run((controller) => controller.setSequenceTasks(sequence, ids));
  }
}
