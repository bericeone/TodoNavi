import '../../domain/hotkeys.dart';
import 'package:life_manager/features/shared/anchored_select_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/task_view_preferences.dart';
import '../../domain/settings_history.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../shared/settings_history_scope.dart';

class TaskViewSettingsDialog extends ConsumerStatefulWidget {
  const TaskViewSettingsDialog({super.key});

  @override
  ConsumerState<TaskViewSettingsDialog> createState() =>
      _TaskViewSettingsDialogState();
}

class _TaskViewSettingsDialogState
    extends ConsumerState<TaskViewSettingsDialog> {
  final history = SettingsHistory<TaskViewPreferences>(
    equal: (a, b) =>
        a.newTaskPlannedDay == b.newTaskPlannedDay &&
        a.keepCompletedVisible == b.keepCompletedVisible &&
        a.spellCheckEnabled == b.spellCheckEnabled &&
        a.compositionTextDisplay == b.compositionTextDisplay,
  );
  bool busy = false;
  Future<void> save(TaskViewPreferences value, {bool record = true}) async {
    if (busy) return;
    busy = true;
    final controller = ref.read(appControllerProvider),
        before = ref.read(appControllerProvider).taskViewPreferences;
    try {
      await controller.setTaskViewPreferences(value);
      if (record) history.record(before, value);
      if (mounted) setState(() {});
    } catch (failure) {
      history.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(failure, 'Could not save setting.', '无法保存设置。'),
            ),
          ),
        );
      }
    } finally {
      busy = false;
    }
  }

  void travel(bool redo) {
    if (busy) return;
    final current = ref.read(appControllerProvider).taskViewPreferences;
    save(redo ? history.redo(current) : history.undo(current), record: false);
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final preferences = controller.taskViewPreferences;
    return SettingsHistoryScope(
      undo: () => travel(false),
      redo: () => travel(true),
      child: AlertDialog(
        title: Text(tr('Task display and defaults', '任务显示与默认值')),
        scrollable: true,
        content: SizedBox(
          width: 430,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnchoredSelectField<NewTaskPlannedDay>(
                initialValue: preferences.newTaskPlannedDay,
                decoration: InputDecoration(
                  labelText: tr('New task planned day', '新建任务默认计划日期'),
                ),
                items: [
                  DropdownMenuItem(
                    value: NewTaskPlannedDay.today,
                    child: Text(tr('Today', '今天')),
                  ),
                  DropdownMenuItem(
                    value: NewTaskPlannedDay.noDate,
                    child: Text(tr('No Date', '无日期')),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    save(preferences.copyWith(newTaskPlannedDay: value));
                  }
                },
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                title: Text(
                  tr('Keep completed tasks visible', '保持已完成任务可见'),
                ),
                subtitle: Text(
                  tr(
                    'Show them faded at the bottom of eligible lists.',
                    '在适用列表底部以淡化样式显示已完成任务。',
                  ),
                ),
                value: preferences.keepCompletedVisible,
                onChanged: (value) =>
                    save(preferences.copyWith(keepCompletedVisible: value)),
              ),
              SwitchListTile(
                title: Text(tr('Inline spelling', '行内拼写检查')),
                subtitle: Text(
                  tr(
                    'Underline likely misspellings using the local Windows English dictionary.',
                    '使用本地 Windows 英语词典为疑似拼写错误添加下划线。',
                  ),
                ),
                value: preferences.spellCheckEnabled,
                onChanged: (value) =>
                    save(preferences.copyWith(spellCheckEnabled: value)),
              ),
              const SizedBox(height: 12),
              AnchoredSelectField<CompositionTextDisplay>(
                key: ValueKey(preferences.compositionTextDisplay),
                initialValue: preferences.compositionTextDisplay,
                decoration: InputDecoration(
                  labelText: tr('Checklist and subtask text', '检查项与子任务文本显示'),
                ),
                items: [
                  DropdownMenuItem(
                    value: CompositionTextDisplay.full,
                    child: Text(tr('Show full text', '显示完整文本')),
                  ),
                  DropdownMenuItem(
                    value: CompositionTextDisplay.compact,
                    child: Text(
                      tr(
                        'Compact (two lines, expandable)',
                        '紧凑（最多两行，可展开）',
                      ),
                    ),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    save(preferences.copyWith(compositionTextDisplay: value));
                  }
                },
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: tr('Undo setting (${HotkeyBinding.modifierLabel}+Z)', '撤销设置 (${HotkeyBinding.modifierLabel}+Z)'),
            onPressed: history.canUndo ? () => travel(false) : null,
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: tr('Redo setting (${HotkeyBinding.modifierLabel}+Shift+Z)', '重做设置 (${HotkeyBinding.modifierLabel}+Shift+Z)'),
            onPressed: history.canRedo ? () => travel(true) : null,
            icon: const Icon(Icons.redo),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Done', '完成')),
          ),
        ],
      ),
    );
  }
}
