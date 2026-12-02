import '../shared/scroll_edge_fade.dart';

import 'package:life_manager/features/shared/anchored_select_field.dart';

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../app/reminder_coordinator.dart';
import '../../app/sound_service.dart';
import '../../domain/appearance.dart';
import '../../theme/onetake_theme.dart';
import '../shared/liquid_glass_nav.dart';
import '../shared/onetake_controls.dart';
import '../shared/onetake_motion.dart';
import '../../l10n/app_locale.dart';
import '../ai/ai_settings_page.dart';
import '../widget/native_widget_service.dart';
import 'backups_cloud_page.dart';
import 'settings_transfer_dialog.dart';
import 'hotkeys_dialog.dart';
import 'notification_dialog.dart';
import 'privacy_dialog.dart';
import 'task_view_settings_dialog.dart';
import 'theme_dialog.dart';
import 'sidebar_order_dialog.dart';
import 'software_updates_page.dart';
import 'widget_settings_page.dart';
import '../../domain/widget_configuration.dart';

enum _SettingsPage {
  appearance(Icons.palette_outlined),
  ai(Icons.auto_awesome_outlined),
  hotkeys(Icons.keyboard_outlined),
  tasks(Icons.task_alt_outlined),
  navigation(Icons.calendar_month_outlined),
  notifications(Icons.notifications_outlined),
  widget(Icons.widgets_outlined),
  privacy(Icons.lock_outline),
  backups(Icons.backup_outlined),
  updates(Icons.system_update_outlined);

  const _SettingsPage(this.icon);
  final IconData icon;

  String get label => switch (this) {
    _SettingsPage.appearance => tr('Appearance & Themes', '外观与主题'),
    _SettingsPage.ai => tr('AI Assistant', 'AI 助手'),
    _SettingsPage.hotkeys => tr('Hotkeys', '快捷键'),
    _SettingsPage.tasks => tr('Task Preferences', '任务偏好'),
    _SettingsPage.navigation => tr('Navigation & Calendar', '导航与日历'),
    _SettingsPage.notifications => tr('Notifications', '通知提醒'),
    _SettingsPage.widget => tr('Widget', '桌面小组件'),
    _SettingsPage.privacy => tr('Privacy & Data', '隐私与数据'),
    _SettingsPage.backups => tr('Backups & Cloud', '备份与云端'),
    _SettingsPage.updates => tr('Software Updates', '软件更新'),
  };
}

class SettingsHubDialog extends ConsumerStatefulWidget {
  const SettingsHubDialog({
    super.key,
    required this.nativeWidget,
    required this.showDataProfile,
    this.openBackups = false,
    this.openAi = false,
    this.editWidget,
    this.widgetController,
  });
  final NativeWidgetService nativeWidget;
  final VoidCallback showDataProfile;
  final bool openBackups;
  final bool openAi;
  final DesktopWidgetKind? editWidget;
  final WidgetSettingsController? widgetController;

  @override
  ConsumerState<SettingsHubDialog> createState() => _SettingsHubDialogState();
}

class _SettingsHubDialogState extends ConsumerState<SettingsHubDialog> {
  _SettingsPage page = _SettingsPage.appearance;
  int _pageDirection = 1;
  bool _savingLanguage = false;
  bool _languageSaveFailed = false;

  Future<void> _setLanguage(AppController controller, AppLanguage language) async {
    if (_savingLanguage || controller.language == language) return;
    setState(() {
      _savingLanguage = true;
      _languageSaveFailed = false;
    });
    try {
      await controller.setLanguage(language);
    } catch (failure) {
      debugPrint('Could not save display language: $failure');
      if (mounted) setState(() => _languageSaveFailed = true);
    } finally {
      if (mounted) setState(() => _savingLanguage = false);
    }
  }
  @override
  void initState() {
    super.initState();
    if (widget.openBackups) page = _SettingsPage.backups;
    if (widget.openAi) page = _SettingsPage.ai;
    if (widget.editWidget != null) page = _SettingsPage.widget;
    widget.widgetController?.addListener(_widgetRequest);
  }

  void _widgetRequest() {
    if (mounted) setState(() => page = _SettingsPage.widget);
  }

  @override
  void dispose() {
    widget.widgetController?.removeListener(_widgetRequest);
    super.dispose();
  }

  Future<void> _open(Widget dialog) =>
      showOnetakeDialog<void>(context: context, builder: (_) => dialog);

