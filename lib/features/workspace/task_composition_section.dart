import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/models.dart';
import '../../domain/task_composition.dart';
import '../../domain/task_view_preferences.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../shared/inline_spelling_controller.dart';
import '../shared/checklist_entry.dart';
import '../shared/liquid_glass_menu.dart';
import 'checklist_item_dialog.dart';
import 'composition_text.dart';

class TaskCompositionSection extends ConsumerStatefulWidget {
  const TaskCompositionSection({
    super.key,
    required this.task,
    required this.onAddSubtask,
  });
  final LifeTask task;
  final VoidCallback? onAddSubtask;

  @override
  ConsumerState<TaskCompositionSection> createState() =>
      _TaskCompositionSectionState();
}

class _TaskCompositionSectionState
    extends ConsumerState<TaskCompositionSection> {
  late final entry = InlineSpellingController(
    enabled: ref
        .read(appControllerProvider)
        .taskViewPreferences
        .spellCheckEnabled,
  );
  String? error;

  @override
  void dispose() {
    entry.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      if (mounted) setState(() => error = null);
    } catch (failure) {
      if (mounted) setState(() => error = failureMessage(failure, 'Could not update the task details.', '无法更新任务详情。'));
    }
  }

  Future<void> _rename(TaskChecklistItem item) async {
    final value = await editChecklistItem(
      context,
      title: tr('Edit checklist item', '编辑检查项'),
      initialValue: item.title,
      spellCheckEnabled: ref
          .read(appControllerProvider)
          .taskViewPreferences
          .spellCheckEnabled,
    );
    if (value != null && value.isNotEmpty && mounted) {
      await _run(
        () => ref
            .read(appControllerProvider)
            .updateChecklistItem(item, title: value),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        entry.enabled = controller.taskViewPreferences.spellCheckEnabled;
      }
    });
    final items = controller.checklistItems
        .where((item) => item.taskId == widget.task.id)
        .toList();
    final children = controller.tasks
        .where((task) => controller.taskParents[task.id] == widget.task.id)
        .toList();
    final done = items.where((item) => item.done).length;
    final childDone = children
        .where((task) => task.status == TaskStatus.completed)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(
            'Checklist${items.isEmpty ? '' : ' · $done/${items.length}'}',
            '检查清单${items.isEmpty ? '' : ' · $done/${items.length}'}',
          ),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        for (var index = 0; index < items.length; index++)
          ChecklistItemRow(
            key: ValueKey(items[index].id),
            title: items[index].title,
            display: controller.taskViewPreferences.compositionTextDisplay,
            done: items[index].done,
            onChanged: (value) => _run(
              () => controller.updateChecklistItem(items[index], done: value),
            ),
            onEdit: () => _rename(items[index]),
            onMoveUp: index == 0
                ? null
                : () => _run(
                    () => controller.moveChecklistItem(items[index], -1),
                  ),
            onMoveDown: index == items.length - 1
                ? null
                : () =>
                      _run(() => controller.moveChecklistItem(items[index], 1)),
            onRemove: () =>
                _run(() => controller.removeChecklistItem(items[index])),
          ),
        ChecklistEntry(
          fieldKey: const ValueKey('saved-checklist-entry'),
          controller: entry,
          onAdd: _add,
          tooltip: tr('Add checklist item', '添加检查项'),
        ),
        const SizedBox(height: 12),
        const Divider(),
        Row(
          children: [
            Expanded(
              child: Text(
                tr(
                  'Subtasks${children.isEmpty ? '' : ' · $childDone/${children.length}'}',
                  '子任务${children.isEmpty ? '' : ' · $childDone/${children.length}'}',
                ),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (widget.onAddSubtask != null)
              TextButton.icon(
                onPressed: widget.onAddSubtask,
                icon: const Icon(Icons.add),
                label: Text(tr('Add subtask', '添加子任务')),
              ),
          ],
        ),
        for (var index = 0; index < children.length; index++)
          ListTile(
            dense: true,
            leading: Icon(
              children[index].status == TaskStatus.completed
                  ? Icons.check_circle
                  : Icons.radio_button_unchecked,
            ),
            title: CompositionText(
              text: children[index].title,
              display: controller.taskViewPreferences.compositionTextDisplay,
            ),
            subtitle: Text(taskStatusLabel(children[index].status)),
            onTap: () => controller.select(children[index].id),
          ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }

  Future<void> _add() async {
    final title = entry.text.trim();
    if (title.isEmpty) return;
    await _run(
      () => ref
          .read(appControllerProvider)
          .addChecklistItem(widget.task.id, title),
    );
    if (error == null) entry.clear();
  }
}

class ChecklistItemRow extends StatefulWidget {
  const ChecklistItemRow({
    super.key,
    required this.title,
    this.display = CompositionTextDisplay.compact,
    required this.done,
    required this.onChanged,
    required this.onEdit,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onRemove,
  });

  final String title;
  final CompositionTextDisplay display;
  final bool done;
  final ValueChanged<bool> onChanged;
  final VoidCallback onEdit;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onRemove;

  @override
  State<ChecklistItemRow> createState() => _ChecklistItemRowState();
}

class _ChecklistItemRowState extends State<ChecklistItemRow> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      decoration: widget.done ? TextDecoration.lineThrough : null,
      color: widget.done ? theme.colorScheme.onSurfaceVariant : null,
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                value: widget.done,
                semanticLabel: tr(
                  'Complete ${widget.title}',
                  '完成 ${widget.title}',
                ),
                onChanged: (value) => widget.onChanged(value ?? false),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: CompositionText(
                    text: widget.title,
                    display: widget.display,
                    style: style,
                  ),
                ),
              ),
              LiquidGlassMenuButton<String>(
                tooltip: tr(
                  'Checklist actions for ${widget.title}',
                  '“${widget.title}”的检查项操作',
                ),
                bareIcon: true,
                iconButtonSize: 32,
                preferRightAlign: true,
                onSelected: (action) {
                  switch (action) {
                    case 'edit':
                      widget.onEdit();
                    case 'up':
                      widget.onMoveUp?.call();
                    case 'down':
                      widget.onMoveDown?.call();
                    case 'remove':
                      widget.onRemove();
                  }
                },
                itemBuilder: (_) => [
                  LiquidGlassMenuItem(
                    value: 'edit',
                    icon: Icons.edit_outlined,
                    label: tr('Edit', '编辑'),
                  ),
                  if (widget.onMoveUp != null)
                    LiquidGlassMenuItem(
                      value: 'up',
                      icon: Icons.arrow_upward_rounded,
                      label: tr('Move up', '上移'),
                    ),
                  if (widget.onMoveDown != null)
                    LiquidGlassMenuItem(
                      value: 'down',
                      icon: Icons.arrow_downward_rounded,
                      label: tr('Move down', '下移'),
                    ),
                  LiquidGlassMenuItem(
                    value: 'remove',
                    icon: Icons.delete_outline,
                    label: tr('Remove', '移除'),
                    danger: true,
                  ),
                ],
                icon: const Icon(Icons.more_vert),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
