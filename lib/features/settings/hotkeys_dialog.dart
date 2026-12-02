import 'package:life_manager/features/shared/anchored_select_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/hotkeys.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../shared/settings_section.dart';
import '../shared/text_prompt_dialog.dart';

class HotkeysDialog extends ConsumerStatefulWidget {
  const HotkeysDialog({super.key});

  @override
  ConsumerState<HotkeysDialog> createState() => _HotkeysDialogState();
}

class _HotkeysDialogState extends ConsumerState<HotkeysDialog> {
  final captureFocus = FocusNode();
  String query = '';
  HotkeyAction? recording;
  HotkeyBinding? pending;
  String? warning;

  @override
  void dispose() {
    captureFocus.dispose();
    super.dispose();
  }

  void _error(Object failure) {
    if (!mounted) return;
    final message = switch (failure) {
      FormatException(message: 'Unsupported shortcut') =>
        tr('Unsupported shortcut.', '不支持此快捷键。'),
      FormatException(message: 'Shortcut already assigned') =>
        tr('Shortcut already assigned.', '此快捷键已被使用。'),
      FormatException(message: 'Choose a unique preset name') =>
        tr('Choose a unique preset name.', '请输入未被使用的预设名称。'),
      FormatException(message: 'Preset unavailable') =>
        tr('Preset unavailable.', '此预设已不可用。'),
      FormatException(message: 'Default preset cannot be renamed') =>
        tr('The default preset cannot be renamed.', '默认预设无法重命名。'),
      FormatException(message: 'Default preset cannot be deleted') =>
        tr('The default preset cannot be deleted.', '默认预设无法删除。'),
      _ => failureMessage(failure, 'Could not save the shortcut settings.', '无法保存快捷键设置。'),
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _update(HotkeyPreferences next) async {
    try {
      await ref.read(appControllerProvider).setHotkeys(next);
      if (mounted) {
        setState(() {
          recording = null;
          pending = null;
          warning = null;
        });
      }
    } catch (failure) {
      _error(failure);
    }
  }

  Future<String?> _nameDialog(String title, String initial) async {
    return showDialog<String>(
      context: context,
      builder: (_) => TextPromptDialog(
        title: title,
        initial: initial,
        label: tr('Preset name', '预设名称'),
        maxLength: 40,
        submitLabel: tr('Save', '保存'),
      ),
    );
  }

  KeyEventResult _capture(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    final binding = HotkeyBinding.fromKeyEvent(event);
    setState(() {
      pending = binding;
      warning = binding == null
          ? tr(
              'Use ${HotkeyBinding.modifierLabel} with a letter or digit. System and editing shortcuts are reserved.',
              '请使用 ${HotkeyBinding.modifierLabel} 加字母或数字。系统快捷键与文本编辑快捷键已被保留。',
            )
          : ref
                .read(appControllerProvider)
                .hotkeys
                .bindings
                .entries
                .any(
                  (entry) => entry.key != recording && entry.value == binding,
                )
          ? tr(
              '${binding.display} is already assigned.',
              '${binding.display} 已被其他操作占用。',
            )
          : null;
    });
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final hotkeys = controller.hotkeys;
    final actions = HotkeyAction.values
        .where(
          (action) => '${action.group} ${action.label}'.toLowerCase().contains(
            query.toLowerCase(),
          ),
        )
        .toList();
    return AlertDialog(
      title: Text(tr('Hotkeys', '快捷键')),
      content: SizedBox(
        width: 600,
        height: 560,
        child: Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) => Wrap(
                spacing: 4,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: constraints.maxWidth < 500
                        ? constraints.maxWidth
                        : constraints.maxWidth - 208,
                    child: AnchoredSelectField<String>(
                      key: ValueKey(hotkeys.activePreset),
                      initialValue: hotkeys.activePreset,
                      decoration: InputDecoration(
                        labelText: tr('Preset', '预设'),
                      ),
                      items: [
                        for (final name in hotkeys.presets.keys)
                          DropdownMenuItem(
                            value: name,
                            child: Text(
                              name == 'Default' ? presetDisplayLabel(name) : name,
                            ),
                          ),
                      ],
                      onChanged: (name) {
                        if (name != null) _update(hotkeys.select(name));
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Save as new preset', '另存为新预设'),
                    icon: const Icon(Icons.save_as_outlined),
                    onPressed: () async {
                      final name = await _nameDialog(
                        tr('Save shortcut preset', '保存快捷键预设'),
                        '',
                      );
                      if (name == null) return;
                      try {
                        await _update(hotkeys.saveAs(name));
                      } catch (failure) {
                        _error(failure);
                      }
                    },
                  ),
                  IconButton(
                    tooltip: tr('Duplicate preset', '复制预设'),
                    icon: const Icon(Icons.copy_outlined),
                    onPressed: () async {
                      final name = await _nameDialog(
                        tr('Duplicate preset', '复制预设'),
                        '',
                      );
                      if (name == null) return;
                      try {
                        await _update(hotkeys.saveAs(name));
                      } catch (failure) {
                        _error(failure);
                      }
                    },
                  ),
                  IconButton(
                    tooltip: tr('Rename preset', '重命名预设'),
                    icon: const Icon(Icons.drive_file_rename_outline),
                    onPressed: hotkeys.activePreset == 'Default'
                        ? null
                        : () async {
                            final name = await _nameDialog(
                              tr('Rename preset', '重命名预设'),
                              hotkeys.activePreset,
                            );
                            if (name == null) return;
                            try {
                              await _update(
                                hotkeys.rename(hotkeys.activePreset, name),
                              );
                            } catch (failure) {
                              _error(failure);
                            }
                          },
                  ),
                  IconButton(
                    tooltip: tr('Delete preset', '删除预设'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: hotkeys.activePreset == 'Default'
                        ? null
                        : () => _update(hotkeys.delete(hotkeys.activePreset)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                labelText: tr('Search shortcuts or groups', '搜索快捷键或分组'),
              ),
              onChanged: (value) => setState(() => query = value),
            ),
            if (recording != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Focus(
                  focusNode: captureFocus,
                  onKeyEvent: _capture,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          warning ??
                              tr(
                                'Press a new combination for ${recording!.label}: ${pending?.display ?? '${HotkeyBinding.modifierLabel}+…'}',
                                '请按下“${recording!.label}”的新组合键：${pending?.display ?? '${HotkeyBinding.modifierLabel}+…'}',
                              ),
                        ),
                      ),
                      FilledButton(
                        onPressed: pending == null || warning != null
                            ? null
                            : () {
                                try {
                                  _update(
                                    hotkeys.withBinding(recording!, pending!),
                                  );
                                } catch (failure) {
                                  _error(failure);
                                }
                              },
                        child: Text(tr('Save', '保存')),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  for (final action in actions)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            action.label,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          SettingsHelperText(action.group),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(hotkeys.bindings[action]!.display),
                              IconButton(
                                tooltip: tr(
                                  'Change ${action.label}',
                                  '修改 ${action.label}',
                                ),
                                icon: const Icon(Icons.keyboard_outlined),
                                onPressed: () {
                                  setState(() {
                                    recording = action;
                                    pending = null;
                                    warning = null;
                                  });
                                  WidgetsBinding.instance.addPostFrameCallback(
                                    (_) => captureFocus.requestFocus(),
                                  );
                                },
                              ),
                              IconButton(
                                tooltip: tr(
                                  'Reset ${action.label}',
                                  '重置 ${action.label}',
                                ),
                                icon: const Icon(Icons.restart_alt),
                                onPressed:
                                    hotkeys.bindings[action] ==
                                        HotkeyPreferences.defaults[action]
                                    ? null
                                    : () {
                                        try {
                                          _update(hotkeys.resetOne(action));
                                        } catch (failure) {
                                          _error(failure);
                                        }
                                      },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => _update(hotkeys.resetAll()),
          child: Text(tr('Reset all', '全部重置')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Done', '完成')),
        ),
      ],
    );
  }
}