  Widget _action(
    String title,
    String subtitle,
    IconData icon,
    VoidCallback? action,
  ) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right),
    onTap: action,
  );

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final size = MediaQuery.sizeOf(context);
    final narrow = size.width < 650;
    return Dialog(
      child: SizedBox(
        width: math.min(920, size.width - 48),
        height: math.min(720, size.height - 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('Settings', '设置'),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Close Settings', '关闭设置'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: narrow
                  ? Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: AnchoredSelectField<_SettingsPage>(
                            initialValue: page,
                            decoration: InputDecoration(
                              labelText: tr('Settings section', '设置分类'),
                            ),
                            items: [
                              for (final item in _SettingsPage.values)
                                DropdownMenuItem(
                                  value: item,
                                  child: Text(item.label),
                                ),
                            ],
                            onChanged: (value) {
                              if (value != null) setState(() => page = value);
                            },
                          ),
                        ),
                        Expanded(child: _content(controller)),
                      ],
                    )
                  : Row(
                      children: [
                        Container(
                          width: 210,
                          color: OnetakeTheme.of(context).deepSurface,
                          child: ListView(
                            padding: const EdgeInsets.all(10),
                            children: [
                              LiquidGlassNavTrack(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (final item in _SettingsPage.values)
                                      OnetakeSelectableTile(
                                        selected: page == item,
                                        leadingIcon: item.icon,
                                        title: item.label,
                                        onTap: () => setState(() {
                                          if (item.index != page.index) {
                                            _pageDirection =
                                                item.index > page.index
                                                ? 1
                                                : -1;
                                          }
                                          page = item;
                                        }),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(
                          child: OnetakeViewTransition(
                            direction: _pageDirection,
                            child: KeyedSubtree(
                              key: ValueKey(page),
                              child: _content(controller),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _content(AppController controller) => FadingListView(
    padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
    children: [
      Text(page.label, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 10),
      switch (page) {
        _SettingsPage.appearance => Column(
          children: [
            SizedBox(
              width: double.infinity,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.language_outlined),
                        const SizedBox(width: 16),
                        Text(
                          tr('Language / 界面语言', '界面语言 / Language'),
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ],
                    ),
                    SegmentedButton<AppLanguage>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: AppLanguage.zh,
                          label: Text('简体中文'),
                        ),
                        ButtonSegment(
                          value: AppLanguage.en,
                          label: Text('English'),
                        ),
                      ],
                      selected: {controller.language},
                      onSelectionChanged: _savingLanguage
                          ? null
                          : (value) => _setLanguage(controller, value.first),
                    ),
                  ],
                ),
              ),
            ),
            if (_languageSaveFailed)
              Semantics(
                liveRegion: true,
                child: Text(
                  tr('Could not save the display language.', '无法保存界面语言。'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 12),
            SegmentedButton<ThemeModePreference>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: ThemeModePreference.system,
                  label: Text(tr('System', '跟随系统')),
                ),
                ButtonSegment(
                  value: ThemeModePreference.light,
                  label: Text(tr('Light', '浅色')),
                ),
                ButtonSegment(
                  value: ThemeModePreference.dark,
                  label: Text(tr('Dark', '深色')),
                ),
              ],
              selected: {controller.theme},
              onSelectionChanged: (value) => controller.setTheme(value.first),
            ),
            const SizedBox(height: 12),
            _action(
              tr('Customize Theme', '自定义主题'),
              tr(
                'Colors, presets, text scale, density, layout, and import/export',
                '颜色、预设、文字缩放、界面密度、布局及导入导出',
              ),
              Icons.tune,
              () => _open(const ThemeDialog()),
            ),
            const SizedBox(height: 12),
            _action(
              tr('Share settings', '分享与迁移设置'),
              tr(
                'Export or import selected personalization as JSON',
                '将所选个性化设置导出或导入为 JSON 文件',
              ),
              Icons.ios_share_outlined,
              () => _open(const SettingsTransferDialog()),
            ),
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: SoundService.instance,
              builder: (context, _) {
                final sound = SoundService.instance;
                final pct = (sound.volume * 100).round();
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.volume_up_outlined),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr('Sound effects', '界面与 Navi 音效'),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                  Text(
                                    tr(
                                      'Navi cues, task completion, and AI results',
                                      'Navi 提示音、任务完成与 AI 执行结果音效',
                                    ),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: sound.enabled,
                              onChanged: sound.setEnabled,
                            ),
                          ],
                        ),
                        if (sound.enabled) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Text(
                                tr('Volume ($pct%)', '音量（$pct%）'),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              Expanded(
                                child: Slider(
                                  value: sound.volume,
                                  min: 0.0,
                                  max: 1.0,
                                  divisions: 20,
                                  onChanged: (v) => sound.setVolume(v),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () =>
                                    sound.play(AppSound.naviHey, force: true),
                                icon: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 16,
                                ),
                                label: Text(tr('Test', '试听')),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        _SettingsPage.ai => const AiSettingsPage(),
        _SettingsPage.hotkeys => _action(
          tr('Edit hotkeys', '编辑快捷键'),
          tr(
            'Search, change bindings, resolve conflicts, and manage presets',
            '搜索、修改按键绑定、解决冲突及管理预设',
          ),
          Icons.keyboard_outlined,
          () => _open(const HotkeysDialog()),
        ),
        _SettingsPage.tasks => _action(
          tr('Task display and defaults', '任务显示与默认值'),
          tr(
            'Default date, completed tasks, inline spelling, and checklist text',
            '默认日期、已完成任务显示、拼写检查及子任务文本',
          ),
          Icons.task_alt_outlined,
          () => _open(const TaskViewSettingsDialog()),
        ),
        _SettingsPage.navigation => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _action(
              tr('Sidebar order', '侧边栏顺序'),
              tr('Reorder the main navigation items', '调整主导航栏项目的排列顺序'),
              Icons.reorder,
              () => _open(const SidebarOrderDialog()),
            ),
            const SizedBox(height: 12),
            AnchoredSelectField<int>(
              key: ValueKey(controller.firstWeekday),
              initialValue: controller.firstWeekday,
              decoration: InputDecoration(
                labelText: tr('First day of the week', '每周起始日'),
              ),
              items: [
                DropdownMenuItem(value: 7, child: Text(tr('Sunday', '星期日'))),
                DropdownMenuItem(value: 1, child: Text(tr('Monday', '星期一'))),
                DropdownMenuItem(value: 2, child: Text(tr('Tuesday', '星期二'))),
                DropdownMenuItem(value: 3, child: Text(tr('Wednesday', '星期三'))),
                DropdownMenuItem(value: 4, child: Text(tr('Thursday', '星期四'))),
                DropdownMenuItem(value: 5, child: Text(tr('Friday', '星期五'))),
                DropdownMenuItem(value: 6, child: Text(tr('Saturday', '星期六'))),
              ],
              onChanged: (value) {
                if (value != null) controller.setFirstWeekday(value);
              },
            ),
          ],
        ),
        _SettingsPage.notifications => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _action(
              tr('Reminder settings', '提醒设置'),
              tr(
                'Navi flyout, snooze, sound cue, and daily summary delivery',
                'Navi 飞出提醒、延后时长、提示音与每日摘要推送时间',
              ),
              Icons.notifications_outlined,
              () => _open(const NotificationDialog()),
            ),
            const SizedBox(height: 12),
            Builder(
              builder: (context) {
                final reminders = ref.watch(reminderCoordinatorProvider);
                final prefs = reminders?.preferences;
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.auto_awesome_outlined),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr('Navi flyout reminders', 'Navi 飞出提醒'),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                  Text(
                                    tr(
                                      'Tasks, events, sessions, and periodic habit check-ins',
                                      '覆盖任务、日程、工作时段以及周期性习惯提醒',
                                    ),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            if (reminders != null && prefs != null)
                              Switch(
                                value: prefs.naviFlyoutEnabled,
                                onChanged: (value) =>
                                    reminders.updatePreferences(
                                      prefs.copyWith(naviFlyoutEnabled: value),
                                    ),
                              ),
                          ],
                        ),
                        if (reminders != null) ...[
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Navigator.pop(context);
                                Future<void>.delayed(
                                  const Duration(milliseconds: 140),
                                  () => reminders.triggerPreviewReminder(),
                                );
                              },
                              icon: const Icon(
                                Icons.play_arrow_rounded,
                                size: 18,
                              ),
                              label: Text(
                                tr('Test Navi Reminder', '试飞 Navi 提醒'),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        _SettingsPage.widget => WidgetSettingsPage(
          service: widget.nativeWidget,
          initialKind: widget.widgetController?.kind ?? widget.editWidget,
          requestRevision: widget.widgetController?.revision ?? 0,
        ),
        _SettingsPage.privacy => Column(
          children: [
            _action(
              tr('Privacy and app lock', '隐私与应用锁'),
              tr('PIN and privacy controls', 'PIN 码锁定与隐私保护设置'),
              Icons.lock_outline,
              () => _open(const PrivacyDialog()),
            ),
            if (Platform.isWindows || Platform.isMacOS)
              _action(
                tr('Data profile and location', '数据配置与存储位置'),
                tr('See which local profile is active', '查看当前使用的本地数据配置及路径'),
                Icons.folder_outlined,
                widget.showDataProfile,
              ),
          ],
        ),
        _SettingsPage.updates => SoftwareUpdatesPage(
          nativeWidget: widget.nativeWidget,
        ),
        _SettingsPage.backups => const BackupsCloudPage(),
      },
    ],
  );
}
