import '../../domain/hotkeys.dart';
import '../shared/scroll_edge_fade.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../data/app_database.dart';
import '../../data/widget_configuration_store.dart';
import '../../domain/widget_configuration.dart';
import '../../domain/widget_presets.dart';
import '../../domain/settings_history.dart';
import '../../l10n/app_locale.dart';
import '../shared/settings_history_scope.dart';
import '../shared/text_prompt_dialog.dart';
import '../shared/anchored_select_field.dart';
import '../widget/native_widget_service.dart';
import '../widget/widget_edit_session.dart';
import '../shared/settings_section.dart';
import '../shared/color_picker_dialog.dart';
import '../shared/liquid_glass_menu.dart';

class WidgetSettingsController extends ChangeNotifier {
  DesktopWidgetKind? kind;
  int revision = 0;
  void open(DesktopWidgetKind value) {
    kind = value;
    revision++;
    notifyListeners();
  }
}

class WidgetSettingsPage extends StatefulWidget {
  const WidgetSettingsPage({
    super.key,
    required this.service,
    this.initialKind,
    this.store,
    this.requestRevision = 0,
  });
  final NativeWidgetService service;
  final DesktopWidgetKind? initialKind;
  final WidgetConfigurationStore? store;
  final int requestRevision;
  @override
  State<WidgetSettingsPage> createState() => _WidgetSettingsPageState();
}

class _WidgetSettingsPageState extends State<WidgetSettingsPage> {
  WidgetConfigurationStore? store;
  final configs = <DesktopWidgetKind, WidgetConfiguration>{};
  String? error;
  bool busy = false;
  DialogRoute<WidgetEditorResult>? editorRoute;
  GlobalKey<_WidgetConfigurationEditorState>? editorKey;
  DesktopWidgetKind? editingKind;
  int openingRevision = 0;

  @override
  void didUpdateWidget(covariant WidgetSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.requestRevision != widget.requestRevision &&
        widget.initialKind != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && configs[widget.initialKind] != null) {
          _edit(widget.initialKind!);
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      store =
          widget.store ??
          WidgetConfigurationStore((await AppDatabase.defaultFile()).parent);
      for (final kind in DesktopWidgetKind.values) {
        configs[kind] = await store!.load(kind);
      }
      if (!mounted) return;
      setState(() {});
      if (widget.initialKind != null && defaultTargetPlatform != TargetPlatform.macOS) {
        await _edit(widget.initialKind!);
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> _edit(DesktopWidgetKind kind) async {
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      await widget.service.setWidgetVisible(kind, true);
      return;
    }
    final navigator = Navigator.of(context, rootNavigator: true);
    if (editorRoute?.isActive == true) {
      if (editingKind == kind) return;
      if (await editorKey?.currentState?.requestClose() != true) return;
    }
    if (!mounted) return;
    final request = ++openingRevision;
    try {
      final initial = await store!.load(kind);
      if (!mounted || request != openingRevision) return;
      final key = GlobalKey<_WidgetConfigurationEditorState>();
      final route = DialogRoute<WidgetEditorResult>(
        context: context,
        barrierDismissible: false,
        builder: (_) => WidgetConfigurationEditor(
          key: key,
          kind: kind,
          initial: initial,
          service: widget.service,
          store: store,
          onApply: (draft, baseline, all) => _save(kind, draft, baseline, all),
        ),
      );
      editorRoute = route;
      editorKey = key;
      editingKind = kind;
      await navigator.push(route);
      if (identical(editorRoute, route)) {
        editorRoute = null;
        editorKey = null;
        editingKind = null;
      }
      if (mounted) {
        for (final k in DesktopWidgetKind.values) {
          configs[k] = await store!.load(k);
        }
        if (mounted) setState(() {});
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = tr(
            'Could not open widget settings: $e',
            '无法打开小组件设置：$e',
          ),
        );
      }
    }
  }

  Future<WidgetConfiguration> _save(
    DesktopWidgetKind kind,
    WidgetConfiguration draft,
    WidgetConfiguration baseline,
    bool all,
  ) async {
    final other = kind == DesktopWidgetKind.tasks
        ? DesktopWidgetKind.calendar
        : DesktopWidgetKind.tasks;
    final previous = await store!.load(kind);
    final otherCurrent = await store!.load(other);
    final next = WidgetEditSession.merge(baseline, draft, previous);
    await store!.save(kind, next);
    if (all) {
      try {
        await store!.save(other, otherCurrent.withSharedAppearance(next));
      } catch (_) {
        await store!.save(kind, previous);
        rethrow;
      }
    }
    configs[kind] = next;
    configs[other] = all
        ? otherCurrent.withSharedAppearance(next)
        : otherCurrent;
    if (mounted) setState(() => error = null);
    if (widget.service.isAvailable) {
      try {
        await widget.service.reloadConfiguration();
      } catch (e) {
        if (mounted) {
          setState(
            () => error = tr(
              'Settings saved. Companion refresh failed: $e',
              '设置已保存，但小组件伴侣刷新失败：$e',
            ),
          );
        }
      }
    }
    return next;
  }

