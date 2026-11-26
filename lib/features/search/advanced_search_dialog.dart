import 'package:life_manager/features/shared/anchored_select_field.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/models.dart';
import '../../domain/saved_views.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../shared/dialog_action_bar.dart';

class AdvancedSearchDialog extends ConsumerStatefulWidget {
  const AdvancedSearchDialog({
    super.key,
    this.savedView,
    this.creatingSavedView = false,
  });
  final SavedView? savedView;
  final bool creatingSavedView;

  @override
  ConsumerState<AdvancedSearchDialog> createState() =>
      _AdvancedSearchDialogState();
}

class _AdvancedSearchDialogState extends ConsumerState<AdvancedSearchDialog> {
  late final TextEditingController text = TextEditingController(
    text: widget.savedView?.filter.text ?? '',
  );
  late final TextEditingController name = TextEditingController(
    text: widget.savedView?.name ?? '',
  );
  late SavedViewSort sort =
      widget.savedView?.filter.sort ?? SavedViewSort.scheduled;
  late Set<TaskStatus> statuses = {...?widget.savedView?.filter.statuses};
  late String? categoryId = widget.savedView?.filter.categoryId;
  late String? projectId = widget.savedView?.filter.projectId;
  late int minimumPriority = widget.savedView?.filter.minimumPriority ?? 0;
  late ScheduledFilter scheduled =
      widget.savedView?.filter.scheduled ?? ScheduledFilter.any;
  late DeadlineFilter deadline =
      widget.savedView?.filter.deadline ?? DeadlineFilter.any;
  late bool recurringOnly = widget.savedView?.filter.recurringOnly ?? false;
  late bool blockedOnly = widget.savedView?.filter.blockedOnly ?? false;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    text.dispose();
    name.dispose();
    super.dispose();
  }

  TaskFilter get filter => TaskFilter(
    text: text.text,
    statuses: statuses,
    categoryId: categoryId,
    projectId: projectId,
    minimumPriority: minimumPriority,
    scheduled: scheduled,
    deadline: deadline,
    recurringOnly: recurringOnly,
    blockedOnly: blockedOnly,
    sort: sort,
  );

  Future<void> _save() async {
    var chosen = name.text.trim();
    if (!widget.creatingSavedView && widget.savedView == null) {
      final dialogName = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            widget.savedView == null
                ? tr('Save view', '保存视图')
                : tr('Update saved view', '更新已保存视图'),
          ),
          content: TextFormField(
            initialValue: chosen,
            autofocus: true,
            decoration: InputDecoration(labelText: tr('View name', '视图名称')),
            onChanged: (value) => chosen = value,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(tr('Cancel', '取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, chosen),
              child: Text(tr('Save view', '保存视图')),
            ),
          ],
        ),
      );
      if (dialogName == null || !mounted) return;
      chosen = dialogName.trim();
    }
    if (chosen.isEmpty) {
      setState(() => error = tr('Enter a view name.', '请输入视图名称。'));
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final controller = ref.read(appControllerProvider);
      if (widget.savedView case final previous?) {
        await controller.updateSavedView(previous, chosen, filter);
      } else {
        await controller.addSavedView(chosen, filter);
      }
      if (mounted) Navigator.pop(context);
    } catch (failure) {
      if (mounted) setState(() => error = failureMessage(failure, 'Could not save the search view.', '无法保存搜索视图。'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final matches = controller.searchTasks(filter);
    final projects = controller.projects.where(
      (item) => item.categoryId == categoryId,
    );
    final missingCategory =
        categoryId != null &&
        !controller.categories.any((item) => item.id == categoryId);
    final missingProject =
        projectId != null && !projects.any((item) => item.id == projectId);
    return Dialog(
      child: SizedBox(
        width: math.min(680, MediaQuery.sizeOf(context).width - 48),
        height: math.min(700, MediaQuery.sizeOf(context).height - 64),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.savedView == null
                          ? widget.creatingSavedView
                                ? tr('Create saved view', '新建已保存视图')
                                : tr('Advanced search', '高级搜索')
                          : tr(
                              'Edit ${widget.savedView!.name}',
                              '编辑“${widget.savedView!.name}”',
                            ),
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
              Expanded(
                child: ListView(
                  key: const ValueKey('advanced-search-form-list'),
                  padding: const EdgeInsets.fromLTRB(0, 8, 14, 12),
                  children: [
                    if (widget.creatingSavedView ||
                        widget.savedView != null) ...[
                      TextField(
                        controller: name,
                        autofocus: widget.creatingSavedView,
                        maxLength: 80,
                        decoration: InputDecoration(
                          labelText: tr('View name *', '视图名称 *'),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    TextField(
                      controller: text,
                      autofocus:
                          !widget.creatingSavedView && widget.savedView == null,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        labelText: tr(
                          'Words in title, notes, category, or project',
                          '标题、备注、分类或项目中的关键字',
                        ),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      tr(
                        'Status (none selected means any)',
                        '状态（不选表示不限）',
                      ),
                    ),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final status in TaskStatus.values)
                          FilterChip(
                            label: Text(taskStatusLabel(status)),
                            selected: statuses.contains(status),
                            onSelected: (selected) => setState(() {
                              if (selected) {
                                statuses.add(status);
                              } else {
                                statuses.remove(status);
                              }
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    AnchoredSelectField<String?>(
                      isExpanded: true,
                      key: ValueKey('search-category:$categoryId'),
                      initialValue: categoryId,
                      decoration: InputDecoration(
                        labelText: tr('Category', '分类'),
                      ),
                      items: [
                        DropdownMenuItem<String?>(
                          value: null,
                          child: Text(tr('Any category', '任意分类')),
                        ),
                        if (missingCategory)
                          DropdownMenuItem(
                            value: categoryId,
                            child: Text(tr('Deleted category', '已删除的分类')),
                          ),
                        for (final category in controller.categories)
                          DropdownMenuItem(
                            value: category.id,
                            child: Text(category.name),
                          ),
                      ],
                      onChanged: (value) => setState(() {
                        categoryId = value;
                        projectId = null;
                      }),
                    ),
                    if (categoryId != null) ...[
                      const SizedBox(height: 12),
                      AnchoredSelectField<String?>(
                        isExpanded: true,
                        key: ValueKey('search-project:$categoryId:$projectId'),
                        initialValue: projectId,
                        decoration: InputDecoration(
                          labelText: tr('Project', '项目'),
                        ),
                        items: [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text(tr('Any project', '任意项目')),
                          ),
                          if (missingProject)
                            DropdownMenuItem(
                              value: projectId,
                              child: Text(tr('Deleted project', '已删除的项目')),
                            ),
                          for (final project in projects)
                            DropdownMenuItem(
                              value: project.id,
                              child: Text(project.name),
                            ),
                        ],
                        onChanged: (value) => setState(() => projectId = value),
                      ),
                    ],
                    const SizedBox(height: 12),
                    AnchoredSelectField<int>(
                      isExpanded: true,
                      initialValue: minimumPriority,
                      decoration: InputDecoration(
                        labelText: tr('Minimum priority', '最低优先级'),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 0,
                          child: Text(tr('Any priority', '任意优先级')),
                        ),
                        DropdownMenuItem(
                          value: 1,
                          child: Text(tr('Low or higher', '低及以上')),
                        ),
                        DropdownMenuItem(
                          value: 2,
                          child: Text(tr('Medium or higher', '中及以上')),
                        ),
                        DropdownMenuItem(
                          value: 3,
                          child: Text(tr('High only', '仅高优先级')),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => minimumPriority = value!),
                    ),
                    const SizedBox(height: 12),
                    AnchoredSelectField<ScheduledFilter>(
                      isExpanded: true,
                      initialValue: scheduled,
                      decoration: InputDecoration(
                        labelText: tr('Planned day', '计划日期'),
                      ),
                      items: [
                        for (final value in ScheduledFilter.values)
                          DropdownMenuItem(
                            value: value,
                            child: Text(_plannedLabel(value)),
                          ),
                      ],
                      onChanged: (value) => setState(() => scheduled = value!),
                    ),
                    const SizedBox(height: 12),
                    AnchoredSelectField<DeadlineFilter>(
                      isExpanded: true,
                      initialValue: deadline,
                      decoration: InputDecoration(
                        labelText: tr('Deadline', '截止日期'),
                      ),
                      items: [
                        for (final value in DeadlineFilter.values)
                          DropdownMenuItem(
                            value: value,
                            child: Text(_deadlineLabel(value)),
                          ),
                      ],
                      onChanged: (value) => setState(() => deadline = value!),
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      title: Text(tr('Recurring tasks only', '仅循环任务')),
                      value: recurringOnly,
                      onChanged: (value) =>
                          setState(() => recurringOnly = value),
                    ),
                    SwitchListTile(
                      title: Text(
                        tr(
                          'Blocked by unfinished prerequisites',
                          '被未完成前置任务阻塞',
                        ),
                      ),
                      value: blockedOnly,
                      onChanged: (value) => setState(() => blockedOnly = value),
                    ),
                    const SizedBox(height: 12),
                    AnchoredSelectField<SavedViewSort>(
                      isExpanded: true,
                      initialValue: sort,
                      decoration: InputDecoration(
                        labelText: tr('Sort results by', '结果排序方式'),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: SavedViewSort.scheduled,
                          child: Text(tr('Scheduled day', '计划日期')),
                        ),
                        DropdownMenuItem(
                          value: SavedViewSort.priority,
                          child: Text(tr('Priority', '优先级')),
                        ),
                        DropdownMenuItem(
                          value: SavedViewSort.title,
                          child: Text(tr('Title', '标题')),
                        ),
                        DropdownMenuItem(
                          value: SavedViewSort.created,
                          child: Text(tr('Created', '创建时间')),
                        ),
                      ],
                      onChanged: (value) => setState(() => sort = value!),
                    ),
                    const Divider(),
                    for (final task in matches.take(50))
                      ListTile(
                        dense: true,
                        title: Text(task.title),
                        subtitle: Text(
                          '${taskStatusLabel(task.status)}${task.scheduledDate == null ? '' : ' · ${task.scheduledDate}'}',
                        ),
                        onTap: () {
                          controller.navigate(
                            task.isOpen
                                ? WorkspaceView.all
                                : WorkspaceView.completed,
                          );
                          controller.select(task.id);
                          Navigator.pop(context);
                        },
                      ),
                    if (matches.length > 50)
                      Text(
                        tr(
                          'Showing first 50 of ${matches.length}. Save the view to see all matches.',
                          '当前显示前 50 项（共 ${matches.length} 项）。保存为视图即可查看全部匹配任务。',
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  tr('${matches.length} matching tasks', '${matches.length} 项匹配任务'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              DialogActionBar(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(tr('Cancel', '取消')),
                  ),
                  FilledButton.icon(
                    onPressed: busy ? null : _save,
                    icon: const Icon(Icons.bookmark_add_outlined),
                    label: Text(
                      widget.creatingSavedView
                          ? tr('Create view', '创建视图')
                          : widget.savedView == null
                          ? tr('Save as view', '保存为视图')
                          : tr('Update view', '更新视图'),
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
}

String _plannedLabel(ScheduledFilter filter) => switch (filter) {
  ScheduledFilter.any => tr('Any planned day', '任意计划日期'),
  ScheduledFilter.today => tr('Today', '今天'),
  ScheduledFilter.nextSevenDays => tr('Next seven days', '未来 7 天'),
  ScheduledFilter.future => tr('After today', '今天之后'),
  ScheduledFilter.unscheduled => tr('Unscheduled', '未安排日期'),
};

String _deadlineLabel(DeadlineFilter filter) => switch (filter) {
  DeadlineFilter.any => tr('Any deadline', '任意截止日期'),
  DeadlineFilter.overdue => tr('Overdue', '已逾期'),
  DeadlineFilter.nextSevenDays => tr('Due in next seven days', '未来 7 天内截止'),
  DeadlineFilter.noDeadline => tr('No deadline', '无截止日期'),
};
