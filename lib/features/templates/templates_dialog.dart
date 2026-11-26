import 'package:life_manager/features/shared/anchored_select_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/models.dart';
import '../../domain/recurrence.dart';
import '../../domain/templates.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';

Future<void> showSaveTemplateDialog(
  BuildContext context, {
  required String sourceName,
  required Future<void> Function(String name) save,
}) async {
  var name = sourceName;
  var busy = false;
  String? error;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: Text(tr('Save reusable template', '保存可复用模板')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(
                'Copies the current definition. Completion, work history, planned sessions, and external project links are not included.',
                '将复制当前任务或项目定义。完成状态、工作记录、计划工作时段及跨项目关联不会包含在内。',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: sourceName,
              decoration: InputDecoration(
                labelText: tr('Template name', '模板名称'),
              ),
              onChanged: (value) => name = value,
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(
                  color: Theme.of(dialogContext).colorScheme.error,
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(dialogContext),
            child: Text(tr('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setDialogState(() {
                      busy = true;
                      error = null;
                    });
                    try {
                      await save(name);
                      if (dialogContext.mounted) {
                        Navigator.pop(dialogContext);
                      }
                    } catch (failure) {
                      if (dialogContext.mounted) {
                        setDialogState(() => error = failureMessage(failure, 'Could not remove the template.', '无法删除模板。'));
                      }
                    } finally {
                      if (dialogContext.mounted) {
                        setDialogState(() => busy = false);
                      }
                    }
                  },
            child: Text(tr('Save template', '保存模板')),
          ),
        ],
      ),
    ),
  );
}

class TemplatesDialog extends ConsumerStatefulWidget {
  const TemplatesDialog({super.key});

  @override
  ConsumerState<TemplatesDialog> createState() => _TemplatesDialogState();
}

class _TemplatesDialogState extends ConsumerState<TemplatesDialog> {
  String? error;

  Future<void> _remove(LifeTemplate template) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Delete template?', '删除模板？')),
        content: Text(
          tr(
            'Delete “${template.name}”? Existing tasks and projects remain.',
            '删除模板“${template.name}”？已创建的任务和项目不受影响。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr('Delete template', '删除模板')),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    try {
      await ref.read(appControllerProvider).deleteTemplate(template);
    } catch (failure) {
      if (mounted) setState(() => error = failureMessage(failure, 'Could not load templates.', '无法加载模板。'));
    }
  }