  Future<void> _visibility(DesktopWidgetKind kind, bool value) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final next = (await store!.load(kind)).copyWith(enabled: value);
      await store!.save(kind, next);
      configs[kind] = next;
      if (widget.service.isAvailable) {
        await widget.service.setWidgetVisible(kind, value);
      }
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!widget.service.isAvailable)
        Text(
          tr(
            'The Windows widget companion is unavailable in this build. Settings can still be edited.',
            '当前版本中 Windows 小组件伴侣程序不可用，但仍可编辑小组件设置。',
          ),
        ),
      if (error != null)
        Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      for (final kind in DesktopWidgetKind.values) ...[
        const SizedBox(height: 12),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            kind == DesktopWidgetKind.tasks
                ? Icons.checklist
                : Icons.calendar_month_outlined,
          ),
          title: Text(
            kind == DesktopWidgetKind.tasks
                ? tr('Tasks Widget', '任务小组件')
                : tr('Calendar Widget', '日历小组件'),
          ),
          subtitle: Text(
            configs[kind]?.enabled == true
                ? tr(
                    'Enabled · restored with the companion',
                    '已启用 · 随伴侣进程自动恢复',
                  )
                : tr('Disabled', '已禁用'),
          ),
          trailing: Switch(
            value: configs[kind]?.enabled ?? false,
            onChanged:
                busy || configs[kind] == null || !widget.service.isAvailable
                ? null
                : (v) => _visibility(kind, v),
          ),
        ),
        if (defaultTargetPlatform != TargetPlatform.macOS) Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: busy || configs[kind] == null ? null : () => _edit(kind),
            child: Text(
              kind == DesktopWidgetKind.tasks
                  ? tr('Configure tasks widget', '配置任务小组件')
                  : tr('Configure calendar widget', '配置日历小组件'),
            ),
          ),
        ),
      ],
      if (defaultTargetPlatform == TargetPlatform.macOS)
        SettingsHelperText(tr(
          'Use the TodoNavi menu bar icon to pin windows, lock their position, change opacity, or recover hidden windows. Closing the main window keeps widgets running; Quit TodoNavi exits all windows.',
          '点击菜单栏 TodoNavi 图标可置顶、锁定位置、调整透明度或找回隐藏窗口。关闭主窗口后小窗继续运行；选择“退出 TodoNavi”才会退出全部窗口。',
        )),
      const SizedBox(height: 16),
      SettingsHelperText(
        tr(
          'Both widgets share one companion process. Each keeps its own size, position and visibility. Use the menu bar on macOS or right-click a Windows widget to manage them.',
          '两个小组件共用应用进程，并各自保留独立的大小、位置与可见性。Mac 请使用菜单栏入口管理，Windows 可右键点击小组件。',
        ),
      ),
      FutureBuilder<WidgetControlState>(
        future: widget.service.readSettings(),
        builder: (context, snapshot) => SwitchListTile(
          title: Text(
            tr('Launch widgets at sign-in', '登录时启动小组件'),
          ),
          value: snapshot.data?.launchAtSignIn ?? true,
          onChanged: widget.service.isAvailable
              ? (v) async {
                  try {
                    await widget.service.setLaunchAtSignIn(v);
                    if (mounted) setState(() {});
                  } catch (e) {
                    if (mounted) setState(() => error = '$e');
                  }
                }
              : null,
        ),
      ),
    ],
  );
}

class WidgetEditorResult {
  const WidgetEditorResult(this.configuration, this.allWidgets);
  final WidgetConfiguration configuration;
  final bool allWidgets;
}

class WidgetConfigurationEditor extends StatefulWidget {
  const WidgetConfigurationEditor({
    super.key,
    required this.kind,
    required this.initial,
    this.service,
    this.store,
    this.onApply,
  });
  final DesktopWidgetKind kind;
  final WidgetConfiguration initial;
  final NativeWidgetService? service;
  final WidgetConfigurationStore? store;
  final Future<WidgetConfiguration> Function(
    WidgetConfiguration draft,
    WidgetConfiguration baseline,
    bool all,
  )?
  onApply;
  @override
  State<WidgetConfigurationEditor> createState() =>
      _WidgetConfigurationEditorState();
}

