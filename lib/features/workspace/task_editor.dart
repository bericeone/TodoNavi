import 'package:life_manager/features/shared/anchored_select_field.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/models.dart';
import '../../domain/notifications.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../widget/native_widget_service.dart';
import 'task_notification_field.dart';
import '../../domain/task_view_preferences.dart';
import '../shared/icon_picker.dart';
import '../shared/checklist_entry.dart';
import '../shared/liquid_glass_menu.dart';
import '../shared/onetake_controls.dart';
import '../../theme/onetake_theme.dart';
import '../shared/inline_spelling_controller.dart';
import '../../domain/recurrence.dart';
import '../calendar/session_editor.dart';
import '../time_tracking/time_tracking_dialog.dart';
import '../templates/templates_dialog.dart';
import 'series_editor.dart';
import 'task_resources_section.dart';
import 'task_composition_section.dart';
import 'checklist_item_dialog.dart';
import 'composition_text.dart';
import 'progressive_plan_dialog.dart';

class _DraftSubtask {
  _DraftSubtask(this.title, {this.plannedDay, this.deadline});
  String title;
  DateTime? plannedDay;
  DateTime? deadline;
}

class TaskEditor extends ConsumerStatefulWidget {
  const TaskEditor({
    super.key,
    this.task,
    this.parentTaskId,
    this.initialScheduled,
    this.onSaved,
    this.onCancel,
  });
  final LifeTask? task;
  final String? parentTaskId;
  final DateTime? initialScheduled;
  final VoidCallback? onSaved;
  final VoidCallback? onCancel;

  @override
  ConsumerState<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends ConsumerState<TaskEditor> {
  late final InlineSpellingController title;
  late final InlineSpellingController notes;
  late final TextEditingController plannedDuration;
  late final TextEditingController remainingWork;
  late final TextEditingController recurrenceInterval;
  late final TextEditingController recurrenceCount;
  late final TextEditingController progressiveSteps;
  late final InlineSpellingController checklistEntry;
  final List<String> draftChecklist = [];
  final List<_DraftSubtask> draftSubtasks = [];
  final ScrollController editorScroll = ScrollController();
  late TaskStatus status;
  late int priority;
  String? categoryId;
  String? projectId;
  int organizationPickerRevision = 0;
  DateTime? scheduled;
  DateTime? deadline;
  DateTime? recurrenceEnd;
  RecurrenceKind? recurrenceKind;
  Set<int> recurrenceWeekdays = {};
  bool repeatPlanAtEnd = false;
  TaskNotification notification = const TaskNotification();
  bool saving = false;
  bool schedulingLocked = false;
  String? iconKey;
  LifeTask? currentTask;
  late Set<String> prerequisiteIds;
  bool savingPrerequisites = false;

  @override
  void initState() {
    super.initState();
    final task = widget.task;
    currentTask = task;
    notification = task?.notification ?? const TaskNotification();
    final workspace = ref.read(appControllerProvider);
    iconKey = task == null ? null : workspace.iconKeys['task:${task.id}'];
    prerequisiteIds = workspace.dependencies
        .where((link) => link.taskId == task?.id)
        .map((link) => link.prerequisiteId)
        .toSet();
    title = InlineSpellingController(
      text: task?.title ?? '',
      enabled: workspace.taskViewPreferences.spellCheckEnabled,
    );
    notes = InlineSpellingController(
      text: task?.notes ?? '',
      enabled: workspace.taskViewPreferences.spellCheckEnabled,
    );
    plannedDuration = TextEditingController(
      text: task?.plannedDurationMinutes?.toString() ?? '',
    );
    remainingWork = TextEditingController(
      text: task?.remainingWorkMinutes?.toString() ?? '',
    );
    recurrenceInterval = TextEditingController(text: '1');
    recurrenceCount = TextEditingController();
    progressiveSteps = TextEditingController();
    checklistEntry = InlineSpellingController(
      enabled: workspace.taskViewPreferences.spellCheckEnabled,
    );
    schedulingLocked = task?.schedulingLocked ?? false;
    status = task?.status ?? TaskStatus.notStarted;
    priority = task?.priority ?? 0;
    categoryId = task?.categoryId;
    projectId = task?.projectId;
    if (task == null && widget.parentTaskId != null) {
      final parent = workspace.tasks
          .where((item) => item.id == widget.parentTaskId)
          .firstOrNull;
      categoryId = parent?.categoryId;
      projectId = parent?.projectId;
    }
    if (task == null && workspace.view == WorkspaceView.category) {
      categoryId = workspace.scopeId;
    } else if (task == null && workspace.view == WorkspaceView.project) {
      projectId = workspace.scopeId;
      for (final project in workspace.projects) {
        if (project.id == projectId) categoryId = project.categoryId;
      }
    }
    scheduled = task != null
        ? (task.scheduledDate == null
              ? null
              : DateTime.parse(task.scheduledDate!))
        : widget.initialScheduled ??
              (workspace.view != WorkspaceView.anytime &&
                      workspace.taskViewPreferences.newTaskPlannedDay ==
                          NewTaskPlannedDay.today
                  ? DateTime.now()
                  : null);
    deadline = task?.deadlineDate == null
        ? null
        : DateTime.parse(task!.deadlineDate!);
  }

  @override
  void dispose() {
    title.dispose();
    notes.dispose();
    plannedDuration.dispose();
    remainingWork.dispose();
    recurrenceInterval.dispose();
    recurrenceCount.dispose();
    progressiveSteps.dispose();
    checklistEntry.dispose();
    editorScroll.dispose();
    super.dispose();
  }

  Future<String?> _newOrganizationName({
    required String titleText,
    required String labelText,
  }) async {
    var name = '';
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(titleText),
        content: TextField(
          autofocus: true,
          maxLength: 80,
          decoration: InputDecoration(labelText: labelText),
          onChanged: (value) => name = value,
          onSubmitted: (value) {
            if (value.trim().isNotEmpty) {
              Navigator.pop(dialogContext, value.trim());
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () {
              if (name.trim().isNotEmpty) {
                Navigator.pop(dialogContext, name.trim());
              }
            },
            child: Text(tr('Create', '创建')),
          ),
        ],
      ),
    );
  }

