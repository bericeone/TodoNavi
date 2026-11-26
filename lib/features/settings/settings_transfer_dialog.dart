import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../l10n/app_locale.dart';
import '../../data/cloud/cloud_storage_provider.dart';
import '../../l10n/failure_message.dart';
import '../shared/sidebar_items.dart';
import 'settings_transfer.dart';
import 'windows_settings_file_dialog.dart';

class SettingsTransferDialog extends ConsumerStatefulWidget {
  const SettingsTransferDialog({
    super.key,
    this.chooseImport,
    this.chooseExport,
    this.initialTransfer,
    this.uploadSettings,
    this.cloudProgress,
  });

  final Future<File?> Function()? chooseImport;
  final Future<File?> Function()? chooseExport;
  final SettingsTransfer? initialTransfer;
  final Future<void> Function(String encoded)? uploadSettings;
  final ValueListenable<({String stage, double? fraction})>? cloudProgress;

  @override
  ConsumerState<SettingsTransferDialog> createState() =>
      _SettingsTransferDialogState();
}

class _SettingsTransferDialogState
    extends ConsumerState<SettingsTransferDialog> {
  SettingsTransfer? imported;
  Set<SettingsCategory> selected = SettingsCategory.values.toSet();
  String? message;
  bool busy = false;
  bool mergeHotkeys = false;

  @override
  void initState() {
    super.initState();
    imported = widget.initialTransfer;
    if (imported != null) selected = imported!.categories.keys.toSet();
  }

  Future<void> _upload() async {
    setState(() => busy = true);
    try {
      await widget.uploadSettings!(
        SettingsTransfer.fromController(ref.read(appControllerProvider))
            .encode(selected),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(
          () => message = switch (error) {
            CloudFailure() => tr(
              error.message,
              error.chineseMessage ?? '云备份操作未能完成，请重试。',
            ),
            _ => failureMessage(
              error,
              'Could not upload the settings backup.',
              '无法上传设置备份。',
            ),
          },
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _preview(SettingsCategory category, AppController current) {
    final value = imported?.categories[category];
    if (value == null) return '';
    final keepCurrent = tr('Keep current', '保持当前');
    String enabled(Object? value) =>
        value == true ? tr('On', '开启') : tr('Off', '关闭');
    return switch (category) {
      SettingsCategory.widgets => tr(
        'Widget appearance, navigation order, layout and custom presets',
        '小组件外观、导航顺序、布局及自定义预设',
      ),
      SettingsCategory.appearance => () {
        final mode = switch (value['mode']) {
          'system' => tr('System', '跟随系统'),
          'light' => tr('Light', '浅色'),
          'dark' => tr('Dark', '深色'),
          _ => keepCurrent,
        };
        return tr(
          'Theme mode: $mode · Light and dark colors plus theme presets',
          '主题模式：$mode · 包含浅色和深色配色及主题预设',
        );
      }(),
      SettingsCategory.hotkeys => () {
        final raw = value['presets'] as Map<String, dynamic>;
        final names = (raw['presets'] as Map).keys.whereType<String>().toList();
        final conflicts = names
            .where(current.hotkeys.presets.containsKey)
            .length;
        final active = raw['active'] as String;
        final label = active == 'Default' ? presetDisplayLabel(active) : active;
        return tr(
          '${names.length} custom presets · $conflicts name conflicts · Active: $label',
          '${names.length} 个自定义预设 · $conflicts 个重名 · 当前启用：$label',
        );
      }(),
      SettingsCategory.calendar => () {
        final content = switch (value['content']) {
          'eventsOnly' => tr('Events only', '仅日程事件'),
          'tasksOnly' => tr('Tasks only', '仅任务'),
          _ => tr('Tasks and events', '任务与日程事件'),
        };
        final firstDay = weekdayFullLabel(value['firstWeekday'] as int);
        final view = switch (value['lastMode']) {
          'day' => tr('Day', '日'),
          'week' => tr('Week', '周'),
          'month' => tr('Month', '月'),
          _ => keepCurrent,
        };
        return tr(
          'Content: $content · First weekday: $firstDay · Last view: $view',
          '显示内容：$content · 每周起始日：$firstDay · 上次视图：$view',
        );
      }(),
      SettingsCategory.navigation => () {
        final order = (value['sidebarOrder'] as List).cast<String>().map(
          (name) => sidebarName(WorkspaceView.values.byName(name)),
        );
        return tr(
          'Sidebar order: ${order.join(', ')}',
          '侧边栏顺序：${order.join('、')}',
        );
      }(),
      SettingsCategory.taskDisplay => () {
        final plannedDay = value['newTaskPlannedDay'] == 'today'
            ? tr('Today', '今天')
            : tr('No date', '无日期');
        final completed = enabled(value['keepCompletedVisible']);
        final spelling = enabled(value['spellCheckEnabled']);
        final composition = value['compositionTextDisplay'] == 'full'
            ? tr('Full', '完整显示')
            : tr('Compact', '紧凑显示');
        return tr(
          'New task day: $plannedDay · Show completed: $completed · Spelling: $spelling · Checklist text: $composition',
          '新任务默认日期：$plannedDay · 显示已完成：$completed · 拼写检查：$spelling · 子任务文本：$composition',
        );
      }(),
    };
  }

  Future<void> _import() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final file =
          await (widget.chooseImport ??
              const WindowsSettingsFileDialog().chooseImport)();
      if (file == null) return;
      final transfer = await SettingsTransfer.read(file);
      if (mounted) {
        setState(() {
          imported = transfer;
          selected = transfer.categories.keys.toSet();
          message = tr(
            'Review the categories below before applying them.',
            '请在下方核对要应用的设置分类。',
          );
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => message = failureMessage(
            error,
            'Could not import settings.',
            '无法导入设置。',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _export() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final file =
          await (widget.chooseExport ??
              const WindowsSettingsFileDialog().chooseExport)();
      if (file == null) return;
      await SettingsTransfer.fromController(ref.read(appControllerProvider))
          .exportTo(file, selected);
      if (mounted) {
        setState(
          () => message = tr(
            'Settings exported to ${file.path}',
            '设置已导出至 ${file.path}',
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => message = failureMessage(
            error,
            'Could not export settings.',
            '无法导出设置。',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _apply() async {
    final transfer = imported;
    if (transfer == null || selected.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Apply selected settings?', '应用所选设置？')),
        content: Text(
          tr(
            'These categories will update your personalization: ${selected.map((item) => item.label).join(', ')}. ${mergeHotkeys ? 'Hotkey presets will merge; matching names receive a number. ' : ''}Other selected categories replace their current values. Tasks and events are unaffected.',
            '以下分类将更新您的个性化设置：${selected.map((item) => item.label).join('、')}。${mergeHotkeys ? '快捷键预设将合并保留，重名项会自动添加序号。' : ''}其余所选分类将替换当前设置。任务与日程数据不受影响。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Apply settings', '应用设置')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await transfer.applyTo(
        ref.read(appControllerProvider),
        selected,
        mergeHotkeys: mergeHotkeys,
      );
      if (mounted) {
        setState(() {
          imported = null;
          message = tr('Selected settings applied.', '所选设置已应用。');
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => message = failureMessage(
            error,
            'Could not apply all settings.',
            '未能应用全部设置。',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(appControllerProvider);
    final available =
        imported?.categories.keys.toSet() ?? SettingsCategory.values.toSet();
    return AlertDialog(
      title: Text(
        widget.initialTransfer != null
            ? tr('Restore cloud settings', '恢复云端设置')
            : widget.uploadSettings != null
            ? tr('Back up settings to Google Drive', '备份设置到 Google Drive')
            : tr('Share settings', '分享与迁移设置'),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      buttonPadding: const EdgeInsets.symmetric(horizontal: 8),
      content: SizedBox(
        width: 540,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.65,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(
                    'Export a portable JSON file with your selected personalization. It does not contain database records, PINs, or local file paths.',
                    '将所选个性化设置导出为可迁移的 JSON 文件。其中不包含数据库记录、PIN 码或本地文件路径。',
                  ),
                ),
                const SizedBox(height: 12),
                for (final category in available)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(category.label),
                    subtitle: imported == null
                        ? null
                        : Text(_preview(category, current)),
                    value: selected.contains(category),
                    onChanged: busy
                        ? null
                        : (value) => setState(() {
                            if (value == true) {
                              selected.add(category);
                            } else {
                              selected.remove(category);
                            }
                          }),
                  ),
                if (imported != null)
                  Text(
                    tr(
                      'Imported file validated. Select the categories to replace, then apply.',
                      '导入文件已通过校验。请勾选要替换的分类，然后点击应用。',
                    ),
                  ),
                if (imported != null &&
                    selected.contains(SettingsCategory.hotkeys))
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Merge hotkey presets', '合并快捷键预设')),
                    subtitle: Text(
                      tr(
                        'Keep current presets and add imported copies. Matching names receive a number.',
                        '保留当前预设并追加导入的副本，重名预设会自动编号。',
                      ),
                    ),
                    value: mergeHotkeys,
                    onChanged: busy
                        ? null
                        : (value) => setState(() => mergeHotkeys = value),
                  ),
                if (message != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(message!),
                  ),
                if (busy && widget.cloudProgress != null)
                  ValueListenableBuilder(
                    valueListenable: widget.cloudProgress!,
                    builder: (context, value, _) => Column(
                      children: [
                        Text(value.stage),
                        LinearProgressIndicator(value: value.fraction),
                        if (value.fraction != null)
                          Text('${(value.fraction! * 100).round()}%'),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (widget.initialTransfer == null && widget.uploadSettings == null)
          TextButton(
            onPressed: busy ? null : _import,
            child: Text(tr('Import JSON', '导入 JSON')),
          ),
        if (widget.initialTransfer == null && widget.uploadSettings == null)
          TextButton(
            onPressed: busy || selected.isEmpty ? null : _export,
            child: Text(tr('Export JSON', '导出 JSON')),
          ),
        if (imported != null)
          FilledButton(
            onPressed: busy || selected.isEmpty ? null : _apply,
            child: Text(tr('Apply selected', '应用所选')),
          ),
        if (widget.uploadSettings != null)
          FilledButton(
            onPressed: busy || selected.isEmpty ? null : _upload,
            child: Text(tr('Back up selected settings', '备份所选设置')),
          ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: Text(tr('Close', '关闭')),
        ),
      ],
    );
  }
}