class _WidgetConfigurationEditorState extends State<WidgetConfigurationEditor> {
  late final session = WidgetEditSession(widget.initial);
  WidgetConfiguration get draft => session.draft;
  WidgetPresets presets = WidgetPresets(), committedPresets = WidgetPresets();
  bool presetsLoaded = false;
  final history = SettingsHistory<(WidgetConfiguration, WidgetPresets)>(
    equal: (a, b) =>
        WidgetEditSession.equivalent(a.$1.toJson(), b.$1.toJson()) &&
        WidgetEditSession.equivalent(a.$2.toJson(), b.$2.toJson()),
  );
  (WidgetConfiguration, WidgetPresets) get snapshot => (draft, presets);
  Future<void> loadPresets() async {
    try {
      final loaded =
          await widget.store?.loadPresets(widget.kind) ?? WidgetPresets();
      if (mounted) {
        setState(() {
          presets = committedPresets = loaded;
          presetsLoaded = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => feedback = tr('Could not load presets: $e', '无法加载预设：$e'),
        );
      }
    }
  }

  void travel(bool redo) {
    if (saving || closing) return;
    final value = redo ? history.redo(snapshot) : history.undo(snapshot);
    setState(() {
      session.draft = value.$1;
      presets = value.$2;
    });
    unawaited(_preview());
  }

  Future<void> namePreset({String? source, bool rename = false}) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => TextPromptDialog(
        title: rename
            ? tr('Rename preset', '重命名预设')
            : tr('Save as preset', '保存为预设'),
        initial: rename ? source! : '',
      ),
    );
    if (name == null || !mounted) return;
    try {
      var next = presets;
      final config = source == null
          ? draft
          : {...WidgetPresets.builtIn(widget.kind), ...presets.custom}[source]!;
      if (rename) next = next.remove(source!);
      next = next.put(name, config, widget.kind);
      change(draft.copyWith(presetName: name), library: next);
    } catch (e) {
      setState(() => feedback = '$e');
    }
  }

  Widget presetControls() {
    if (!presetsLoaded) {
      return SettingsHelperText(
        tr(
          'Preset library is loading or unavailable. Existing presets will be preserved.',
          '预设库正在加载或暂不可用，现有预设将被保留。',
        ),
      );
    }
    final options = {...WidgetPresets.builtIn(widget.kind), ...presets.custom};
    bool matches(WidgetConfiguration value) {
      final a = WidgetPresets.apply(value, draft).toJson()
        ..remove('presetName');
      final b = draft.toJson()..remove('presetName');
      return WidgetEditSession.equivalent(a, b);
    }

    final selected =
        options.containsKey(draft.presetName) &&
            matches(options[draft.presetName]!)
        ? draft.presetName
        : options.entries.where((e) => matches(e.value)).firstOrNull?.key;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnchoredSelectField<String>(
          isExpanded: true,
          key: ValueKey('preset-$selected'),
          initialValue: selected ?? 'Custom',
          decoration: InputDecoration(labelText: tr('Preset', '预设')),
          items: [
            DropdownMenuItem(
              value: 'Custom',
              child: Text(presetDisplayLabel('Custom')),
            ),
            for (final name in options.keys)
              DropdownMenuItem(
                value: name,
                child: Text(
                  presets.custom.containsKey(name) ? name : presetDisplayLabel(name),
                ),
              ),
          ],
          onChanged: (name) {
            if (options[name] case final value?) {
              change(
                WidgetPresets.apply(value, draft).copyWith(presetName: name),
              );
            }
          },
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: () => namePreset(),
              icon: const Icon(Icons.add),
              label: Text(tr('Save as Preset', '保存为预设')),
            ),
            if (selected != null)
              LiquidGlassMenuButton<String>(
                tooltip: tr('Manage preset', '管理预设'),
                iconButtonSize: 34,
                onSelected: (action) {
                  if (action == 'delete') {
                    change(draft, library: presets.remove(selected));
                  } else {
                    namePreset(source: selected, rename: action == 'rename');
                  }
                },
                itemBuilder: (_) => [
                  LiquidGlassMenuItem(
                    value: 'duplicate',
                    icon: Icons.copy_outlined,
                    label: tr('Duplicate preset', '复制预设'),
                  ),
                  if (presets.custom.containsKey(selected)) ...[
                    LiquidGlassMenuItem(
                      value: 'rename',
                      icon: Icons.drive_file_rename_outline,
                      label: tr('Rename preset', '重命名预设'),
                    ),
                    LiquidGlassMenuItem(
                      value: 'delete',
                      icon: Icons.delete_outline,
                      label: tr('Delete preset', '删除预设'),
                      danger: true,
                    ),
                  ],
                ],
              ),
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
          ],
        ),
      ],
    );
  }

  void moveView(int oldIndex, int newIndex) {
    final order = [...draft.navigationOrder];
    if (newIndex > oldIndex) newIndex--;
    order.insert(newIndex, order.removeAt(oldIndex));
    change(draft.copyWith(navigationOrder: order));
  }

  Widget navigationOrder() => ReorderableListView.builder(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    buildDefaultDragHandles: false,
    itemCount: draft.navigationOrder.length,
    onReorderItem: (oldIndex, newIndex) =>
        moveView(oldIndex, newIndex > oldIndex ? newIndex + 1 : newIndex),
    itemBuilder: (context, index) {
      final view = draft.navigationOrder[index];
      final label = switch (view) {
        'today' => tr('Today', '今天'),
        'inbox' => tr('Inbox', '收集箱'),
        'all' => tr('All Tasks', '全部任务'),
        'upcoming' => tr('Upcoming', '即将到来'),
        _ => view,
      };
      return Row(
        key: ValueKey('view-$view'),
        children: [
          ReorderableDragStartListener(
            index: index,
            child: Semantics(
              label: tr('Drag to reorder $label', '拖拽调整“$label”顺序'),
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.drag_handle),
              ),
            ),
          ),
          Expanded(
            child: CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(label),
              value: draft.views.contains(view),
              onChanged: (v) => change(
                draft.copyWith(
                  views: v == true
                      ? [...draft.views, view]
                      : draft.views.where((x) => x != view).toList(),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: tr('Move $label up', '上移“$label”'),
            onPressed: index > 0 ? () => moveView(index, index - 1) : null,
            icon: const Icon(Icons.arrow_upward, size: 18),
          ),
          IconButton(
            tooltip: tr('Move $label down', '下移“$label”'),
            onPressed: index < 3 ? () => moveView(index, index + 2) : null,
            icon: const Icon(Icons.arrow_downward, size: 18),
          ),
        ],
      );
    },
  );
  final formKey = GlobalKey<FormState>();
  final previewSession = const Uuid().v4();
  int sequence = 0;
  Timer? previewDebounce, heartbeat, externalDebounce;
  StreamSubscription<FileSystemEvent>? changes;
  Future<void> previewQueue = Future.value();
  bool saving = false, closing = false, allowClose = false, prompting = false;
  String? feedback;
  bool get tasks => widget.kind == DesktopWidgetKind.tasks;
  bool get hasChanges =>
      session.dirty ||
      !WidgetEditSession.equivalent(
        presets.toJson(),
        committedPresets.toJson(),
      );

  @override
  void initState() {
    super.initState();
    loadPresets();
    if (widget.service?.isAvailable == true) {
      heartbeat = Timer.periodic(const Duration(seconds: 2), (_) => _preview());
    }
    final directory = widget.store?.directory;
    if (directory != null && directory.existsSync()) {
      changes = directory.watch().listen((event) {
        final destination = event is FileSystemMoveEvent
            ? event.destination
            : null;
        if (!event.path.endsWith('configuration.json') &&
            destination?.endsWith('configuration.json') != true) {
          return;
        }
        externalDebounce?.cancel();
        externalDebounce = Timer(const Duration(milliseconds: 160), _reconcile);
      });
    }
  }

  Future<void> _reconcile() async {
    if (saving || closing || widget.store == null) return;
    try {
      final current = await widget.store!.load(widget.kind);
      if (!mounted || saving || closing) return;
      if (!WidgetEditSession.equivalent(
        current.toJson(),
        session.committed.toJson(),
      )) {
        setState(() {
          session.reconcile(current);
          history.clear();
          feedback = tr(
            'Updated from the widget. Your other changes are kept.',
            '已从小组件同步更新，您的其他修改仍保留。',
          );
        });
        _preview();
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => feedback = tr(
            'Could not reload widget settings: $e',
            '无法重新加载小组件设置：$e',
          ),
        );
      }
    }
  }

  void change(WidgetConfiguration next, {WidgetPresets? library}) {
    if (saving || closing) return;
    history.record(snapshot, (next, library ?? presets));
    setState(() {
      presets = library ?? presets;
      session.draft = next;
      feedback = null;
    });
    // Coalesce to the newest draft at a bounded cadence. Keeping an
    // already scheduled tick lets continuous slider movement preview mid-drag.
    if (previewDebounce?.isActive != true) {
      previewDebounce = Timer(const Duration(milliseconds: 70), () {
        previewDebounce = null;
        unawaited(_preview());
      });
    }
  }

  Future<void> _preview({bool end = false}) {
    if (widget.service?.isAvailable != true || (closing && !end)) {
      return Future.value();
    }
    final baseline = session.committed, configuration = draft;
    final revision = ++sequence;
    previewQueue = previewQueue.then((_) async {
      try {
        final delivered = await widget.service!.previewConfiguration(
          kind: widget.kind,
          session: previewSession,
          sequence: revision,
          baseline: baseline,
          configuration: configuration,
          end: end,
        );
        if (!delivered && mounted && !closing) {
          setState(
            () => feedback = tr(
              'Live preview unavailable. Saved settings are safe; enable the widget to preview.',
              '实时预览不可用。已保存的设置不受影响；启用该小组件即可实时预览。',
            ),
          );
        } else if (delivered &&
            mounted &&
            !closing &&
            (feedback?.startsWith('Live preview unavailable') == true ||
                feedback?.startsWith('实时预览不可用') == true)) {
          setState(() => feedback = null);
        }
      } catch (e) {
        if (mounted && !closing) {
          setState(
            () => feedback = tr(
              'Live preview unavailable: $e',
              '实时预览不可用：$e',
            ),
          );
        }
      }
    });
    return previewQueue;
  }

  Future<bool> _apply(bool all) async {
    if (saving || formKey.currentState?.validate() != true) return false;
    previewDebounce?.cancel();
    setState(() {
      saving = true;
      feedback = null;
    });
    try {
      if (!WidgetEditSession.equivalent(
        presets.toJson(),
        committedPresets.toJson(),
      )) {
        await widget.store?.savePresets(widget.kind, presets);
      }
      final saved = widget.onApply == null
          ? draft
          : await widget.onApply!(draft, session.committed, all);
      if (!mounted) return false;
      setState(() {
        session.acceptSaved(saved);
        committedPresets = presets;
        history.clear();
        feedback = tr('Changes saved', '更改已保存');
      });
      await _preview();
      return true;
    } catch (e) {
      if (mounted) {
        if (!WidgetEditSession.equivalent(
          presets.toJson(),
          committedPresets.toJson(),
        )) {
          await widget.store?.savePresets(widget.kind, committedPresets);
        }
        if (mounted) {
          setState(
            () => feedback = tr(
              'Could not save widget settings: $e',
              '无法保存小组件设置：$e',
            ),
          );
        }
      }
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<bool> _close() async {
    if (closing || saving) return false;
    closing = true;
    previewDebounce?.cancel();
    heartbeat?.cancel();
    externalDebounce?.cancel();
    await _preview(end: true);
    if (!mounted) return true;
    setState(() => allowClose = true);
    // PopScope must rebuild before accepting a programmatic pop.
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.pop(context);
    return true;
  }

  Future<bool> requestClose() async {
    if (closing || saving || prompting) return false;
    if (!hasChanges) return _close();
    prompting = true;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Unsaved widget changes', '有未保存的小组件更改')),
        scrollable: true,
        content: Text(
          tr(
            'You have unsaved widget changes. What would you like to do?',
            '您有未保存的小组件更改，要如何处理？',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'continue'),
            child: Text(tr('Continue Editing', '继续编辑')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: Text(tr('Discard Changes', '放弃更改')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: Text(tr('Save Changes', '保存更改')),
          ),
        ],
      ),
    );
    prompting = false;
    if (!mounted || action == null || action == 'continue') return false;
    if (action == 'save' && !await _apply(false)) return false;
    return _close();
  }

  @override
  void dispose() {
    previewDebounce?.cancel();
    heartbeat?.cancel();
    externalDebounce?.cancel();
    changes?.cancel();
    if (!closing) {
      closing = true;
      unawaited(_preview(end: true));
    }
    super.dispose();
  }

  Widget slider(
    String label,
    double value,
    double max,
    ValueChanged<double> change, {
    double min = 0,
    int? divisions,
  }) {
    final isRatio =
        label == 'Calendar share' ||
        label == '日历区域占比' ||
        label == 'Text size' ||
        label == '文字大小';
    final isOpacity = label.contains('Opacity') || label.contains('不透明度');
    final isDecimalPx = label == 'Border thickness' || label == '边框粗细';
    final valueText = isRatio
        ? '${(value * 100).round()}%'
        : isOpacity
        ? '${value.round()}%'
        : '${value.toStringAsFixed(isDecimalPx ? 1 : 0)} px';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$label · $valueText'),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions ?? (max - min).round(),
          label: valueText,
          semanticFormatterCallback: (_) => '$label $valueText',
          onChangeStart: (_) => history.begin(snapshot),
          onChangeEnd: (_) => setState(() => history.end(snapshot)),
          onChanged: change,
        ),
      ],
    );
  }

  Widget surface(String key, String title) {
    final s = draft.surfaces[key] ?? WidgetConfiguration.defaults[key]!;
    void update(Map<String, dynamic> values) => change(
      draft.copyWith(
        surfaces: {
          ...draft.surfaces,
          key: WidgetSurface.fromJson({...s.toJson(), ...values}),
        },
      ),
    );
    return SettingsSection(
      key: ValueKey('surface-$key'),
      title: title,
      children: [
        Padding(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ColorField(
                keyId: 'Background color',
                label: tr('Background color', '背景颜色'),
                value: s.color,
                onChanged: (v) => update({'color': v}),
              ),
              if (key == 'input' ||
                  key == 'taskRow' ||
                  key == 'selectedNavigation') ...[
                _ColorField(
                  keyId: 'Text color',
                  label: tr('Text color', '文字颜色'),
                  value: s.textColor,
                  onChanged: (v) => update({'textColor': v}),
                ),
                slider(
                  tr('Text Opacity', '文字不透明度'),
                  s.textOpacity.toDouble(),
                  100,
                  (v) => update({'textOpacity': v.round()}),
                ),
                if (key == 'input')
                  _ColorField(
                    keyId: 'Placeholder color',
                    label: tr('Placeholder color', '占位提示颜色'),
                    value: s.placeholderColor,
                    onChanged: (v) => update({'placeholderColor': v}),
                  ),
              ],
              slider(
                tr('Opacity', '不透明度'),
                s.opacity.toDouble(),
                100,
                (v) => update({'opacity': v.round()}),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Show border', '显示边框')),
                value: s.border,
                onChanged: (v) => update({'border': v}),
              ),
              if (s.border) ...[
                _ColorField(
                  keyId: 'Border color',
                  label: tr('Border color', '边框颜色'),
                  value: s.borderColor,
                  onChanged: (v) => update({'borderColor': v}),
                ),
                slider(
                  tr('Border Opacity', '边框不透明度'),
                  s.borderOpacity.toDouble(),
                  100,
                  (v) => update({'borderOpacity': v.round()}),
                ),
                slider(
                  tr('Border thickness', '边框粗细'),
                  s.thickness,
                  8,
                  (v) => update({'thickness': v}),
                  divisions: 16,
                ),
              ],
              slider(
                tr('Corner radius', '圆角半径'),
                s.radius,
                32,
                (v) => update({'radius': v}),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> applyAll() async {
    if (formKey.currentState?.validate() != true) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          tr(
            'Apply shared appearance to both widgets?',
            '将共享外观应用到两个小组件？',
          ),
        ),
        scrollable: true,
        content: Text(
          tr(
            'Replace the other widget’s title and Open App visibility, text size, text readability, shell, content and header appearance. Its enabled state, position, size, layout lock, task navigation, input, calendar cells, date indicators and agenda stay unchanged.',
            '将替换另一个小组件的标题与“打开应用”按钮显示状态、文字大小、文字可读性保护，以及外框、标题栏和主内容区外观。其启用状态、位置、尺寸、布局锁定、任务导航、输入框、日历单元格、日期指示与日程区域保持不变。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Apply to All Widgets', '应用到全部小组件')),
          ),
        ],
      ),
    );
    if (yes == true && mounted) await _apply(true);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: allowClose,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) unawaited(requestClose());
    },
    child: SettingsHistoryScope(
      undo: () => travel(false),
      redo: () => travel(true),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              unawaited(requestClose()),
        },
        child: AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  tasks
                      ? tr('Customize Tasks Widget', '自定义任务小组件')
                      : tr('Customize Calendar Widget', '自定义日历小组件'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: tr('Close editor', '关闭编辑器'),
                onPressed: saving ? null : requestClose,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          content: AbsorbPointer(
            absorbing: saving,
            child: ExcludeFocus(
              excluding: saving,
              child: Opacity(
                opacity: saving ? .6 : 1,
                child: Form(
                  key: formKey,
                  child: SizedBox(
                    width: 560,
                    child: FadingScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SettingsHelperText(
                            tr(
                              'Preview changes on your desktop. Apply saves and keeps this editor open. Empty colors follow your theme.',
                              '可在桌面上实时预览修改效果。点击“应用”会保存设置并保持编辑器打开；留空的颜色将自动跟随应用主题。',
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (!draft.enabled)
                            SettingsHelperText(
                              tr(
                                'Enable this widget in Settings to see its live desktop preview.',
                                '请在设置中启用此小组件以查看桌面实时预览。',
                              ),
                            ),
                          if (feedback != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  feedback!,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            ),
                          Text(
                            hasChanges
                                ? tr('Unsaved changes', '有未保存的更改')
                                : tr('All changes saved', '所有更改已保存'),
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                          const SizedBox(height: 12),
                          presetControls(),
                          SettingsSection(
                            title: tr('General & visibility', '常规与显示'),
                            initiallyExpanded: true,
                            children: [
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  tr('Show widget title', '显示小组件标题'),
                                ),
                                value: draft.showTitle,
                                onChanged: (v) =>
                                    change(draft.copyWith(showTitle: v)),
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  tr(
                                    'Show Open App button',
                                    '显示“打开应用”按钮',
                                  ),
                                ),
                                value: draft.showOpenButton,
                                onChanged: (v) =>
                                    change(draft.copyWith(showOpenButton: v)),
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  tr('Lock layout', '锁定布局与尺寸'),
                                ),
                                value: draft.layoutLocked,
                                onChanged: (v) =>
                                    change(draft.copyWith(layoutLocked: v)),
                              ),
                              if (!draft.hasHeader)
                                Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: SettingsHelperText(
                                    tr(
                                      'Use the top grip to move. Right-click for widget actions.',
                                      '拖动顶部握把可移动位置，右键点击可打开小组件操作菜单。',
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          if (tasks)
                            SettingsSection(
                              title: tr('Layout & navigation', '布局与导航'),
                              children: [
                                navigationOrder(),
                                if (draft.views.isEmpty)
                                  Text(
                                    tr(
                                      'The active view stays available. Use the right-click Task view menu to navigate.',
                                      '当前激活视图仍可使用，可通过右键菜单中的“任务视图”切换导航。',
                                    ),
                                  ),
                                DropdownButtonFormField<
                                  WidgetNavigationPosition
                                >(
                                  key: ValueKey(
                                    'navigation-position-${draft.navigationPosition.name}',
                                  ),
                                  initialValue: draft.navigationPosition,
                                  decoration: InputDecoration(
                                    labelText: tr(
                                      'Navigation position',
                                      '导航栏位置',
                                    ),
                                  ),
                                  items: [
                                    for (final v
                                        in WidgetNavigationPosition.values)
                                      DropdownMenuItem(
                                        value: v,
                                        child: Text(switch (v.name) {
                                          'top' => tr('top', '顶部'),
                                          'bottom' => tr('bottom', '底部'),
                                          'left' => tr('left', '左侧'),
                                          'right' => tr('right', '右侧'),
                                          _ => v.name,
                                        }),
                                      ),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      change(
                                        draft.copyWith(navigationPosition: v),
                                      );
                                    }
                                  },
                                ),
                                const SizedBox(height: 12),
                                DropdownButtonFormField<
                                  WidgetNavigationDisplay
                                >(
                                  key: ValueKey(
                                    'navigation-display-${draft.navigationDisplay.name}',
                                  ),
                                  initialValue: draft.navigationDisplay,
                                  decoration: InputDecoration(
                                    labelText: tr(
                                      'Navigation display',
                                      '导航显示样式',
                                    ),
                                  ),
                                  items: [
                                    for (final v
                                        in WidgetNavigationDisplay.values)
                                      DropdownMenuItem(
                                        value: v,
                                        child: Text(switch (v) {
                                          WidgetNavigationDisplay.text => tr(
                                            'Text only',
                                            '仅文字',
                                          ),
                                          WidgetNavigationDisplay.icons => tr(
                                            'Icons only',
                                            '仅图标',
                                          ),
                                          WidgetNavigationDisplay.both => tr(
                                            'Icon + text',
                                            '图标 + 文字',
                                          ),
                                        }),
                                      ),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      change(
                                        draft.copyWith(navigationDisplay: v),
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              tr(
                                'Protect text on transparent surfaces',
                                '透明表面文字可读性保护',
                              ),
                            ),
                            subtitle: Text(
                              tr(
                                'Add a subtle text shadow on transparent surfaces. Surface opacity stays as configured.',
                                '在透明背景上为文字添加柔和阴影以提升清晰度，表面不透明度保持不变。',
                              ),
                            ),
                            value: draft.protectText,
                            onChanged: (v) =>
                                change(draft.copyWith(protectText: v)),
                          ),
                          SettingsSection(
                            title: tr('Typography', '字体与排版'),
                            children: [
                              slider(
                                tr('Text size', '文字大小'),
                                draft.textScale,
                                1.6,
                                (v) => change(draft.copyWith(textScale: v)),
                                min: 1,
                                divisions: 6,
                              ),
                            ],
                          ),
                          surface(
                            'shell',
                            tr('Main widget surface', '小组件主外框'),
                          ),
                          surface(
                            'header',
                            tr('Header surface', '标题栏区域'),
                          ),
                          surface(
                            'content',
                            tr('Main content panel', '主内容面板'),
                          ),
                          if (tasks) ...[
                            surface(
                              'navigation',
                              tr('Navigation container', '导航栏容器'),
                            ),
                            surface(
                              'navigationButton',
                              tr('Navigation buttons', '导航按钮'),
                            ),
                            surface(
                              'selectedNavigation',
                              tr('Selected navigation item', '当前选中导航项'),
                            ),
                            surface('taskRow', tr('Task rows', '任务行')),
                            surface('taskHover', tr('Task hover', '任务悬停态')),
                            surface(
                              'input',
                              tr('Quick-add input', '快速添加输入框'),
                            ),
                          ] else ...[
                            SettingsSection(
                              title: tr(
                                'Calendar & agenda space',
                                '月历与日程区域比例',
                              ),
                              children: [
                                slider(
                                  tr('Calendar share', '日历区域占比'),
                                  draft.calendarSplit ?? .5,
                                  .8,
                                  (v) =>
                                      change(draft.copyWith(calendarSplit: v)),
                                  min: .2,
                                  divisions: 60,
                                ),
                                SettingsHelperText(
                                  tr(
                                    'Drag the divider on the desktop widget too. Minimum sizes keep both sections usable.',
                                    '也可直接拖动桌面小组件上的分隔条调整比例，最小尺寸限制可确保两部分均正常可用。',
                                  ),
                                ),
                              ],
                            ),
                            surface(
                              'calendarCell',
                              tr('Calendar cells', '日历单元格'),
                            ),
                            surface(
                              'agenda',
                              tr('Selected date agenda', '选中日期日程区'),
                            ),
                            surface(
                              'selectedDate',
                              tr('Selected date indicator', '选中日期标记'),
                            ),
                            surface(
                              'today',
                              tr('Today indicator', '今日日期标记'),
                            ),
                          ],
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: SettingsHelperText(
                              tr(
                                'Low opacity or similar text and background colors can reduce readability, especially over wallpaper. Keep text protection enabled and check both themes. Focused text input stays opaque.',
                                '过低的不透明度或相近的文字与背景颜色可能会降低可读性（尤其在复杂桌面壁纸上）。建议保持文字保护开启并在浅色/深色主题下分别检查效果。聚焦状态的输入框始终保持不透明。',
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => change(
                              WidgetConfiguration().copyWith(
                                enabled: draft.enabled,
                                layoutLocked: draft.layoutLocked,
                              ),
                            ),
                            child: Text(
                              tr(
                                'Reset customization to defaults',
                                '恢复默认外观设置',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          actions: [
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: saving ? null : applyAll,
                  child: Text(tr('Apply to All Widgets', '应用到全部小组件')),
                ),
                TextButton(
                  onPressed: saving ? null : _close,
                  child: Text(tr('Cancel', '取消')),
                ),
                FilledButton(
                  onPressed: saving ? null : () => _apply(false),
                  child: Text(
                    saving ? tr('Saving...', '保存中…') : tr('Apply', '应用'),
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

class _ColorField extends StatelessWidget {
  const _ColorField({
    required this.keyId,
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String keyId;
  final String label;
  final String? value;
  final ValueChanged<String?> onChanged;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      key: ValueKey('$keyId-$value'),
      initialValue: value ?? '',
      decoration: InputDecoration(
        labelText: label,
        hintText: tr('Theme default or #RRGGBB', '跟随主题默认或输入 #RRGGBB'),
        prefixIcon: Padding(
          padding: const EdgeInsets.all(12),
          child: Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: value == null
                  ? Theme.of(context).colorScheme.surface
                  : Color(
                      int.parse(value!.substring(1), radix: 16) | 0xff000000,
                    ),
              border: Border.all(color: Theme.of(context).colorScheme.outline),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
        suffixIcon: IconButton(
          tooltip: tr('Choose $label', '选择$label'),
          icon: const Icon(Icons.palette_outlined),
          onPressed: () async {
            final selected = await showDialog<Color>(
              context: context,
              builder: (_) => ColorPickerDialog(
                title: label,
                initialColor: value == null
                    ? Theme.of(context).colorScheme.surface
                    : Color(
                        int.parse(value!.substring(1), radix: 16) | 0xff000000,
                      ),
              ),
            );
            if (selected != null) {
              onChanged(
                '#${(selected.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}',
              );
            }
          },
        ),
      ),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (v) =>
          v == null || v.isEmpty || RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(v)
          ? null
          : tr('Use #RRGGBB or leave empty', '请输入 #RRGGBB 或留空'),
      onChanged: (v) {
        if (v.isEmpty || RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(v)) {
          onChanged(v.isEmpty ? null : v);
        }
      },
    ),
  );
}
