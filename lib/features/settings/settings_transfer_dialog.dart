import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../l10n/app_locale.dart';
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
      if (mounted) setState(() => message = '$error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _preview(SettingsCategory category, AppController current) {
    final value = imported?.categories[category];
    if (value == null) return '';
    return switch (category) {
      SettingsCategory.widgets => tr(
        'Widget appearance, navigation order, layout and custom presets',
        '小组件外观、导航顺序、布局及自定义预设',
      ),
      SettingsCategory.appearance => tr(
        'Theme mode: ${value['mode'] ?? 'keep current'}; light and dark colors plus theme presets',
        '主题模式：${value['mode'] ?? '保持当前'}；包含浅色/深色配色及主题预设',
      ),
      SettingsCategory.hotkeys => () {
        final raw = value['presets'] as Map<String, dynamic>;
        final names = (raw['presets'] as Map).keys.whereType<String>().toList();
        final conflicts = names
            .where(current.hotkeys.presets.containsKey)
            .length;
        return tr(
          '${names.length} custom presets; $conflicts name conflicts with current presets; active: ${raw['active']}',
          '${names.length} 个自定义预设；与当前预设重名 $conflicts 个；当前启用：${presetDisplayLabel('${raw['active']}')}',
        );
      }(),
      SettingsCategory.calendar => tr(
        'Content: ${value['content']}; first weekday: ${value['firstWeekday']}; last view: ${value['lastMode'] ?? 'keep current'}',
        '显示内容：${value['content']}；每周起始日：${weekdayFullLabel(value['firstWeekday'] as int)}；上次视图：${value['lastMode'] ?? '保持当前'}',
      ),
      SettingsCategory.navigation => tr(
        'Sidebar order: ${(value['sidebarOrder'] as List).join(', ')}',
        '侧边栏顺序：${(value['sidebarOrder'] as List).join('、')}',
      ),
      SettingsCategory.taskDisplay => tr(
        'New task day: ${value['newTaskPlannedDay']}; completed visible: ${value['keepCompletedVisible']}; spelling: ${value['spellCheckEnabled']}; checklist text: ${value['compositionTextDisplay']}',
        '新任务默认日期：${value['newTaskPlannedDay']}；显示已完成：${value['keepCompletedVisible']}；拼写检查：${value['spellCheckEnabled']}；子任务文本：${value['compositionTextDisplay']}',
      ),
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
          () => message = tr(
            'Could not import settings: $error',
            '无法导入设置：$error',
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
          () => message = tr(
            'Could not export settings: $error',
            '无法导出设置：$error',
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
          () => message = tr(
            'Could not apply all settings: $error',
            '未能应用全部设置：$error',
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
