import '../../domain/hotkeys.dart';
import '../shared/scroll_edge_fade.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:life_manager/features/shared/anchored_select_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../shared/color_picker_dialog.dart';
import '../shared/liquid_glass_menu.dart';
import '../shared/text_prompt_dialog.dart';

import '../../app/app_controller.dart';
import '../../domain/appearance.dart';
import '../../domain/settings_history.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../shared/settings_history_scope.dart';
import '../workspace/windows_resource_dialog.dart';

class ThemeDialog extends ConsumerStatefulWidget {
  const ThemeDialog({super.key});

  @override
  ConsumerState<ThemeDialog> createState() => _ThemeDialogState();
}

class _ThemeDialogState extends ConsumerState<ThemeDialog> {
  final history = SettingsHistory<ThemeCustomization>(
    equal: (a, b) => jsonEncode(a.toJson()) == jsonEncode(b.toJson()),
  );
  bool replaying = false;
  void travel(bool redo) {
    replaying = true;
    setState(() => draft = redo ? history.redo(draft) : history.undo(draft));
    replaying = false;
  }

  @override
  void setState(VoidCallback fn) {
    final before = draft;
    super.setState(() {
      fn();
      if (!replaying) history.record(before, draft);
    });
  }

  bool dark = false;
  late ThemeCustomization draft;
  String? message;

  @override
  void initState() {
    super.initState();
    draft = ref.read(appControllerProvider).customization;
  }

  ThemePalette get palette => dark ? draft.dark : draft.light;
  ThemePalette get defaults => dark ? ThemePalette.dark : ThemePalette.light;

  void update(ThemePalette value) => setState(() {
    draft = dark ? draft.copyWith(dark: value) : draft.copyWith(light: value);
    message = null;
  });

  Future<void> editColor(String key) async {
    final chosen = await showDialog<Color>(
      context: context,
      builder: (_) => ColorPickerDialog(
        title: _label(key),
        initialColor: palette[key],
        defaultColor: defaults[key],
      ),
    );
    if (chosen != null && mounted) update(palette.withColor(key, chosen));
  }