  Future<void> _createCategory() async {
    final name = await _newOrganizationName(
      titleText: tr('New category', '新建分类'),
      labelText: tr('category name', '分类名称'),
    );
    if (name == null || !mounted) {
      if (mounted) setState(() => organizationPickerRevision++);
      return;
    }
    try {
      final controller = ref.read(appControllerProvider);
      await controller.addCategory(name);
      if (mounted) {
        setState(() {
          categoryId = controller.categories
              .where((item) => item.name == name)
              .last
              .id;
          projectId = null;
          organizationPickerRevision++;
        });
      }
    } catch (error) {
      if (mounted) setState(() => organizationPickerRevision++);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(failureMessage(error, 'Could not create the category.', '无法创建分类。'))));
      }
    }
  }

  Future<void> _createProject() async {
    final parentId = categoryId;
    if (parentId == null) return;
    final name = await _newOrganizationName(
      titleText: tr('New project', '新建项目'),
      labelText: tr('project name', '项目名称'),
    );
    if (name == null || !mounted) {
      if (mounted) setState(() => organizationPickerRevision++);
      return;
    }
    try {
      final controller = ref.read(appControllerProvider);
      await controller.addProject(parentId, name);
      if (mounted) {
        setState(() {
          projectId = controller.projects
              .where((item) => item.categoryId == parentId && item.name == name)
              .last
              .id;
          organizationPickerRevision++;
        });
      }
    } catch (error) {
      if (mounted) setState(() => organizationPickerRevision++);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(failureMessage(error, 'Could not create the project.', '无法创建项目。'))));
      }
    }
  }

  void _addDraftChecklist() {
    final value = checklistEntry.text.trim();
    if (value.isEmpty) return;
    setState(() {
      draftChecklist.add(value);
      checklistEntry.clear();
    });
  }

  Future<void> _editDraftChecklist(int index) async {
    final result = await editChecklistItem(
      context,
      title: tr('Edit checklist item', '编辑检查项'),
      initialValue: draftChecklist[index],
      spellCheckEnabled: ref
          .read(appControllerProvider)
          .taskViewPreferences
          .spellCheckEnabled,
    );
    if (result != null && result.isNotEmpty && mounted) {
      setState(() => draftChecklist[index] = result);
    }
  }

  Future<void> _editDraftSubtask([int? index]) async {
    final previous = index == null ? null : draftSubtasks[index];
    final field = InlineSpellingController(
      text: previous?.title ?? '',
      enabled: ref
          .read(appControllerProvider)
          .taskViewPreferences
          .spellCheckEnabled,
    );
    ModalRoute<dynamic>? dialogRoute;
    DateTime? plannedDay = previous?.plannedDay;
    DateTime? childDeadline = previous?.deadline;
    final result = await showDialog<_DraftSubtask>(
      context: context,
      builder: (dialogContext) {
        dialogRoute ??= ModalRoute.of(dialogContext);
        return StatefulBuilder(
          builder: (dialogContext, update) => AlertDialog(
            title: Text(
              index == null
                  ? tr('Add subtask', '添加子任务')
                  : tr('Edit subtask', '编辑子任务'),
            ),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    key: const ValueKey('draft-subtask-title'),
                    controller: field,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: tr('Title', '标题'),
                    ),
                  ),
                  for (final isDeadline in [false, true])
                    ListTile(
                      title: Text(
                        isDeadline
                            ? tr('Deadline', '截止日期')
                            : tr('Planned day', '计划日期'),
                      ),
                      subtitle: Text(
                        (isDeadline ? childDeadline : plannedDay) == null
                            ? tr('No date', '无日期')
                            : localDate(
                                (isDeadline ? childDeadline : plannedDay)!,
                              ),
                      ),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: dialogContext,
                          initialDate:
                              (isDeadline ? childDeadline : plannedDay) ??
                              DateTime.now(),
                          firstDate: DateTime(1900),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          update(() {
                            if (isDeadline) {
                              childDeadline = picked;
                            } else {
                              plannedDay = picked;
                            }
                          });
                        }
                      },
                      trailing:
                          (isDeadline ? childDeadline : plannedDay) == null
                          ? null
                          : IconButton(
                              tooltip: isDeadline
                                  ? tr('Clear deadline', '清除截止日期')
                                  : tr('Clear planned day', '清除计划日期'),
                              icon: const Icon(Icons.close),
                              onPressed: () => update(() {
                                if (isDeadline) {
                                  childDeadline = null;
                                } else {
                                  plannedDay = null;
                                }
                              }),
                            ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(tr('Cancel', '取消')),
              ),
              FilledButton(
                onPressed: () {
                  final cleaned = field.text.trim();
                  if (cleaned.isNotEmpty) {
                    Navigator.pop(
                      dialogContext,
                      _DraftSubtask(
                        cleaned,
                        plannedDay: plannedDay,
                        deadline: childDeadline,
                      ),
                    );
                  }
                },
                child: Text(tr('Save', '保存')),
              ),
            ],
          ),
        );
      },
    );
    // The dialog remains mounted through its exit animation after showDialog returns.
    await dialogRoute?.completed;
    field.dispose();
    if (result != null && mounted) {
      setState(() {
        if (index == null) {
          draftSubtasks.add(result);
        } else {
          draftSubtasks[index] = result;
        }
      });
    }
  }

  Widget _draftCompositionSection() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        tr('Checklist', '检查清单'),
        style: Theme.of(context).textTheme.titleSmall,
      ),
      for (var index = 0; index < draftChecklist.length; index++)
        ListTile(
          dense: true,
          title: CompositionText(
            text: draftChecklist[index],
            display: ref
                .watch(appControllerProvider)
                .taskViewPreferences
                .compositionTextDisplay,
          ),
          trailing: LiquidGlassMenuButton<String>(
            tooltip: tr('Draft checklist actions', '草稿检查项操作'),
            bareIcon: true,
            iconButtonSize: 32,
            preferRightAlign: true,
            onSelected: (action) {
              if (action == 'edit') {
                _editDraftChecklist(index);
              } else if (action == 'remove') {
                setState(() => draftChecklist.removeAt(index));
              } else if (action == 'up' || action == 'down') {
                setState(() {
                  final item = draftChecklist.removeAt(index);
                  draftChecklist.insert(
                    index + (action == 'up' ? -1 : 1),
                    item,
                  );
                });
              }
            },
            itemBuilder: (_) => [
              LiquidGlassMenuItem(
                value: 'edit',
                icon: Icons.edit_outlined,
                label: tr('Edit', '编辑'),
              ),
              if (index > 0)
                LiquidGlassMenuItem(
                  value: 'up',
                  icon: Icons.arrow_upward_rounded,
                  label: tr('Move up', '上移'),
                ),
              if (index < draftChecklist.length - 1)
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
          ),
        ),
      ChecklistEntry(
        fieldKey: const ValueKey('draft-checklist-entry'),
        controller: checklistEntry,
        onAdd: _addDraftChecklist,
        tooltip: tr('Add draft checklist item', '添加草稿检查项'),
      ),
      const SizedBox(height: 12),
      const Divider(),
      Row(
        children: [
          Expanded(
            child: Text(
              tr('Subtasks', '子任务'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          TextButton.icon(
            onPressed: () => _editDraftSubtask(),
            icon: const Icon(Icons.add),
            label: Text(tr('Add subtask', '添加子任务')),
          ),
        ],
      ),
      for (var index = 0; index < draftSubtasks.length; index++)
        ListTile(
          dense: true,
          title: CompositionText(
            text: draftSubtasks[index].title,
            display: ref
                .watch(appControllerProvider)
                .taskViewPreferences
                .compositionTextDisplay,
          ),
          subtitle: Text(
            [
              if (draftSubtasks[index].plannedDay != null)
                tr(
                  'Planned ${localDate(draftSubtasks[index].plannedDay!)}',
                  '计划日期 ${localDate(draftSubtasks[index].plannedDay!)}',
                ),
              if (draftSubtasks[index].deadline != null)
                tr(
                  'Deadline ${localDate(draftSubtasks[index].deadline!)}',
                  '截止日期 ${localDate(draftSubtasks[index].deadline!)}',
                ),
            ].join(' · '),
          ),
          trailing: LiquidGlassMenuButton<String>(
            tooltip: tr('Draft subtask actions', '草稿子任务操作'),
            bareIcon: true,
            iconButtonSize: 32,
            preferRightAlign: true,
            onSelected: (action) {
              if (action == 'edit') _editDraftSubtask(index);
              if (action == 'remove') {
                setState(() => draftSubtasks.removeAt(index));
              }
            },
            itemBuilder: (_) => [
              LiquidGlassMenuItem(
                value: 'edit',
                icon: Icons.edit_outlined,
                label: tr('Edit', '编辑'),
              ),
              LiquidGlassMenuItem(
                value: 'remove',
                icon: Icons.delete_outline,
                label: tr('Remove', '移除'),
                danger: true,
              ),
            ],
          ),
        ),
    ],
  );

  Future<void> _save() async {
    if (title.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Enter a task title.', '请输入任务标题。'))),
      );
      return;
    }
    setState(() => saving = true);
    try {
      final controller = ref.read(appControllerProvider);
      TaskNotification.fromJson(notification.toJson());
      final notificationChanged = !notification.sameAs(
        currentTask?.notification ?? const TaskNotification(),
      );
      if (notificationChanged &&
          notification.enabled &&
          !NativeWidgetService().isAvailable) {
        throw UserFacingStateError(
          tr(
            'The Windows companion is required for task notifications.',
            '任务提醒通知需要 Windows 配套组件运行。',
          ),
        );
      }
      if (notificationChanged &&
          notification.mode == 'custom' &&
          !notification.at!.isAfter(DateTime.now().toUtc())) {
        throw UserFacingFormatException(
          tr('Choose a future notification time.', '请选择未来的提醒时间。'),
        );
      }
      if (notificationChanged &&
          notification.mode == 'session' &&
          !controller.sessions.any(
            (s) =>
                s.taskId == currentTask?.id &&
                s.outcome == SessionOutcome.upcoming &&
                s.endsAt.isAfter(DateTime.now().toUtc()),
          )) {
        throw UserFacingFormatException(
          tr(
            'Add an upcoming work session or choose a custom notification time.',
            '请先添加待开始的工作时段，或选择自定义提醒时间。',
          ),
        );
      }
      final plannedMinutes = _parseMinutes(
        plannedDuration.text,
        tr('Planned minutes', '预计分钟数'),
      );
      final remainingMinutes = _parseMinutes(
        remainingWork.text,
        tr('Remaining minutes', '剩余分钟数'),
        allowZero: true,
      );
      final draft = TaskDraft(
        notification: notification,
        title: title.text,
        notes: notes.text,
        status: status,
        priority: priority,
        categoryId: categoryId,
        projectId: projectId,
        scheduledDate: scheduled == null ? null : localDate(scheduled!),
        deadlineDate: deadline == null ? null : localDate(deadline!),
        plannedDurationMinutes: plannedMinutes,
        remainingWorkMinutes: remainingMinutes,
        schedulingLocked: schedulingLocked,
      );
      final reviewedPrerequisiteIds = <String>{};
      if (currentTask != null &&
          draft.scheduledDate != currentTask!.scheduledDate &&
          draft.scheduledDate != null) {
        final byId = {for (final task in controller.tasks) task.id: task};
        final conflicts = controller.dependencies
            .where((link) => link.taskId == currentTask!.id)
            .map((link) => byId[link.prerequisiteId])
            .whereType<LifeTask>()
            .where(
              (task) =>
                  task.status != TaskStatus.completed &&
                  (task.scheduledDate == null ||
                      draft.scheduledDate!.compareTo(task.scheduledDate!) <= 0),
            )
            .toList();
        if (conflicts.isNotEmpty) {
          if (!mounted) return;
          final proceed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(
                tr('Plan before prerequisites?', '计划日期早于前置任务？'),
              ),
              content: Text(
                tr(
                  'This day is before unfinished prerequisite work: ${conflicts.map((task) => task.title).join(', ')}.',
                  '所选日期早于以下未完成的前置任务：${conflicts.map((task) => task.title).join('、')}。',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(tr('Cancel', '取消')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(tr('Save anyway', '仍然保存')),
                ),
              ],
            ),
          );
          if (proceed != true) return;
          reviewedPrerequisiteIds.addAll(conflicts.map((task) => task.id));
        }
      }
      if (currentTask == null) {
        if (widget.parentTaskId != null) {
          final parent = controller.tasks
              .where((task) => task.id == widget.parentTaskId)
              .firstOrNull;
          if (parent == null) {
            throw UserFacingStateError(tr('Parent task is unavailable', '父任务不可用'));
          }
          await controller.addSubtask(parent, draft);
        } else if (recurrenceKind == null) {
          await controller.addTaskWithComposition(
            draft,
            [
              ...draftChecklist,
              if (checklistEntry.text.trim().isNotEmpty)
                checklistEntry.text.trim(),
            ],
            [
              for (final child in draftSubtasks)
                TaskDraft(
                  title: child.title,
                  categoryId: categoryId,
                  projectId: projectId,
                  scheduledDate: child.plannedDay == null
                      ? null
                      : localDate(child.plannedDay!),
                  deadlineDate: child.deadline == null
                      ? null
                      : localDate(child.deadline!),
                ),
            ],
          );
        } else {
          if (draftChecklist.isNotEmpty ||
              checklistEntry.text.trim().isNotEmpty ||
              draftSubtasks.isNotEmpty) {
            throw UserFacingFormatException(
              tr(
                'Draft checklist items and subtasks cannot be added to a recurring task yet',
                '暂不支持在新建循环任务时直接添加草稿检查项和子任务',
              ),
            );
          }
          if (draft.scheduledDate == null) {
            throw UserFacingFormatException(
              tr('Select a scheduled day for recurrence', '请为循环任务选择计划日期'),
            );
          }
          final interval = int.tryParse(recurrenceInterval.text.trim());
          final countText = recurrenceCount.text.trim();
          final count = countText.isEmpty ? null : int.tryParse(countText);
          if (interval == null ||
              interval < 1 ||
              (countText.isNotEmpty && (count == null || count < 1))) {
            throw UserFacingFormatException(
              tr('Enter positive recurrence numbers', '请输入大于零的循环数值'),
            );
          }
          await controller.addRecurringTask(
            draft,
            RecurrenceRule(
              kind: recurrenceKind!,
              startDate: draft.scheduledDate!,
              interval: interval,
              weekdays: recurrenceKind == RecurrenceKind.weekdays
                  ? recurrenceWeekdays
                  : const {},
              endDate: recurrenceEnd == null ? null : localDate(recurrenceEnd!),
              maxOccurrences: count,
            ),
            progressiveSteps: progressiveSteps.text.trim().isEmpty
                ? const []
                : progressiveSteps.text
                      .split('\n')
                      .map((s) => s.trim())
                      .where((s) => s.isNotEmpty)
                      .toList(),
            repeatPlanAtEnd: repeatPlanAtEnd,
          );
        }
      } else {
        await controller.updateTask(
          currentTask!,
          draft,
          reviewedPrerequisiteIds: reviewedPrerequisiteIds,
        );
      }
      final saved = controller.selectedTask;
      if (saved != null) {
        final kind = currentTask == null && recurrenceKind != null
            ? 'series'
            : 'task';
        final id = kind == 'series'
            ? saved.recurrenceSeriesId ?? saved.id
            : saved.id;
        if (iconKey != controller.iconKeys['$kind:$id']) {
          await controller.setIcon(kind, id, iconKey);
        }
      }
      if (notificationChanged && notification.enabled) {
        final companion = NativeWidgetService();
        if (companion.supportsReminders) {
          try {
            await companion.ensureRemindersRunning();
          } catch (e) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    tr(
                      'Task saved; reminder companion could not start: $e',
                      '任务已保存，但提醒配套组件未能启动：$e',
                    ),
                  ),
                ),
              );
            }
          }
        }
      }
      if (mounted) widget.onSaved?.call();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(error, 'Could not save task.', '无法保存任务。'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _newSubtask(LifeTask parent) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: SizedBox(
          width: math.min(520, MediaQuery.sizeOf(dialogContext).width - 48),
          height: math.min(620, MediaQuery.sizeOf(dialogContext).height - 64),
          child: TaskEditor(
            parentTaskId: parent.id,
            onSaved: () => Navigator.pop(dialogContext),
            onCancel: () => Navigator.pop(dialogContext),
          ),
        ),
      ),
    );
  }

  int? _parseMinutes(String input, String label, {bool allowZero = false}) {
    final cleaned = input.trim();
    if (cleaned.isEmpty) return null;
    final value = int.tryParse(cleaned);
    if (value == null || value < (allowZero ? 0 : 1)) {
      throw UserFacingFormatException(
        tr(
          '$label must be ${allowZero ? 'zero or a positive' : 'a positive'} whole number',
          '$label必须为${allowZero ? '零或正' : '正'}整数',
        ),
      );
    }
    return value;
  }

  Future<void> _pickDate(bool isDeadline) async {
    final current = isDeadline ? deadline : scheduled;
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() {
        if (isDeadline) {
          deadline = picked;
        } else {
          scheduled = picked;
        }
      });
    }
  }

  Future<void> _pickRecurrenceEnd() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: recurrenceEnd ?? scheduled ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => recurrenceEnd = picked);
  }

  Widget _planStep(LifeTask task) {
    final assignment = ref
        .watch(appControllerProvider)
        .progressiveAssignments[task.id];
    if (assignment == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        assignment.title == null
            ? tr(
                'Recurring plan finished. Add more activities or choose repeat.',
                '渐进计划已完成。请添加更多活动或开启末尾循环。',
              )
            : tr('Current step: ${assignment.title}', '当前步骤：${assignment.title}'),
      ),
    );
  }

  Future<void> _skipOccurrence() async {
    final task = currentTask;
    if (task == null) return;
    final hasPlan = ref
        .read(appControllerProvider)
        .progressiveAssignments
        .containsKey(task.id);
    final carry = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Skip this occurrence?', '跳过本次任务？')),
        content: Text(
          hasPlan
              ? tr(
                  'This occurrence stays in history. Should the next scheduled occurrence repeat this activity?',
                  '本次任务将保留在历史记录中。下一次计划任务是否重复此活动步骤？',
                )
              : tr(
                  'This occurrence will be kept in history as skipped. For after-completion recurrence, no next day is calculated without an actual completion.',
                  '本次任务将以“已跳过”保留在历史记录中。对于“完成后间隔”类型的循环，若未实际完成则不会自动计算下一次日期。',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Keep task', '保留任务')),
          ),
          if (hasPlan)
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Skip and continue plan', '跳过并推进计划')),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              hasPlan
                  ? tr('Skip and carry step', '跳过并顺延此步')
                  : tr('Skip occurrence', '跳过本次'),
            ),
          ),
        ],
      ),
    );
    if (carry == null) return;
    try {
      await ref
          .read(appControllerProvider)
          .skipRecurringOccurrence(task, carryPlan: hasPlan ? carry : null);
      if (mounted) widget.onSaved?.call();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(
                error,
                'Could not skip occurrence.',
                '无法跳过本次任务。',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _resumeCompletionSeries() async {
    final skipped = currentTask;
    if (skipped == null) return;
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: tr('Planned day for the next occurrence', '下一次任务的计划日期'),
    );
    if (picked == null) return;
    try {
      await ref
          .read(appControllerProvider)
          .resumeCompletionSeries(skipped, localDate(picked));
      if (mounted) widget.onSaved?.call();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(error, 'Could not resume series.', '无法恢复循环系列。'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _editSeries() async {
    final task = currentTask;
    if (task == null) return;
    final applied = await showDialog<bool>(
      context: context,
      builder: (context) => SeriesEditorDialog(selected: task),
    );
    if (applied == true && mounted) widget.onSaved?.call();
  }

  Future<void> _editSession([WorkSession? session]) async {
    final task = widget.task;
    if (task == null) return;
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: SizedBox(
          width: math.min(460, MediaQuery.sizeOf(context).width - 48),
          height: math.min(550, MediaQuery.sizeOf(context).height - 64),
          child: SessionEditor(
            session: session,
            initialTaskId: task.id,
            initialDay: scheduled ?? DateTime.now(),
            onClose: () => Navigator.pop(context),
          ),
        ),
      ),
    );
  }

  Future<void> _savePrerequisites() async {
    final task = currentTask;
    if (task == null) return;
    setState(() => savingPrerequisites = true);
    try {
      final controller = ref.read(appControllerProvider);
      await controller.setPrerequisites(task, prerequisiteIds);
      currentTask = controller.tasks.firstWhere((item) => item.id == task.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Prerequisites saved.', '前置任务已保存。')),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(
                error,
                'Could not save prerequisites.',
                '无法保存前置任务。',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => savingPrerequisites = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final field in [title, notes, checklistEntry]) {
        field.enabled = controller.taskViewPreferences.spellCheckEnabled;
      }
    });
    final projectChoices = controller.projects
        .where((project) => project.categoryId == categoryId)
        .toList();
    final parentTitle = ref
            .watch(appControllerProvider)
            .tasks
            .where((item) => item.id == widget.parentTaskId)
            .map((item) => item.title)
            .firstOrNull ??
        tr('task', '任务');
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.task == null
                      ? tr('New task', '新建任务')
                      : tr('Task details', '任务详情'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: tr('Close details', '关闭详情'),
                onPressed: widget.onCancel,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Scrollbar(
              controller: editorScroll,
              thumbVisibility: true,
              child: ListView(
                key: ValueKey(
                  'task-editor:${widget.task?.id ?? widget.parentTaskId ?? 'new'}',
                ),
                controller: editorScroll,
                padding: const EdgeInsets.fromLTRB(0, 8, 14, 16),
                children: [
                  if (widget.parentTaskId != null) ...[
                    Text(
                      tr(
                        'Subtask of $parentTitle',
                        '所属父任务：$parentTitle',
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: OnetakeFocusRing(
                          child: TextField(
                            key: const ValueKey('task-title-field'),
                            controller: title,
                            autofocus: widget.task == null,
                            decoration: InputDecoration(
                              labelText: tr('Title *', '标题 *'),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.outlined(
                        tooltip: tr('Choose task icon', '选择任务图标'),
                        icon: Icon(
                          iconForKey(
                            iconKey ??
                                (widget.task?.recurrenceSeriesId == null
                                    ? null
                                    : controller
                                          .iconKeys['series:${widget.task!.recurrenceSeriesId}']),
                            Icons.task_alt_outlined,
                          ),
                        ),
                        onPressed: () async {
                          final choice = await chooseBuiltInIcon(
                            context,
                            current: iconKey,
                          );
                          if (choice.$1 && mounted) {
                            setState(() => iconKey = choice.$2);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  OnetakeFocusRing(
                    child: TextField(
                      key: const ValueKey('task-notes-field'),
                      controller: notes,
                      minLines: 2,
                      maxLines: 4,
                      decoration: InputDecoration(
                        labelText: tr('Notes', '备注'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    tr('Schedule', '日期安排'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final planned = _dateRow(
                        tr('Scheduled day', '计划日期'),
                        scheduled,
                        () => _pickDate(false),
                        () => setState(() => scheduled = null),
                      );
                      final due = _dateRow(
                        tr('Deadline', '截止日期'),
                        deadline,
                        () => _pickDate(true),
                        () => setState(() => deadline = null),
                      );
                      if (constraints.maxWidth < 380) {
                        return Column(children: [planned, due]);
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: planned),
                          const SizedBox(width: 12),
                          Expanded(child: due),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  Text(
                    tr('Organization', '分类与项目'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  AnchoredSelectField<String?>(
                    key: ValueKey(
                      'category:$categoryId:$organizationPickerRevision',
                    ),
                    initialValue: categoryId,
                    decoration: InputDecoration(
                      labelText: tr('Category', '分类'),
                    ),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(tr('None / Inbox', '无 / 收件箱')),
                      ),
                      ...controller.categories.map(
                        (category) => DropdownMenuItem<String?>(
                          value: category.id,
                          child: Text(category.name),
                        ),
                      ),
                      DropdownMenuItem<String?>(
                        value: '__new_category__',
                        child: Text(tr('+ New Category', '+ 新建分类')),
                      ),
                    ],
                    onChanged: (value) {
                      if (value == '__new_category__') {
                        _createCategory();
                        return;
                      }
                      setState(() {
                        categoryId = value;
                        projectId = null;
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  AnchoredSelectField<String?>(
                    key: ValueKey(
                      'project:$projectId:$categoryId:$organizationPickerRevision',
                    ),
                    initialValue: projectId,
                    decoration: InputDecoration(
                      labelText: tr('Project', '项目'),
                    ),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(tr('None', '无')),
                      ),
                      ...projectChoices.map(
                        (project) => DropdownMenuItem<String?>(
                          value: project.id,
                          child: Text(project.name),
                        ),
                      ),
                      DropdownMenuItem<String?>(
                        value: '__new_project__',
                        child: Text(tr('+ New Project', '+ 新建项目')),
                      ),
                    ],
                    onChanged: categoryId == null
                        ? null
                        : (value) {
                            if (value == '__new_project__') {
                              _createProject();
                            } else {
                              setState(() => projectId = value);
                            }
                          },
                  ),
                  if (widget.task == null) ...[
                    const SizedBox(height: 12),
                    if (widget.parentTaskId == null)
                      AnchoredSelectField<RecurrenceKind?>(
                        initialValue: recurrenceKind,
                        decoration: InputDecoration(
                          labelText: tr('Repeat', '重复'),
                        ),
                        items: [
                          DropdownMenuItem<RecurrenceKind?>(
                            value: null,
                            child: Text(tr('Does not repeat', '不重复')),
                          ),
                          for (final kind in RecurrenceKind.values)
                            DropdownMenuItem(
                              value: kind,
                              child: Text(recurrenceKindLabel(kind)),
                            ),
                        ],
                        onChanged: (value) => setState(() {
                          recurrenceKind = value;
                          if (value != null) status = TaskStatus.notStarted;
                          if (value == RecurrenceKind.weekdays &&
                              recurrenceWeekdays.isEmpty) {
                            recurrenceWeekdays = {
                              scheduled?.weekday ?? DateTime.now().weekday,
                            };
                          }
                        }),
                      ),
                    if (recurrenceKind != null) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: recurrenceInterval,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText:
                              recurrenceKind == RecurrenceKind.afterCompletion
                              ? tr('Days after completion', '完成后间隔天数')
                              : tr(
                                  'Repeat every (days, weeks, months, or years)',
                                  '重复间隔（每几天、几周、几月或几年）',
                                ),
                        ),
                      ),
                      if (recurrenceKind == RecurrenceKind.weekdays)
                        Wrap(
                          spacing: 4,
                          children: [
                            for (var weekday = 1; weekday <= 7; weekday++)
                              FilterChip(
                                label: Text(weekdayShortLabel(weekday)),
                                selected: recurrenceWeekdays.contains(weekday),
                                onSelected: (selected) => setState(() {
                                  if (selected) {
                                    recurrenceWeekdays.add(weekday);
                                  } else {
                                    recurrenceWeekdays.remove(weekday);
                                  }
                                }),
                              ),
                          ],
                        ),
                      const SizedBox(height: 8),
                      _dateRow(
                        tr('Repeat until', '重复截止至'),
                        recurrenceEnd,
                        _pickRecurrenceEnd,
                        () => setState(() => recurrenceEnd = null),
                      ),
                      TextField(
                        controller: recurrenceCount,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: tr(
                            'Stop after this many occurrences (optional)',
                            '重复指定次数后停止（可选）',
                          ),
                        ),
                      ),
                      if (recurrenceKind != RecurrenceKind.afterCompletion) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: progressiveSteps,
                          minLines: 2,
                          maxLines: 6,
                          decoration: InputDecoration(
                            labelText: tr(
                              'Recurring task plan (optional)',
                              '渐进计划（可选）',
                            ),
                            hintText: tr(
                              'One activity per line, in occurrence order',
                              '每行填写一项活动，按计划执行顺序排列',
                            ),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            tr(
                              'Repeat plan after final step',
                              '最后一步后从头循环计划',
                            ),
                          ),
                          value: repeatPlanAtEnd,
                          onChanged: (value) =>
                              setState(() => repeatPlanAtEnd = value),
                        ),
                      ],
                    ],
                  ] else if (widget.task!.recurrenceSeriesId != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      tr(
                        'Recurring occurrence • ${widget.task!.nominalDate}. Edits here affect this occurrence.',
                        '循环任务实例 • ${widget.task!.nominalDate}。此处的修改仅影响本次任务。',
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: _editSeries,
                        icon: const Icon(Icons.repeat),
                        label: Text(
                          tr('Edit recurring series', '编辑循环系列'),
                        ),
                      ),
                    ),
                    if (widget.task!.recurrenceKindName !=
                        RecurrenceKind.afterCompletion.name) ...[
                      _planStep(widget.task!),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (context) =>
                                ProgressivePlanDialog(task: widget.task!),
                          ),
                          icon: const Icon(Icons.library_books_outlined),
                          label: Text(
                            tr('Edit recurring task plan', '编辑渐进计划'),
                          ),
                        ),
                      ),
                    ],
                    if (widget.task!.recurrenceDisposition == 'skipped')
                      Text(tr('Skipped', '已跳过')),
                    if (widget.task!.recurrenceDisposition == 'skipped' &&
                        widget.task!.recurrenceKindName == 'afterCompletion')
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _resumeCompletionSeries,
                          icon: const Icon(Icons.restart_alt),
                          label: Text(
                            tr(
                              'Resume series on a chosen day',
                              '在指定日期恢复循环系列',
                            ),
                          ),
                        ),
                      ),
                    if (widget.task!.recurrenceRescheduled)
                      Text(
                        tr(
                          'Rescheduled from the nominal day',
                          '已从原定循环日期改期',
                        ),
                      ),
                    if (widget.task!.isOpen)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _skipOccurrence,
                          icon: const Icon(Icons.skip_next),
                          label: Text(
                            tr('Skip this occurrence', '跳过本次任务'),
                          ),
                        ),
                      ),
                  ],
                  const Divider(),
                  if (currentTask case final task?) ...[
                    TaskResourcesSection(
                      key: ValueKey('resources:${task.id}'),
                      taskId: task.id,
                      repository: controller.repository,
                    ),
                    const SizedBox(height: 16),
                    TaskCompositionSection(
                      task: task,
                      onAddSubtask:
                          ref
                              .watch(appControllerProvider)
                              .taskParents
                              .containsKey(task.id)
                          ? null
                          : () => _newSubtask(task),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (currentTask == null && widget.parentTaskId == null) ...[
                    const SizedBox(height: 16),
                    _draftCompositionSection(),
                  ],
                  const Divider(),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: TaskNotificationField(
                      value: notification,
                      onChanged: (value) =>
                          setState(() => notification = value),
                    ),
                  ),
                  ExpansionTile(
                    tilePadding: const EdgeInsets.symmetric(vertical: 4),
                    initiallyExpanded:
                        status != TaskStatus.notStarted || priority != 0,
                    title: Text(tr('Status and priority', '状态与优先级')),
                    subtitle: Text(
                      tr('Optional for a new task', '新建任务时可选填'),
                    ),
                    children: [
                      AnchoredSelectField<TaskStatus>(
                        key: ValueKey('status:$status:$recurrenceKind'),
                        initialValue: status,
                        decoration: InputDecoration(
                          labelText: tr('Status', '状态'),
                        ),
                        items: TaskStatus.values
                            .map(
                              (value) => DropdownMenuItem(
                                value: value,
                                child: Text(taskStatusLabel(value)),
                              ),
                            )
                            .toList(),
                        onChanged: widget.task == null && recurrenceKind != null
                            ? null
                            : (value) => setState(() => status = value!),
                      ),
                      const SizedBox(height: 12),
                      AnchoredSelectField<int>(
                        initialValue: priority,
                        decoration: InputDecoration(
                          labelText: tr('Priority', '优先级'),
                        ),
                        items: [
                          for (final p in [0, 1, 2, 3])
                            DropdownMenuItem(
                              value: p,
                              child: Text(priorityLabel(p)),
                            ),
                        ],
                        onChanged: (value) => setState(() => priority = value!),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ExpansionTile(
                    tilePadding: const EdgeInsets.symmetric(vertical: 4),
                    initiallyExpanded:
                        plannedDuration.text.isNotEmpty ||
                        remainingWork.text.isNotEmpty ||
                        schedulingLocked,
                    title: Text(
                      tr(
                        'Estimates and schedule protection',
                        '耗时预估与排期保护',
                      ),
                    ),
                    subtitle: Text(
                      tr('Optional planning details', '可选的规划详情'),
                    ),
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: plannedDuration,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: tr('Planned minutes', '预计分钟数'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: remainingWork,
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
                        subtitle: Text(
                          tr(
                            'Smart Reschedule will not move this task or its sessions.',
                            '智能重排不会移动此任务及其工作时段。',
                          ),
                        ),
                        value: schedulingLocked,
                        onChanged: (value) =>
                            setState(() => schedulingLocked = value),
                      ),
                    ],
                  ),
                  if (widget.task != null) ...[
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () {
                        final task = currentTask;
                        if (task == null) return;
                        showSaveTemplateDialog(
                          context,
                          sourceName: task.title,
                          save: (name) => ref
                              .read(appControllerProvider)
                              .saveTaskTemplate(task, name),
                        );
                      },
                      icon: const Icon(Icons.copy_all_outlined),
                      label: Text(
                        tr(
                          'Save task or routine template',
                          '保存为任务或循环模板',
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) =>
                            TimeTrackingDialog(taskId: widget.task!.id),
                      ),
                      icon: const Icon(Icons.timer_outlined),
                      label: Text(
                        tr('Actual work and timer', '实际工时与专注计时器'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ExpansionTile(
                      tilePadding: const EdgeInsets.symmetric(vertical: 4),
                      title: Text(tr('Prerequisites', '前置任务')),
                      subtitle: Text(
                        controller.unmetPrerequisites(widget.task!.id).isEmpty
                            ? tr('No unmet prerequisites', '无未完成的前置任务')
                            : tr(
                                'Blocked by ${controller.unmetPrerequisites(widget.task!.id).length} task(s)',
                                '受 ${controller.unmetPrerequisites(widget.task!.id).length} 项前置任务阻塞',
                              ),
                      ),
                      children: [
                        Text(
                          tr(
                            'A task can appear in any project. Sequence order is separate.',
                            '可选任意项目中的任务作为前置条件。前置依赖与任务序列相互独立。',
                          ),
                        ),
                        for (final candidate in controller.tasks.where(
                          (item) => item.id != widget.task!.id,
                        ))
                          CheckboxListTile(
                            dense: true,
                            title: Text(candidate.title),
                            subtitle: Text(
                              candidate.status == TaskStatus.completed
                                  ? tr('Completed', '已完成')
                                  : tr('Incomplete', '未完成'),
                            ),
                            value: prerequisiteIds.contains(candidate.id),
                            onChanged: (value) => setState(() {
                              if (value == true) {
                                prerequisiteIds.add(candidate.id);
                              } else {
                                prerequisiteIds.remove(candidate.id);
                              }
                            }),
                          ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: OutlinedButton(
                            onPressed: savingPrerequisites
                                ? null
                                : _savePrerequisites,
                            child: Text(
                              tr('Save prerequisites', '保存前置任务'),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr('Planned work sessions', '计划工作时段'),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          tooltip: tr('Add work session', '添加工作时段'),
                          onPressed: () => _editSession(),
                          icon: const Icon(Icons.add),
                        ),
                      ],
                    ),
                    for (final session in controller.sessions.where(
                      (item) => item.taskId == widget.task!.id,
                    ))
                      ListTile(
                        dense: true,
                        title: Text(
                          tr(
                            '${localDate(session.startsAt.toLocal())} · ${session.outcome.name}',
                            '${localDate(session.startsAt.toLocal())} · ${sessionOutcomeLabel(session.outcome)}',
                          ),
                        ),
                        subtitle: Text(
                          session.needsConfirmation
                              ? tr('Needs confirmation', '待确认结果')
                              : session.lateStart
                              ? tr('Late start', '延迟开始')
                              : tr('Tap to edit', '点击编辑'),
                        ),
                        onTap: () => _editSession(session),
                      ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          OnetakePressScale(
            child: FilledButton.icon(
              onPressed: saving ? null : _save,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: Text(
                saving
                    ? tr('Saving…', '正在保存…')
                    : widget.task == null
                    ? tr('Create task', '创建任务')
                    : tr('Save changes', '保存更改'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dateRow(
    String label,
    DateTime? date,
    VoidCallback pick,
    VoidCallback clear,
  ) {
    final ot = OnetakeTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: pick,
                  icon: const Icon(Icons.calendar_today_outlined, size: 16),
                  label: Text(
                    date == null ? tr('No date', '无日期') : localDate(date),
                    overflow: TextOverflow.ellipsis,
                    style: date == null
                        ? null
                        : ot.monoStyle.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: ot.ink,
                          ),
                  ),
                ),
              ),
              if (date != null)
                IconButton(
                  tooltip: tr('Clear $label', '清除$label'),
                  onPressed: clear,
                  icon: const Icon(Icons.close, size: 18),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