  Future<void> _apply(LifeTemplate template) async {
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => _ApplyTemplateDialog(template: template),
    );
    if (created == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final templates = ref.watch(appControllerProvider).templates;
    return Dialog(
      child: SizedBox(
        width: 530,
        height: 520,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('Templates', '模板'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Close templates', '关闭模板窗口'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(
                tr(
                  'Save a task from its details or a project from its menu. Apply a template here.',
                  '可在任务详情中将任务保存为模板，或在项目菜单中将项目保存为模板，并在此处应用模板。',
                ),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 12),
              Expanded(
                child: templates.isEmpty
                    ? Center(
                        child: Text(
                          tr('No templates saved yet.', '暂无已保存的模板。'),
                        ),
                      )
                    : ListView(
                        children: [
                          for (final template in templates)
                            ListTile(
                              title: Text(template.name),
                              subtitle: Text(template.summary),
                              onTap: () => _apply(template),
                              trailing: IconButton(
                                tooltip: tr(
                                  'Delete ${template.name}',
                                  '删除 ${template.name}',
                                ),
                                onPressed: () => _remove(template),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ApplyTemplateDialog extends ConsumerStatefulWidget {
  const _ApplyTemplateDialog({required this.template});
  final LifeTemplate template;

  @override
  ConsumerState<_ApplyTemplateDialog> createState() =>
      _ApplyTemplateDialogState();
}

class _ApplyTemplateDialogState extends ConsumerState<_ApplyTemplateDialog> {
  DateTime day = DateTime.now();
  String? categoryId;
  String? projectId;
  late String projectName = widget.template.kind == TemplateKind.project
      ? widget.template.payload['project_name'] as String
      : '';
  bool busy = false;
  String? error;

  Future<void> _pickDay() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: day,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected != null && mounted) setState(() => day = selected);
  }

  Future<void> _create() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(appControllerProvider)
          .instantiateTemplate(
            widget.template,
            anchorDay: localDate(day),
            categoryId: categoryId,
            projectId: widget.template.kind == TemplateKind.project
                ? null
                : projectId,
            projectName: projectName,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (failure) {
      if (mounted) setState(() => error = failureMessage(failure, 'Could not create the template.', '无法创建模板。'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final template = widget.template;
    final projects = controller.projects.where(
      (item) => item.categoryId == categoryId,
    );
    final recipes = template.kind == TemplateKind.project
        ? [
            for (final raw in template.payload['tasks'] as List)
              (raw as Map).cast<String, dynamic>(),
          ]
        : [(template.payload['task'] as Map).cast<String, dynamic>()];
    final linkCount = template.kind == TemplateKind.project
        ? (template.payload['dependencies'] as List).length
        : 0;
    final externalLinks = template.kind == TemplateKind.project
        ? (template.payload['external_link_count'] as int? ?? 0)
        : 0;
    return AlertDialog(
      title: Text(tr('Apply ${template.name}', '应用模板：${template.name}')),
      content: SizedBox(
        width: 450,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  'New IDs are created. Completion, actual work, planned sessions, and history are not copied. Date offsets are relative to the selected anchor; undated tasks stay undated.',
                  '将创建全新的项目或任务，不会复制完成状态、实际工时、计划工作时段及历史记录。日期偏移相对于所选基准日期计算；原本无日期的任务仍保持无日期。',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: busy ? null : _pickDay,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(
                  tr(
                    'Date anchor: ${localDate(day)}',
                    '基准日期：${localDate(day)}',
                  ),
                ),
              ),
              if (template.kind == TemplateKind.routine)
                Text(
                  tr(
                    'For a selected-weekday routine, choose one of its scheduled weekdays.',
                    '对于按指定星期循环的模板，请选择其中一个对应的星期作为基准日期。',
                  ),
                ),
              if (externalLinks > 0)
                Text(
                  tr(
                    '$externalLinks prerequisite links to tasks outside the source project will not be copied.',
                    '有 $externalLinks 个指向原项目外部任务的前置关联将不会被复制。',
                  ),
                ),
              const SizedBox(height: 12),
              AnchoredSelectField<String?>(
                isExpanded: true,
                key: ValueKey('template-category:$categoryId'),
                initialValue: categoryId,
                decoration: InputDecoration(
                  labelText: template.kind == TemplateKind.project
                      ? tr('Category *', '分类 *')
                      : tr('Category (optional)', '分类（可选）'),
                ),
                items: [
                  if (template.kind != TemplateKind.project)
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(tr('Inbox', '收件箱')),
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
              if (template.kind == TemplateKind.project) ...[
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: projectName,
                  decoration: InputDecoration(
                    labelText: tr('New project name *', '新项目名称 *'),
                  ),
                  onChanged: (value) => projectName = value,
                ),
              ] else if (categoryId != null) ...[
                const SizedBox(height: 12),
                AnchoredSelectField<String?>(
                  isExpanded: true,
                  key: ValueKey('template-project:$categoryId:$projectId'),
                  initialValue: projectId,
                  decoration: InputDecoration(
                    labelText: tr('Project (optional)', '项目（可选）'),
                  ),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(tr('No project', '无项目')),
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
              Text(
                tr(
                  'Creates ${recipes.length} ${recipes.length == 1 ? 'task' : 'tasks'}${linkCount == 0 ? '' : ' with $linkCount internal dependencies'}:',
                  '将创建 ${recipes.length} 项任务${linkCount == 0 ? '' : '（含 $linkCount 项内部前置依赖）'}：',
                ),
              ),
              for (final recipe in recipes.take(12))
                Text(
                  '• ${recipe['title']} '
                  '${recipe['scheduled_offset'] == null ? '' : tr('· plan ${RecurrenceRule.shiftDate(localDate(day), recipe['scheduled_offset'] as int)}', '· 计划 ${RecurrenceRule.shiftDate(localDate(day), recipe['scheduled_offset'] as int)}')}'
                  '${recipe['deadline_offset'] == null ? '' : tr(' · due ${RecurrenceRule.shiftDate(localDate(day), recipe['deadline_offset'] as int)}', ' · 截止 ${RecurrenceRule.shiftDate(localDate(day), recipe['deadline_offset'] as int)}')}',
                ),
              if (recipes.length > 12)
                Text(
                  tr(
                    '…and ${recipes.length - 12} more',
                    '……以及另外 ${recipes.length - 12} 项',
                  ),
                ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: Text(tr('Cancel', '取消')),
        ),
        FilledButton(
          onPressed:
              busy ||
                  (template.kind == TemplateKind.project && categoryId == null)
              ? null
              : _create,
          child: Text(
            busy
                ? tr('Creating…', '正在创建…')
                : tr('Create from template', '从模板创建'),
          ),
        ),
      ],
    );
  }
}