  Future<String?> askText(String title, {String initial = ''}) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => TextPromptDialog(title: title, initial: initial),
    );
    return result?.trim();
  }

  Future<void> savePreset() async {
    final name = await askText(tr('Save as preset', '保存为预设'));
    if (name == null || name.isEmpty) return;
    if (draft.presets.containsKey(name)) {
      setState(
        () => message = tr(
          'A preset with that name already exists.',
          '已存在同名预设。',
        ),
      );
      return;
    }
    setState(
      () => draft = draft.copyWith(presets: {...draft.presets, name: palette}),
    );
  }

  Future<void> transfer(bool import) async {
    final path = await askText(
      import
          ? tr('Import theme JSON path', '导入主题 JSON 文件路径')
          : tr('Export theme JSON path', '导出主题 JSON 文件路径'),
    );
    if (path == null || path.isEmpty) return;
    try {
      final file = File(path);
      if (import) {
        if (await file.length() > 65536) {
          throw UserFacingFormatException(tr('Theme file is too large', '主题文件过大'));
        }
        final value = ThemeCustomization.fromJson(
          jsonDecode(await file.readAsString()),
        );
        setState(() {
          draft = value;
          message = tr(
            'Theme imported. Save changes to apply it.',
            '主题已导入，保存更改后生效。',
          );
        });
      } else {
        if (await file.exists()) {
          throw UserFacingFormatException(tr('File already exists', '文件已存在'));
        }
        await file.writeAsString(
          const JsonEncoder.withIndent('  ').convert(draft.toJson()),
          flush: true,
        );
        setState(() => message = tr('Theme exported.', '主题已导出。'));
      }
    } catch (error) {
      setState(() => message = failureMessage(
        error,
        import ? 'Could not read the theme file.' : 'Could not export the theme.',
        import ? '无法读取主题文件。' : '无法导出主题。',
      ));
    }
  }

  static String _label(String key) => switch (key) {
    'background' => tr('Background', '背景色'),
    'surface' => tr('Surface', '卡片与表面色'),
    'accent' => tr('Accent', '强调色'),
    'primaryText' => tr('Primary Text', '主要文字'),
    'secondaryText' => tr('Secondary Text', '次要文字'),
    'border' => tr('Border', '边框色'),
    'success' => tr('Success', '成功状态色'),
    'warning' => tr('Warning', '警告状态色'),
    'error' => tr('Error', '错误状态色'),
    _ => key
        .replaceAllMapped(RegExp(r'([A-Z])'), (match) => ' ${match[0]}')
        .replaceFirstMapped(RegExp('^.'), (match) => match[0]!.toUpperCase()),
  };

  @override
  Widget build(BuildContext context) {
    final contrast = palette.contrast('primaryText', 'surface');
    return SettingsHistoryScope(
      undo: () => travel(false),
      redo: () => travel(true),
      child: AlertDialog(
        title: Text(tr('Customize Theme', '自定义主题')),
        content: SizedBox(
          width: 560,
          height: 560,
          child: Column(
            children: [
              LayoutBuilder(
                builder: (context, constraints) =>
                    constraints.maxWidth <
                        360 * MediaQuery.textScalerOf(context).scale(1)
                    ? AnchoredSelectField<bool>(
                        initialValue: dark,
                        decoration: InputDecoration(
                          labelText: tr('Palette', '配色模式'),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: false,
                            child: Text(tr('Light Mode', '浅色模式')),
                          ),
                          DropdownMenuItem(
                            value: true,
                            child: Text(tr('Dark Mode', '深色模式')),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) setState(() => dark = value);
                        },
                      )
                    : SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                            value: false,
                            label: Text(tr('Light Mode', '浅色模式')),
                          ),
                          ButtonSegment(
                            value: true,
                            label: Text(tr('Dark Mode', '深色模式')),
                          ),
                        ],
                        selected: {dark},
                        onSelectionChanged: (value) =>
                            setState(() => dark = value.first),
                      ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: FadingListView(
                  padding: const EdgeInsets.only(top: 8, right: 8, bottom: 16),
                  children: [
                    for (final key in ThemePalette.keys)
                      ListTile(
                        dense: true,
                        title: Text(_label(key)),
                        subtitle: Text(palette.toJson()[key]!),
                        trailing: CircleAvatar(
                          radius: 16,
                          backgroundColor: palette[key],
                        ),
                        onTap: () => editColor(key),
                      ),
                    const Divider(),
                    Container(
                      decoration: BoxDecoration(
                        color: palette['surface'],
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: palette['border']),
                      ),
                      child: ListTile(
                        title: Text(
                          tr('Preview task', '任务预览'),
                          style: TextStyle(
                            color: palette['primaryText'],
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          tr(
                            'Your colors update here before saving.',
                            '保存前可在此实时预览配色效果。',
                          ),
                          style: TextStyle(color: palette['secondaryText']),
                        ),
                        leading: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: palette['accent'],
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Icon(
                            Icons.check,
                            size: 15,
                            color:
                                (palette['accent'].computeLuminance() + 0.05) /
                                        0.05 >=
                                    1.05 /
                                        (palette['accent'].computeLuminance() +
                                            0.05)
                                ? Colors.black
                                : Colors.white,
                          ),
                        ),
                      ),
                    ),
                    if (contrast < 4.5)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          tr(
                            'Contrast warning: primary text on surface is ${contrast.toStringAsFixed(1)}:1; aim for at least 4.5:1.',
                            '对比度警告：表面上的主要文字对比度为 ${contrast.toStringAsFixed(1)}:1，建议至少达到 4.5:1。',
                          ),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (!dark) ...[
                          TextButton(
                            onPressed: () => update(ThemePalette.tabletop),
                            child: Text(tr('Tabletop (Default)', '暖案浅（默认）')),
                          ),
                          TextButton(
                            onPressed: () => update(ThemePalette.paper),
                            child: Text(tr('Paper', '静纸浅')),
                          ),
                          TextButton(
                            onPressed: () => update(ThemePalette.ember),
                            child: Text(tr('Ember', '暖笺浅')),
                          ),
                          TextButton(
                            onPressed: () => update(ThemePalette.ocean),
                            child: Text(tr('Ocean', '海洋浅')),
                          ),
                          TextButton(
                            onPressed: () => update(ThemePalette.classicLight),
                            child: Text(tr('Classic Lavender', '原版浅紫')),
                          ),
                        ] else ...[
                          TextButton(
                            onPressed: () => update(ThemePalette.tabletopDark),
                            child: Text(tr('Tabletop Dark (Default)', '暖案炭黑（默认）')),
                          ),
                          TextButton(
                            onPressed: () => update(ThemePalette.nightViolet),
                            child: Text(tr('Night Violet', '暮紫深')),
                          ),
                          TextButton(
                            onPressed: () => update(ThemePalette.dusk),
                            child: Text(tr('Slate Dusk', '石板暮色')),
                          ),
                          TextButton(
                            onPressed: () => update(ThemePalette.classicDark),
                            child: Text(tr('Classic Dark', '原版深紫')),
                          ),
                        ],
                        TextButton(
                          onPressed: () => update(defaults),
                          child: Text(tr('Reset this mode', '重置当前模式')),
                        ),
                        TextButton(
                          onPressed: () => setState(
                            () => draft = const ThemeCustomization(),
                          ),
                          child: Text(tr('Reset all themes', '重置全部主题')),
                        ),
                        TextButton(
                          onPressed: savePreset,
                          child: Text(tr('Save as preset', '保存为预设')),
                        ),
                      ],
                    ),
                    for (final entry in draft.presets.entries)
                      ListTile(
                        title: Text(entry.key),
                        onTap: () => update(entry.value),
                        trailing: LiquidGlassMenuButton<String>(
                          bareIcon: true,
                          iconButtonSize: 32,
                          preferRightAlign: true,
                          onSelected: (action) async {
                            if (action == 'delete') {
                              setState(() {
                                final next = {...draft.presets}
                                  ..remove(entry.key);
                                draft = draft.copyWith(presets: next);
                              });
                            } else if (action == 'rename' ||
                                action == 'duplicate') {
                              final name = await askText(
                                action == 'rename'
                                    ? tr('Rename preset', '重命名预设')
                                    : tr('Duplicate preset', '复制预设'),
                                initial: action == 'rename'
                                    ? entry.key
                                    : tr(
                                        '${entry.key} copy',
                                        '${entry.key} 副本',
                                      ),
                              );
                              if (name == null ||
                                  name.isEmpty ||
                                  draft.presets.containsKey(name)) {
                                return;
                              }
                              setState(() {
                                final next = {...draft.presets};
                                if (action == 'rename') next.remove(entry.key);
                                next[name] = entry.value;
                                draft = draft.copyWith(presets: next);
                              });
                            }
                          },
                          itemBuilder: (_) => [
                            LiquidGlassMenuItem(
                              value: 'duplicate',
                              icon: Icons.copy_outlined,
                              label: tr('Duplicate', '复制'),
                            ),
                            LiquidGlassMenuItem(
                              value: 'rename',
                              icon: Icons.drive_file_rename_outline,
                              label: tr('Rename', '重命名'),
                            ),
                            LiquidGlassMenuItem(
                              value: 'delete',
                              icon: Icons.delete_outline,
                              label: tr('Delete', '删除'),
                              danger: true,
                            ),
                          ],
                        ),
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => transfer(true),
                          child: Text(tr('Import JSON', '导入 JSON')),
                        ),
                        TextButton(
                          onPressed: () => transfer(false),
                          child: Text(tr('Export JSON', '导出 JSON')),
                        ),
                      ],
                    ),
                    if (message != null)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(message!),
                      ),
                    if (draft.author != null)
                      ListTile(
                        dense: true,
                        title: Text(
                          tr('Theme by ${draft.author}', '主题作者：${draft.author}'),
                        ),
                        trailing: draft.authorProfile == null
                            ? null
                            : const Icon(Icons.open_in_new),
                        onTap: draft.authorProfile == null
                            ? null
                            : () async {
                                try {
                                  await const WindowsResourceDialog().open(
                                    draft.authorProfile.toString(),
                                  );
                                } catch (error) {
                                  setState(
                                    () => message = failureMessage(
                                      error,
                                      'Could not open profile.',
                                      '无法打开作者主页。',
                                    ),
                                  );
                                }
                              },
                      ),
                    const Divider(),
                    SwitchListTile(
                      title: Text(
                        tr('Compact task and control spacing', '紧凑任务与控件间距'),
                      ),
                      value: draft.compact,
                      onChanged: (value) => setState(
                        () => draft = draft.copyWith(compact: value),
                      ),
                    ),
                    ListTile(
                      title: Text(
                        tr(
                          'Text scale · ${(draft.textScale * 100).round()}%',
                          '文字缩放 · ${(draft.textScale * 100).round()}%',
                        ),
                      ),
                      subtitle: Slider(
                        onChangeStart: (_) => history.begin(draft),
                        onChangeEnd: (_) => setState(() => history.end(draft)),
                        value: draft.textScale,
                        min: 0.85,
                        max: 1.5,
                        divisions: 13,
                        onChanged: (value) => setState(
                          () => draft = draft.copyWith(textScale: value),
                        ),
                      ),
                    ),
                    ListTile(
                      title: Text(
                        tr(
                          'Sidebar width · ${draft.sidebarWidth}px',
                          '侧边栏宽度 · ${draft.sidebarWidth}px',
                        ),
                      ),
                      subtitle: Slider(
                        onChangeStart: (_) => history.begin(draft),
                        onChangeEnd: (_) => setState(() => history.end(draft)),
                        value: draft.sidebarWidth.toDouble(),
                        min: 190,
                        max: 330,
                        divisions: 14,
                        onChanged: (value) => setState(
                          () => draft = draft.copyWith(
                            sidebarWidth: value.round(),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: AnchoredSelectField<String>(
                        decoration: InputDecoration(
                          labelText: tr('Opening screen', '启动默认页面'),
                        ),
                        key: ValueKey(draft.openingScreen),
                        initialValue: draft.openingScreen,
                        items: [
                          DropdownMenuItem(
                            value: 'today',
                            child: Text(tr('Today', '今天')),
                          ),
                          DropdownMenuItem(
                            value: 'inbox',
                            child: Text(tr('Inbox', '收集箱')),
                          ),
                          DropdownMenuItem(
                            value: 'calendar',
                            child: Text(tr('Calendar', '日历')),
                          ),
                          DropdownMenuItem(
                            value: 'habits',
                            child: Text(tr('Habits', '习惯')),
                          ),
                          DropdownMenuItem(
                            value: 'goals',
                            child: Text(tr('Goals', '目标')),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(
                              () =>
                                  draft = draft.copyWith(openingScreen: value),
                            );
                          }
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: AnchoredSelectField<String>(
                        decoration: InputDecoration(
                          labelText: tr('Default calendar view', '默认日历视图'),
                        ),
                        key: ValueKey(draft.calendarDefaultView),
                        initialValue: draft.calendarDefaultView,
                        items: [
                          DropdownMenuItem(
                            value: 'day',
                            child: Text(tr('Day', '日')),
                          ),
                          DropdownMenuItem(
                            value: 'week',
                            child: Text(tr('Week', '周')),
                          ),
                          DropdownMenuItem(
                            value: 'month',
                            child: Text(tr('Month', '月')),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(
                              () => draft = draft.copyWith(
                                calendarDefaultView: value,
                              ),
                            );
                          }
                        },
                      ),
                    ),
                    SwitchListTile(
                      title: Text(tr('Reduce motion', '减少动态效果')),
                      subtitle: Text(
                        tr('Use fewer interface animations', '减少界面过渡动画'),
                      ),
                      value: draft.reducedMotion,
                      onChanged: (value) => setState(
                        () => draft = draft.copyWith(reducedMotion: value),
                      ),
                    ),
                    ListTile(
                      title: Text(tr('Widget appearance', '小组件外观')),
                      subtitle: Text(
                        tr(
                          'Configure each widget’s surfaces, opacity and borders in Settings > Widget.',
                          '请在“设置 > 桌面小组件”中分别配置各小组件的表面颜色、透明度与边框。',
                        ),
                      ),
                    ),
                  ],
                ),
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
            child: Text(tr('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () async {
              try {
                await ref.read(appControllerProvider).saveCustomization(draft);
                if (context.mounted) Navigator.pop(context);
              } catch (error) {
                setState(
                  () => message = failureMessage(
                    error,
                    'Could not save theme.',
                    '无法保存主题。',
                  ),
                );
              }
            },
            child: Text(tr('Save changes', '保存更改')),
          ),
        ],
      ),
    );
  }
}
