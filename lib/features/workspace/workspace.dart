import 'dart:io';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../data/app_database.dart';
import '../../data/life_repository.dart';
import '../../domain/models.dart';
import '../../domain/navigation_request.dart';
import '../calendar/event_editor.dart';
import '../calendar/session_editor.dart';
import '../../domain/widget_configuration.dart';
import '../../domain/recurrence.dart';
import '../../domain/time_tracking.dart';
import '../../domain/saved_views.dart';
import '../../domain/hotkeys.dart';
import '../../l10n/app_locale.dart';
import '../branding/brand_mark.dart';
import '../calendar/calendar_view.dart';
import '../habits/habits_view.dart';
import '../goals/goals_view.dart';
import '../reports/reports_view.dart';
import '../shared/about_view_button.dart';
import '../contributors/contributors_view.dart';
import '../time_tracking/time_tracking_dialog.dart';
import '../templates/templates_dialog.dart';
import '../search/advanced_search_dialog.dart';
import '../settings/backup_dialog.dart';
import '../support/support_button.dart';
import '../settings/theme_dialog.dart';
import '../settings/settings_hub_dialog.dart';
import '../settings/widget_settings_page.dart';
import '../scheduling/smart_reschedule.dart';
import '../shared/icon_picker.dart';
import '../shared/event_color_picker.dart';
import '../shared/sidebar_items.dart';
import '../widget/native_widget_service.dart';
import 'task_editor.dart';
import 'sequence_dialog.dart';
import 'quick_search.dart';
import 'trash_dialog.dart';

class Workspace extends ConsumerStatefulWidget {
  const Workspace({
    super.key,
    this.openAppearance = false,
    this.initialNavigation,
    this.editWidget,
    this.legacyImportFile,
  });

  final bool openAppearance;
  final String? initialNavigation;
  final DesktopWidgetKind? editWidget;
  final File? legacyImportFile;

  @override
  ConsumerState<Workspace> createState() => _WorkspaceState();
}

String _viewDescription(WorkspaceView view) => switch (view) {
  WorkspaceView.today => tr(
    'Tasks planned for today. Deadlines and scheduled work are tracked separately.',
    '计划在今天执行的任务。截止日期与日历中的工作时段会分别追踪。',
  ),
  WorkspaceView.all => tr(
    'Tasks across your categories and projects. Completed tasks may remain visible if enabled in Task Preferences.',
    '所有分类与项目中的全部任务。如在任务偏好设置中开启，已完成的任务也会在此显示。',
  ),
  WorkspaceView.inbox => tr(
    'Tasks without a category or project.',
    '尚未归入任何分类或项目的任务。',
  ),
  WorkspaceView.anytime => tr(
    'Tasks without a planned day or deadline, ready to schedule whenever you choose.',
    '没有计划日期或截止日期的任务，可随时按需安排。',
  ),
  WorkspaceView.upcoming => tr(
    'Tasks planned for a future day, regardless of deadline.',
    '计划在未来日期执行的任务（无论截止日期为何时）。',
  ),
  WorkspaceView.overdue => tr(
    'Tasks with a deadline before today, regardless of planned day.',
    '截止日期早于今天的未完成任务（无论计划日期为何时）。',
  ),
  WorkspaceView.waiting => tr(
    'Tasks marked Waiting or On hold.',
    '状态标记为“等待中”或“已搁置”的任务。',
  ),
  WorkspaceView.completed => tr(
    'Completed and cancelled tasks remain here with their history.',
    '已完成和已取消的任务及其历史记录会保留在此处。',
  ),
  WorkspaceView.category => tr(
    'Tasks assigned to this category.',
    '归属于此分类的任务。',
  ),
  WorkspaceView.project => tr(
    'Tasks assigned to this project.',
    '归属于此项目的任务。',
  ),
  WorkspaceView.saved => tr(
    'Tasks matching this saved search and its filters.',
    '符合此已保存视图筛选条件的任务。',
  ),
  _ => tr('Tasks in the current view.', '当前视图中的任务。'),
};

String _eventColorName(String raw) => AppLocale.isZh
    ? switch (raw) {
        'Indigo' => '靛蓝',
        'Blue' => '蓝色',
        'Teal' => '青色',
        'Green' => '绿色',
        'Amber' => '琥珀',
        'Orange' => '橙色',
        'Red' => '红色',
        'Pink' => '粉色',
        'Purple' => '紫色',
        'Slate' => '石板灰',
        _ => raw,
      }
    : raw;

class _WorkspaceState extends ConsumerState<Workspace> {
  Future<void> _chooseCategoryEventColor(Category category) async {
    final selected = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(
          tr(
            'Default event color for ${category.name}',
            '“${category.name}”的默认日程颜色',
          ),
        ),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 0),
            child: Text(tr('App default', '应用默认')),
          ),
          for (final color in eventColors)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, color.$2),
              child: Row(
                children: [
                  Icon(Icons.circle, color: Color(color.$2)),
                  const SizedBox(width: 8),
                  Text(_eventColorName(color.$1)),
                ],
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, -1),
            child: Text(tr('Custom Color', '自定义颜色')),
          ),
        ],
      ),
    );
    if (selected == null || !mounted) return;
    final color = selected == -1
        ? await chooseEventColor(context, category.eventColor ?? 0xFF5365B5)
        : selected == 0
        ? null
        : selected;
    if (selected == -1 && color == null) return;
    await ref
        .read(appControllerProvider)
        .setCategoryEventColor(category.id, color);
  }

  static const _activationChannel = MethodChannel('life_manager/activation');
  bool _appearanceDialogOpen = false;
  bool _widgetSettingsOpen = false;
  final _widgetSettingsController = WidgetSettingsController();
  NavigationRequest? pendingNavigation;
  DateTime? navigationDay;
  bool navigating = false;
  void receiveNavigation(String payload) {
    try {
      final request = NavigationRequest.decode(payload);
      final current = ref.read(appControllerProvider).selectedTask;
      if (request.kind == 'task' && current?.id == request.id) return;
      setState(() => pendingNavigation = request);
      unawaited(deliverNavigation());
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Cannot open widget item: $e', '无法打开小组件条目：$e'),
          ),
        ),
      );
    }
  }

  bool get canOpenNavigation =>
      !creating &&
      ref.read(appControllerProvider).selectedTask == null &&
      ModalRoute.of(context)?.isCurrent == true;
  bool deferIfEditing(NavigationRequest request) {
    if (canOpenNavigation) return false;
    setState(() => pendingNavigation ??= request);
    return true;
  }

  Future<void> deliverNavigation() async {
    final request = pendingNavigation;
    final controller = ref.read(appControllerProvider);
    if (request == null ||
        navigating ||
        creating ||
        controller.selectedTask != null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    navigating = true;
    setState(() => pendingNavigation = null);
    try {
      await controller.refresh();
      if (!mounted || deferIfEditing(request)) return;
      if (request.kind == 'task') {
        if (!controller.tasks.any((t) => t.id == request.id)) {
          throw StateError(tr('Task is no longer available', '该任务已不可用'));
        }
        controller.navigate(WorkspaceView.all);
        controller.select(request.id);
      } else {
        final day = DateTime.parse(request.day ?? localDate(DateTime.now()));
        setState(() => navigationDay = day);
        controller.navigate(WorkspaceView.calendar);
        Widget editor;
        if (request.kind == 'event') {
          final events = await controller.repository.eventOccurrences(
            localDate(day),
            localDate(day.add(const Duration(days: 1))),
          );
          final event = events
              .where(
                (e) =>
                    e.id == request.id &&
                    (request.nominalDate == null ||
                        e.nominalDate == request.nominalDate),
              )
              .firstOrNull;
          if (event == null) {
            throw StateError(
              tr('Event occurrence is no longer available', '该日程实例已不可用'),
            );
          }
          if (!mounted) return;
          editor = EventEditor(
            event: event,
            initialDay: day,
            onClose: () => Navigator.of(context, rootNavigator: true).pop(),
          );
        } else {
          final session = controller.sessions
              .where((s) => s.id == request.id)
              .firstOrNull;
          if (session == null) {
            throw StateError(
              tr('Session is no longer available', '该工作时段已不可用'),
            );
          }
          editor = SessionEditor(
            session: session,
            initialDay: day,
            onClose: () => Navigator.of(context, rootNavigator: true).pop(),
          );
        }
        if (!mounted || deferIfEditing(request)) return;
        await showDialog<void>(
          context: context,
          builder: (_) => Dialog(
            child: SizedBox(
              width: 520,
              height: (MediaQuery.sizeOf(context).height - 64).clamp(240, 650),
              child: editor,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Cannot open widget item: $e', '无法打开小组件条目：$e'),
            ),
          ),
        );
      }
    } finally {
      navigating = false;
    }
  }

  bool creating = false;
  DateTime? newTaskInitialDate;
  final nativeWidget = NativeWidgetService();
  Timer? _clock;
  final Set<String> _expandedTaskIds = {};

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleHotkey);
    if (Platform.isWindows) {
      _activationChannel.setMethodCallHandler((call) async {
        if (call.method != 'activate' || !mounted) return;
        final command = call.arguments;
        if (command is String && command.startsWith('navigate:')) {
          receiveNavigation(command.substring(9));
        } else if (command == 'appearance') {
          _openAppearanceDialog();
        } else if (command is String && command.startsWith('widget:')) {
          _openWidgetSettings(
            command.endsWith('calendar')
                ? DesktopWidgetKind.calendar
                : DesktopWidgetKind.tasks,
          );
        } else if (command is String && command.startsWith('task:')) {
          receiveNavigation(
            NavigationRequest(kind: 'task', id: command.substring(5)).encode(),
          );
        }
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _activationChannel.invokeMethod<void>('ready');
      });
    }
    if (widget.initialNavigation != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) receiveNavigation(widget.initialNavigation!);
      });
    }
    if (widget.editWidget != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openWidgetSettings(widget.editWidget!);
      });
    }
    if (widget.openAppearance) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openAppearanceDialog();
      });
    }
    if (widget.legacyImportFile case final legacyFile?) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final review = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(
              tr('Older Life Manager data found', '发现旧版 Life Manager 数据'),
            ),
            content: Text(
              tr(
                'Todorbit has started with an empty profile. Your older Life Manager data has not been opened or changed. You can review a verified import before choosing whether to replace this empty profile.',
                'Todorbit 已使用空白配置启动。您旧版的 Life Manager 数据尚未被打开或修改。您可以先预览并校验导入内容，再决定是否替换当前空白配置。',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(tr('Keep empty profile', '保持空白配置')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(tr('Review import', '查看并导入')),
              ),
            ],
          ),
        );
        if (review == true && mounted) {
          final service = ref.read(appControllerProvider).backupService;
          if (service != null) {
            await showDialog<void>(
              context: context,
              builder: (_) => BackupDialog(
                service: service,
                chooseImport: () async => legacyFile,
              ),
            );
          }
        }
      });
    }
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && ref.read(appControllerProvider).activeTimer != null) {
        setState(() {});
      }
    });
  }

  Future<void> _openWidgetSettings(DesktopWidgetKind kind) async {
    if (!mounted) return;
    _widgetSettingsController.open(kind);
    if (_widgetSettingsOpen) return;
    _widgetSettingsOpen = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => SettingsHubDialog(
          nativeWidget: nativeWidget,
          showDataProfile: _showDataProfile,
          editWidget: kind,
          widgetController: _widgetSettingsController,
        ),
      );
    } finally {
      _widgetSettingsOpen = false;
    }
  }

  Future<void> _openAppearanceDialog() async {
    if (!mounted || _appearanceDialogOpen) return;
    _appearanceDialogOpen = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => const ThemeDialog(),
      );
    } finally {
      _appearanceDialogOpen = false;
    }
  }

  @override
  void dispose() {
    _widgetSettingsController.dispose();
    HardwareKeyboard.instance.removeHandler(_handleHotkey);
    _clock?.cancel();
    if (Platform.isWindows) _activationChannel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _showDataProfile() async {
    final file = await AppDatabase.defaultFile();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Data profile', '数据配置档案')),
        content: SelectableText(
          tr(
            'Todorbit stores this Windows user’s tasks and settings in the '
            'per-user data folder. Updating or reinstalling the app keeps this '
            'profile. A different Windows user starts with an empty profile.\n\n'
            'Database: ${file.path}\n\n'
            'To move data to another computer, use Settings > Backups & Cloud and Export. '
            'This screen does not change any records.',
            'Todorbit 将当前 Windows 用户的任务和设置保存在用户专属数据文件夹中。'
            '更新或重新安装应用都会保留此配置档案；其他 Windows 用户登录时将使用独立的空白配置。\n\n'
            '数据库路径：${file.path}\n\n'
            '如需将数据迁移到另一台电脑，请前往“设置 > 备份与云同步”并导出备份。此窗口不会修改任何记录。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Close', '关闭')),
          ),
        ],
      ),
    );
  }

  void _newTask() {
    ref.read(appControllerProvider).select(null);
    newTaskInitialDate = null;
    if (MediaQuery.sizeOf(context).width < 1050) {
      showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          child: SizedBox(
            width: math.min(520, MediaQuery.sizeOf(dialogContext).width - 48),
            height: math.min(620, MediaQuery.sizeOf(dialogContext).height - 64),
            child: TaskEditor(
              onSaved: () => Navigator.pop(dialogContext),
              onCancel: () => Navigator.pop(dialogContext),
            ),
          ),
        ),
      );
      return;
    }
    setState(() => creating = true);
  }

  void _newTaskOn(DateTime date) {
    ref.read(appControllerProvider).select(null);
    if (MediaQuery.sizeOf(context).width < 1050) {
      showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          child: SizedBox(
            width: math.min(520, MediaQuery.sizeOf(dialogContext).width - 48),
            height: math.min(620, MediaQuery.sizeOf(dialogContext).height - 64),
            child: TaskEditor(
              initialScheduled: date,
              onSaved: () => Navigator.pop(dialogContext),
              onCancel: () => Navigator.pop(dialogContext),
            ),
          ),
        ),
      );
      return;
    }
    setState(() {
      newTaskInitialDate = date;
      creating = true;
    });
  }

  void _closeEditor() {
    ref.read(appControllerProvider).select(null);
    setState(() => creating = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(deliverNavigation());
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Action failed: $error', '操作失败：$error'))),
        );
      }
    }
  }

  Future<String?> _nameDialog(String title, {String initial = ''}) async {
    var name = initial;
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          maxLength: 80,
          decoration: InputDecoration(labelText: tr('Name', '名称')),
          onChanged: (value) => name = value,
          onFieldSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, name.trim()),
            child: Text(tr('Save', '保存')),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirm(
    String title,
    String message, {
    String? confirmLabel,
  }) async {
    final effectiveConfirmLabel = confirmLabel ?? tr('Delete', '删除');
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Cancel', '取消')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(effectiveConfirmLabel),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _showSmart({
    List<String>? taskIds,
    List<String>? sessionIds,
    String? scope,
  }) async {
    final controller = ref.read(appControllerProvider);
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SmartRescheduleDialog(
        scope: scope ?? _scheduleScope(controller),
        taskIds:
            taskIds ??
            controller.visibleTasks
                .where((task) => task.isOpen)
                .map((task) => task.id)
                .toList(),
        sessionIds: sessionIds ?? const [],
      ),
    );
  }

  Future<void> _showHistory() => showDialog<void>(
    context: context,
    builder: (_) => const ScheduleHistoryDialog(),
  );

  Future<void> _showSearch() => showDialog<void>(
    context: context,
    builder: (_) => const QuickSearchDialog(),
  );

  Future<void> _showTemplates() => showDialog<void>(
    context: context,
    builder: (_) => const TemplatesDialog(),
  );

  Future<void> _showArchiveTrash() => showDialog<void>(
    context: context,
    builder: (_) => const ArchiveTrashDialog(),
  );

  Future<void> _showAdvancedSearch([SavedView? savedView]) => showDialog<void>(
    context: context,
    builder: (_) => AdvancedSearchDialog(savedView: savedView),
  );

  Future<void> _deleteSavedView(SavedView savedView) async {
    if (await _confirm(
      tr('Delete saved view?', '删除已保存视图？'),
      tr(
        'Delete “${savedView.name}”? Tasks will remain unchanged.',
        '删除“${savedView.name}”？其中的任务不会受到影响。',
      ),
    )) {
      await _run(
        () => ref.read(appControllerProvider).deleteSavedView(savedView),
      );
    }
  }

  Future<void> _showActiveTimer(String taskId) => showDialog<void>(
    context: context,
    builder: (_) => TimeTrackingDialog(taskId: taskId),
  );

  Future<void> _changeIcon(String kind, String id) async {
    final controller = ref.read(appControllerProvider);
    final current = controller.iconKeys['$kind:$id'];
    final selected = await chooseBuiltInIcon(context, current: current);
    if (selected.$1 && mounted) {
      await _run(() => controller.setIcon(kind, id, selected.$2));
    }
  }

  Future<void> _quickStart(LifeTask task) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          task.status == TaskStatus.inProgress
              ? tr('Work on ${task.title}', '处理任务：${task.title}')
              : tr('Start ${task.title}', '开始任务：${task.title}'),
        ),
        content: Text(
          tr(
            'Start Task changes its status only. Focus Session starts the stopwatch and records actual work.',
            '“开始任务”仅将任务状态设为进行中；“开始专注时段”会同时启动计时器并记录实际工作时长。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel', '取消')),
          ),
          if (task.status == TaskStatus.inProgress)
            OutlinedButton(
              onPressed: () => Navigator.pop(context, 'end'),
              child: Text(tr('End work', '结束处理')),
            )
          else
            OutlinedButton(
              onPressed: () => Navigator.pop(context, 'start'),
              child: Text(tr('Start Task', '开始任务')),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'focus'),
            child: Text(tr('Start Focus Session', '开始专注时段')),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    final controller = ref.read(appControllerProvider);
    if (choice == 'start') {
      await _run(() => controller.startTask(task));
    } else if (choice == 'end') {
      await _run(() => controller.endTaskWork(task));
    } else {
      await _run(() => controller.startFocusTask(task));
      if (mounted && controller.activeTimer?.taskId == task.id) {
        _showActiveTimer(task.id);
      }
    }
  }

  String _scheduleScope(AppController controller) => switch (controller.view) {
    WorkspaceView.category => 'category:${controller.scopeId}',
    WorkspaceView.project => 'project:${controller.scopeId}',
    _ => 'view:${controller.view.name}',
  };

  void _runHotkey(HotkeyAction action, AppController controller) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    switch (action) {
      case HotkeyAction.newTask:
        _newTask();
      case HotkeyAction.quickSearch:
        _showSearch();
      case HotkeyAction.advancedSearch:
        _showAdvancedSearch();
      case HotkeyAction.today:
        controller.navigate(WorkspaceView.today);
      case HotkeyAction.allTasks:
        controller.navigate(WorkspaceView.all);
      case HotkeyAction.calendar:
        controller.navigate(WorkspaceView.calendar);
      case HotkeyAction.anytime:
        controller.navigate(WorkspaceView.anytime);
      case HotkeyAction.settings:
        showDialog<void>(
          context: context,
          builder: (_) => SettingsHubDialog(
            nativeWidget: nativeWidget,
            showDataProfile: _showDataProfile,
          ),
        );
      case HotkeyAction.focus:
        if (controller.activeTimer != null) {
          _run(() => controller.stopTimer());
        } else if (controller.selectedTask case final selected?) {
          if (selected.isOpen) _run(() => controller.startFocusTask(selected));
        }
      case HotkeyAction.refresh:
        _run(() => controller.refresh());
    }
  }

  bool _handleHotkey(KeyEvent event) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    final binding = HotkeyBinding.fromKeyEvent(event);
    if (binding == null) return false;
    final controller = ref.read(appControllerProvider);
    for (final entry in controller.hotkeys.bindings.entries) {
      if (entry.value == binding) {
        _runHotkey(entry.key, controller);
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    return CallbackShortcuts(
      bindings: {
        for (final entry in controller.hotkeys.bindings.entries)
          entry.value.activator: () => _runHotkey(entry.key, controller),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          bottomNavigationBar: pendingNavigation == null
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr(
                              'Widget item waiting. Finish the current editor or dialog to open it.',
                              '有待打开的小组件条目。请先完成当前编辑或关闭对话框后再打开。',
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => deliverNavigation(),
                          child: Text(
                            tr('Open requested item', '打开请求的条目'),
                          ),
                        ),
                        IconButton(
                          tooltip: tr(
                            'Dismiss navigation request',
                            '忽略打开请求',
                          ),
                          onPressed: () =>
                              setState(() => pendingNavigation = null),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 1050;
              final editor = creating || controller.selectedTask != null;
              return Row(
                children: [
                  SizedBox(
                    width: constraints.maxWidth < 760
                        ? 190
                        : controller.customization.sidebarWidth.toDouble(),
                    child: _sidebar(controller),
                  ),
                  VerticalDivider(
                    width: 1,
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                  Expanded(child: _mainPanel(controller, wide)),
                  if (wide && editor) ...[
                    VerticalDivider(
                      width: 1,
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    SizedBox(
                      width: constraints.maxWidth >= 1200 ? 440 : 370,
                      child: TaskEditor(
                        key: ValueKey(
                          creating ? 'new' : controller.selectedTask!.id,
                        ),
                        task: creating ? null : controller.selectedTask,
                        initialScheduled: creating ? newTaskInitialDate : null,
                        onSaved: _closeEditor,
                        onCancel: _closeEditor,
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _sidebar(AppController controller) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (controller.activeTimer case final run?)
            Card(
              margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              color: scheme.surfaceContainer,
              child: ListTile(
                dense: true,
                leading: Icon(
                  run.needsReview(DateTime.now())
                      ? Icons.warning_amber_rounded
                      : Icons.timer_outlined,
                ),
                title: Text(
                  '${formatWorkClock(TimeEntry.distinctDuration(controller.timeEntries.where((entry) => entry.timerRunId == run.id), run.needsReview(DateTime.now()) ? run.lastSeenAt : DateTime.now()))} · ${run.needsReview(DateTime.now())
                      ? tr('Review', '待确认')
                      : run.state == TimerState.running
                      ? tr('Running', '计时中')
                      : tr('Paused', '已暂停')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  controller.tasks
                          .where((task) => task.id == run.taskId)
                          .map((task) => task.title)
                          .firstOrNull ??
                      tr('Deleted task', '已删除的任务'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: run.taskId == null
                    ? null
                    : () => _showActiveTimer(run.taskId!),
                trailing: run.needsReview(DateTime.now())
                    ? null
                    : PopupMenuButton<String>(
                        tooltip: tr('Timer controls', '计时器控制'),
                        onSelected: (value) => _run(
                          () => value == 'stop'
                              ? controller.stopTimer()
                              : run.state == TimerState.running
                              ? controller.pauseTimer()
                              : controller.resumeTimer(),
                        ),
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'toggle',
                            child: Text(
                              run.state == TimerState.running
                                  ? tr('Pause', '暂停')
                                  : tr('Resume', '继续'),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'stop',
                            child: Text(tr('Stop', '停止')),
                          ),
                        ],
                      ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 8, 14),
            child: Row(
              children: [
                const BrandMark(),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Todorbit',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
                  ),
                ),
                SupportButton(
                  reducedMotion: controller.customization.reducedMotion,
                  claimIntroduction: controller.appearanceStore == null
                      ? null
                      : () => controller.repository.claimSupportIntroduction(
                          File.fromUri(
                            controller.appearanceStore!.file.parent.uri.resolve(
                              'support-introduction.json',
                            ),
                          ),
                        ),
                ),
                IconButton(
                  tooltip: tr('Archive and Trash', '归档与回收站'),
                  onPressed: _showArchiveTrash,
                  icon: const Icon(Icons.archive_outlined, size: 20),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                for (final view in controller.sidebarOrder)
                  _nav(controller, view, sidebarName(view), sidebarIcon(view)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Text(
                          tr('CATEGORIES', '分类'),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Add category', '添加分类'),
                      icon: const Icon(Icons.add, size: 19),
                      onPressed: () async {
                        final name = await _nameDialog(
                          tr('New category', '新建分类'),
                        );
                        if (name != null && name.isNotEmpty) {
                          _run(() => controller.addCategory(name));
                        }
                      },
                    ),
                  ],
                ),
                if (controller.categories.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 8, 10),
                    child: Text(
                      tr(
                        'Organize tasks with categories',
                        '使用分类整理你的任务',
                      ),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                for (final category in controller.categories) ...[
                  _nav(
                    controller,
                    WorkspaceView.category,
                    category.name,
                    iconForKey(
                      controller.iconKeys['category:${category.id}'],
                      Icons.folder_outlined,
                    ),
                    id: category.id,
                    trailing: PopupMenuButton<String>(
                      tooltip: tr('Category actions', '分类操作'),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'project',
                          child: Text(tr('Add project', '添加项目')),
                        ),
                        PopupMenuItem(
                          value: 'rename',
                          child: Text(tr('Rename', '重命名')),
                        ),
                        PopupMenuItem(
                          value: 'event-color',
                          child: Text(
                            tr('Default event color', '默认日程颜色'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'icon',
                          child: Text(tr('Change icon', '更换图标')),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(tr('Delete', '删除')),
                        ),
                      ],
                      onSelected: (action) async {
                        if (action == 'project') {
                          final name = await _nameDialog(
                            tr('New project', '新建项目'),
                          );
                          if (name != null && name.isNotEmpty) {
                            _run(
                              () => controller.addProject(category.id, name),
                            );
                          }
                        } else if (action == 'icon') {
                          await _changeIcon('category', category.id);
                        } else if (action == 'event-color') {
                          await _chooseCategoryEventColor(category);
                        } else if (action == 'rename') {
                          final name = await _nameDialog(
                            tr('Rename category', '重命名分类'),
                            initial: category.name,
                          );
                          if (name != null && name.isNotEmpty) {
                            _run(
                              () =>
                                  controller.renameCategory(category.id, name),
                            );
                          }
                        } else if (await _confirm(
                          tr('Delete category?', '删除分类？'),
                          tr(
                            'Move this category to Trash? Its projects and tasks will be hidden until restored.',
                            '将此分类移入回收站？其下的项目和任务将在恢复前保持隐藏。',
                          ),
                        )) {
                          _run(() => controller.deleteCategory(category.id));
                        }
                      },
                    ),
                  ),
                  for (final project in controller.projects.where(
                    (p) => p.categoryId == category.id,
                  ))
                    Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: _nav(
                        controller,
                        WorkspaceView.project,
                        project.name,
                        iconForKey(
                          controller.iconKeys['project:${project.id}'],
                          Icons.segment_outlined,
                        ),
                        id: project.id,
                        trailing: PopupMenuButton<String>(
                          tooltip: tr('Project actions', '项目操作'),
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'template',
                              child: Text(tr('Save as template', '保存为模板')),
                            ),
                            PopupMenuItem(
                              value: 'rename',
                              child: Text(tr('Rename', '重命名')),
                            ),
                            PopupMenuItem(
                              value: 'icon',
                              child: Text(tr('Change icon', '更换图标')),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(tr('Delete', '删除')),
                            ),
                          ],
                          onSelected: (action) async {
                            if (action == 'template') {
                              await showSaveTemplateDialog(
                                context,
                                sourceName: project.name,
                                save: (name) => controller.saveProjectTemplate(
                                  project,
                                  name,
                                ),
                              );
                            } else if (action == 'icon') {
                              await _changeIcon('project', project.id);
                            } else if (action == 'rename') {
                              final name = await _nameDialog(
                                tr('Rename project', '重命名项目'),
                                initial: project.name,
                              );
                              if (name != null && name.isNotEmpty) {
                                _run(
                                  () => controller.renameProject(
                                    project.id,
                                    name,
                                  ),
                                );
                              }
                            } else if (await _confirm(
                              tr('Delete project?', '删除项目？'),
                              tr(
                                'Move this project to Trash? Its tasks will be hidden until restored.',
                                '将此项目移入回收站？其下的任务将在恢复前保持隐藏。',
                              ),
                            )) {
                              _run(() => controller.deleteProject(project.id));
                            }
                          },
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Text(
                          tr('SAVED VIEWS', '已保存视图'),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Create saved view', '新建已保存视图'),
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) =>
                            const AdvancedSearchDialog(creatingSavedView: true),
                      ),
                      icon: const Icon(Icons.add, size: 19),
                    ),
                  ],
                ),
                for (final savedView in controller.savedViews)
                  _nav(
                    controller,
                    WorkspaceView.saved,
                    savedView.name,
                    Icons.bookmark_outline,
                    id: savedView.id,
                    trailing: PopupMenuButton<String>(
                      tooltip: tr('Saved view actions', '已保存视图操作'),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'edit',
                          child: Text(tr('Edit filters', '编辑筛选条件')),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(tr('Delete view', '删除视图')),
                        ),
                      ],
                      onSelected: (action) => action == 'edit'
                          ? _showAdvancedSearch(savedView)
                          : _deleteSavedView(savedView),
                    ),
                  ),
                _nav(
                  controller,
                  WorkspaceView.reports,
                  tr('Reports', '统计报表'),
                  Icons.bar_chart_outlined,
                ),
                _nav(
                  controller,
                  WorkspaceView.contributors,
                  tr('Contributors', '社区贡献'),
                  Icons.groups_outlined,
                ),
              ],
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  constraints: const BoxConstraints.tightFor(
                    width: 40,
                    height: 40,
                  ),
                  tooltip: tr(
                    'Quick Search (${controller.hotkeys.bindings[HotkeyAction.quickSearch]!.display})',
                    '快速搜索 (${controller.hotkeys.bindings[HotkeyAction.quickSearch]!.display})',
                  ),
                  onPressed: _showSearch,
                  icon: const Icon(Icons.search_outlined),
                ),
                IconButton(
                  constraints: const BoxConstraints.tightFor(
                    width: 40,
                    height: 40,
                  ),
                  tooltip: tr('Advanced search', '高级搜索'),
                  onPressed: () => _showAdvancedSearch(),
                  icon: const Icon(Icons.manage_search_outlined),
                ),
                IconButton(
                  constraints: const BoxConstraints.tightFor(
                    width: 40,
                    height: 40,
                  ),
                  tooltip: tr('Task sequences', '任务序列'),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const SequenceDialog(),
                  ),
                  icon: const Icon(Icons.format_list_numbered),
                ),
                IconButton(
                  constraints: const BoxConstraints.tightFor(
                    width: 40,
                    height: 40,
                  ),
                  tooltip: tr('Templates', '模板'),
                  onPressed: _showTemplates,
                  icon: const Icon(Icons.copy_all_outlined),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: PopupMenuButton<String>(
              tooltip: nativeWidget.isAvailable
                  ? tr('Native Windows widget', 'Windows 原生小组件')
                  : tr(
                      'Native widget companion is unavailable in this build',
                      '当前构建版本未包含原生小组件配套程序',
                    ),
              enabled: nativeWidget.isAvailable,
              onSelected: (action) => _run(() async {
                switch (action) {
                  case 'show':
                    await nativeWidget.show();
                    return;
                  case 'hide':
                    await nativeWidget.hide();
                    return;
                  case 'today':
                    await nativeWidget.setView('today');
                    return;
                  case 'inbox':
                    await nativeWidget.setView('inbox');
                    return;
                  case 'all':
                    await nativeWidget.setView('all');
                    return;
                  case 'upcoming':
                    await nativeWidget.setView('upcoming');
                    return;
                  case 'close':
                    await nativeWidget.close();
                    return;
                }
              }),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'show',
                  child: Text(tr('Show widget', '显示小组件')),
                ),
                PopupMenuItem(
                  value: 'hide',
                  child: Text(tr('Hide widget', '隐藏小组件')),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'today',
                  child: Text(tr('Show Today', '显示“今天”')),
                ),
                PopupMenuItem(
                  value: 'inbox',
                  child: Text(tr('Show Inbox', '显示“收件箱”')),
                ),
                PopupMenuItem(
                  value: 'all',
                  child: Text(tr('Show All Tasks', '显示“全部任务”')),
                ),
                PopupMenuItem(
                  value: 'upcoming',
                  child: Text(tr('Show Upcoming', '显示“即将到来”')),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'close',
                  child: Text(tr('Close widget', '关闭小组件')),
                ),
              ],
              child: ListTile(
                dense: true,
                enabled: nativeWidget.isAvailable,
                leading: const Icon(Icons.widgets_outlined),
                title: Text(tr('Windows widget', 'Windows 小组件')),
                trailing: const Icon(Icons.expand_more),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.settings_outlined),
              title: Text(tr('Settings', '设置')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => SettingsHubDialog(
                  nativeWidget: nativeWidget,
                  showDataProfile: _showDataProfile,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _nav(
    AppController controller,
    WorkspaceView view,
    String title,
    IconData icon, {
    String? id,
    Widget? trailing,
  }) {
    final active = controller.view == view && controller.scopeId == id;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: active
            ? Theme.of(context).colorScheme.secondaryContainer
            : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: ListTile(
          dense: true,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          leading: Icon(icon, size: 19),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: trailing,
          selected: active,
          onTap: () {
            setState(() => creating = false);
            controller.navigate(view, id: id);
          },
        ),
      ),
    );
  }

  Widget _mainPanel(AppController controller, bool wide) {
    if (controller.view == WorkspaceView.habits) {
      return const HabitsView();
    }
    if (controller.view == WorkspaceView.goals) {
      return const GoalsView();
    }
    if (controller.view == WorkspaceView.reports) {
      return const ReportsView();
    }
    if (controller.view == WorkspaceView.contributors) {
      return const ContributorsView();
    }
    if (controller.view == WorkspaceView.calendar) {
      return CalendarView(
        key: ValueKey(navigationDay),
        initialDate: navigationDay,
        onAddTask: _newTaskOn,
        onTaskTap: (task) {
          controller.select(task.id);
          if (!wide) _showNarrowEditor(task);
        },
        onSmartReschedule: () {
          final sessions = controller.sessions
              .where(
                (session) =>
                    session.outcome == SessionOutcome.upcoming ||
                    session.outcome == SessionOutcome.missed ||
                    session.outcome == SessionOutcome.skipped ||
                    session.outcome == SessionOutcome.partial,
              )
              .map((session) => session.id)
              .toList();
          _showSmart(sessionIds: sessions, scope: 'calendar');
        },
      );
    }
    final activeIds = controller.tasks.map((task) => task.id).toSet();
    final items = controller.visibleTasks.where((task) {
      final parentId = controller.taskParents[task.id];
      return parentId == null || activeIds.contains(parentId);
    }).toList();
    final itemIds = items.map((task) => task.id).toSet();
    final roots = items
        .where((task) => !itemIds.contains(controller.taskParents[task.id]))
        .toList();
    final today = localDate(DateTime.now());
    final todayStart = DateTime.now();
    final dayStart = DateTime(
      todayStart.year,
      todayStart.month,
      todayStart.day,
    );
    final dayEnd = dayStart.add(const Duration(days: 1));
    final todayEvents = controller.events.where((event) {
      final start = event.startsAt.toLocal();
      final end = event.endsAt.toLocal();
      return !event.cancelled &&
          start.isBefore(dayEnd) &&
          end.isAfter(dayStart);
    }).length;
    final todaySessions = controller.sessions.where((session) {
      final start = session.startsAt.toLocal();
      return start.isBefore(dayEnd) &&
          session.endsAt.toLocal().isAfter(dayStart) &&
          session.outcome != SessionOutcome.skipped;
    }).length;
    final overdueCount = controller.tasks
        .where(
          (t) =>
              t.isOpen &&
              t.deadlineDate != null &&
              t.deadlineDate!.compareTo(today) < 0,
        )
        .length;
    final title = switch (controller.view) {
      WorkspaceView.today => tr('Today', '今天'),
      WorkspaceView.anytime => tr('Anytime', '随时'),
      WorkspaceView.all => tr('All tasks', '全部任务'),
      WorkspaceView.inbox => tr('Inbox', '收件箱'),
      WorkspaceView.upcoming => tr('Upcoming', '即将到来'),
      WorkspaceView.overdue => tr('Overdue', '已逾期'),
      WorkspaceView.waiting => tr('Waiting / On hold', '等待 / 搁置'),
      WorkspaceView.completed => tr('Completed', '已完成'),
      WorkspaceView.calendar => tr('Calendar', '日历'),
      WorkspaceView.habits => tr('Habits', '习惯'),
      WorkspaceView.goals => tr('Goals', '目标'),
      WorkspaceView.reports => tr('Reports', '统计报表'),
      WorkspaceView.contributors => tr('Contributors', '社区贡献'),
      WorkspaceView.saved =>
        controller.savedViews
                .where((item) => item.id == controller.scopeId)
                .firstOrNull
                ?.name ??
            tr('Saved view', '已保存视图'),
      WorkspaceView.category =>
        controller.categories
                .where((c) => c.id == controller.scopeId)
                .firstOrNull
                ?.name ??
            tr('Category', '分类'),
      WorkspaceView.project =>
        controller.projects
                .where((p) => p.id == controller.scopeId)
                .firstOrNull
                ?.name ??
            tr('Project', '项目'),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 26, 24, 16),
          child: LayoutBuilder(
            builder: (context, constraints) => Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 6,
              children: [
                SizedBox(
                  width: constraints.maxWidth < 700
                      ? constraints.maxWidth
                      : math.max(180, constraints.maxWidth - 430),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        tr(
                          '${items.length} ${items.length == 1 ? 'task' : 'tasks'}',
                          '${items.length} 项任务',
                        ),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                AboutViewButton(description: _viewDescription(controller.view)),
                PopupMenuButton<TaskSort>(
                  tooltip: tr('Sort tasks', '任务排序'),
                  onSelected: controller.setSort,
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: TaskSort.schedule,
                      child: Text(tr('Scheduled date', '计划日期')),
                    ),
                    PopupMenuItem(
                      value: TaskSort.priority,
                      child: Text(tr('Priority', '优先级')),
                    ),
                    PopupMenuItem(
                      value: TaskSort.title,
                      child: Text(tr('Title', '标题')),
                    ),
                    PopupMenuItem(
                      value: TaskSort.created,
                      child: Text(tr('Newest first', '最新创建优先')),
                    ),
                  ],
                  icon: const Icon(Icons.sort),
                ),
                IconButton(
                  key: const ValueKey('schedule-history-button'),
                  tooltip: tr('Schedule History', '重排历史'),
                  onPressed: _showHistory,
                  style: ButtonStyle(
                    foregroundColor: WidgetStateProperty.resolveWith((states) {
                      if (states.contains(WidgetState.disabled)) {
                        return Theme.of(context).colorScheme.onSurface
                            .withValues(alpha: 0.38);
                      }
                      return Theme.of(context).colorScheme.onSurfaceVariant;
                    }),
                    overlayColor: WidgetStateProperty.resolveWith((states) {
                      if (states.contains(WidgetState.hovered)) {
                        return Theme.of(context).colorScheme.onSurface
                            .withValues(alpha: 0.08);
                      }
                      if (states.contains(WidgetState.focused) ||
                          states.contains(WidgetState.pressed)) {
                        return Theme.of(context).colorScheme.onSurface
                            .withValues(alpha: 0.12);
                      }
                      return null;
                    }),
                  ),
                  icon: Icon(
                    Icons.restore_rounded,
                    semanticLabel: tr('Schedule History', '重排历史'),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: items.any((task) => task.isOpen)
                      ? () => _showSmart()
                      : null,
                  icon: const Icon(Icons.auto_fix_high),
                  label: Text(tr('Reschedule', '智能重排')),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _newTask,
                  icon: const Icon(Icons.add),
                  label: Text(tr('New task', '新建任务')),
                ),
              ],
            ),
          ),
        ),
        if (controller.view == WorkspaceView.today)
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 24, 16),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                Chip(
                  avatar: const Icon(Icons.today, size: 17),
                  label: Text(
                    tr(
                      '$today · ${items.length} planned tasks',
                      '$today · ${items.length} 项计划任务',
                    ),
                  ),
                ),
                ActionChip(
                  avatar: const Icon(Icons.event_outlined, size: 17),
                  label: Text(tr('$todayEvents events', '$todayEvents 项日程')),
                  onPressed: () => controller.navigate(WorkspaceView.calendar),
                ),
                ActionChip(
                  avatar: const Icon(Icons.schedule_outlined, size: 17),
                  label: Text(
                    tr(
                      '$todaySessions work sessions',
                      '$todaySessions 个工作时段',
                    ),
                  ),
                  onPressed: () => controller.navigate(WorkspaceView.calendar),
                ),
                if (overdueCount > 0)
                  ActionChip(
                    avatar: const Icon(Icons.warning_amber_rounded, size: 17),
                    label: Text(
                      tr(
                        '$overdueCount overdue deadline${overdueCount == 1 ? '' : 's'}',
                        '$overdueCount 项已逾期',
                      ),
                    ),
                    onPressed: () => controller.navigate(WorkspaceView.overdue),
                  ),
                if (controller.goals.any(
                  (goal) =>
                      !goal.archived &&
                      !goal.completed &&
                      goal.deadlineDate != null &&
                      goal.deadlineDate!.compareTo(
                            RecurrenceRule.shiftDate(today, 7),
                          ) <=
                          0,
                ))
                  ActionChip(
                    avatar: const Icon(Icons.flag_outlined, size: 17),
                    label: Text(tr('Goals due soon', '近期到期目标')),
                    onPressed: () => controller.navigate(WorkspaceView.goals),
                  ),
              ],
            ),
          ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.task_alt_outlined,
                        size: 42,
                        color: Theme.of(context).colorScheme.outline,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        controller.view == WorkspaceView.today
                            ? tr('No tasks planned for today', '今天暂无计划任务')
                            : tr('Nothing here yet', '这里还没有内容'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        controller.view == WorkspaceView.today
                            ? tr(
                                'Add a task or review today’s calendar.',
                                '添加一个任务，或查看今天的日历安排。',
                              )
                            : tr(
                                'Create a task or choose another view.',
                                '创建一个新任务，或切换到其他视图。',
                              ),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  itemCount: roots.length,
                  itemBuilder: (context, index) {
                    final task = roots[index];
                    final children = controller.tasks
                        .where(
                          (child) =>
                              controller.taskParents[child.id] == task.id,
                        )
                        .toList();
                    final expanded = _expandedTaskIds.contains(task.id);
                    return Column(
                      children: [
                        _taskRow(
                          controller,
                          task,
                          wide,
                          childCount: children.length,
                          expanded: expanded,
                        ),
                        if (expanded)
                          for (final child in children)
                            Padding(
                              padding: const EdgeInsets.only(left: 26),
                              child: _taskRow(controller, child, wide),
                            ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _taskRow(
    AppController controller,
    LifeTask task,
    bool wide, {
    int childCount = 0,
    bool expanded = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final done = task.status == TaskStatus.completed;
    final focusActive = controller.activeTimer?.taskId == task.id;
    final unmetPrerequisites = controller.unmetPrerequisites(task.id);
    final overdue =
        task.isOpen &&
        task.deadlineDate != null &&
        task.deadlineDate!.compareTo(localDate(DateTime.now())) < 0;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: focusActive
          ? scheme.primaryContainer.withValues(alpha: 0.7)
          : controller.selectedTaskId == task.id
          ? scheme.secondaryContainer.withValues(alpha: 0.55)
          : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          setState(() => creating = false);
          controller.select(task.id);
          if (!wide) _showNarrowEditor(task);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              if (childCount > 0)
                IconButton(
                  tooltip: expanded
                      ? tr('Collapse subtasks', '收起子任务')
                      : tr('Expand subtasks', '展开子任务'),
                  onPressed: () => setState(() {
                    if (expanded) {
                      _expandedTaskIds.remove(task.id);
                    } else {
                      _expandedTaskIds.add(task.id);
                    }
                  }),
                  icon: Icon(
                    expanded ? Icons.expand_more : Icons.chevron_right,
                  ),
                ),
              Tooltip(
                message: done
                    ? tr('Reopen task', '重新打开任务')
                    : tr('Complete task', '完成任务'),
                child: Checkbox(
                  value: done,
                  onChanged: (value) =>
                      _run(() => controller.setComplete(task, value ?? false)),
                ),
              ),
              Icon(
                iconForKey(
                  controller.iconForTask(task),
                  Icons.task_alt_outlined,
                ),
                size: 19,
                color: scheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        decoration: done ? TextDecoration.lineThrough : null,
                        color: done
                            ? scheme.onSurface.withValues(alpha: 0.55)
                            : null,
                      ),
                    ),
                    if (task.scheduledDate != null ||
                        task.deadlineDate != null ||
                        task.status == TaskStatus.inProgress ||
                        childCount > 0 ||
                        controller.checklistItems.any(
                          (item) => item.taskId == task.id,
                        ) ||
                        task.status == TaskStatus.waiting ||
                        task.status == TaskStatus.onHold ||
                        unmetPrerequisites.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            if (childCount > 0)
                              Text(
                                tr(
                                  'Subtasks ${controller.tasks.where((child) => controller.taskParents[child.id] == task.id && child.status == TaskStatus.completed).length}/$childCount',
                                  '子任务 ${controller.tasks.where((child) => controller.taskParents[child.id] == task.id && child.status == TaskStatus.completed).length}/$childCount',
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            if (controller.checklistItems.any(
                              (item) => item.taskId == task.id,
                            ))
                              Text(
                                tr(
                                  'Checklist ${controller.checklistItems.where((item) => item.taskId == task.id && item.done).length}/'
                                  '${controller.checklistItems.where((item) => item.taskId == task.id).length}',
                                  '检查项 ${controller.checklistItems.where((item) => item.taskId == task.id && item.done).length}/'
                                  '${controller.checklistItems.where((item) => item.taskId == task.id).length}',
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            if (focusActive ||
                                task.status == TaskStatus.inProgress)
                              Text(
                                focusActive
                                    ? tr('Focus running', '专注计时中')
                                    : tr('In progress', '进行中'),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.primary,
                                ),
                              ),
                            if (task.scheduledDate != null)
                              Text(
                                tr(
                                  'Plan ${task.scheduledDate}',
                                  '计划 ${task.scheduledDate}',
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            if (task.deadlineDate != null)
                              Text(
                                tr(
                                  'Due ${task.deadlineDate}',
                                  '截止 ${task.deadlineDate}',
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: overdue
                                      ? scheme.error
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                            if (task.status == TaskStatus.waiting ||
                                task.status == TaskStatus.onHold)
                              Text(
                                taskStatusLabel(task.status),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            if (unmetPrerequisites.isNotEmpty)
                              Tooltip(
                                message: tr(
                                  'Waiting for ${unmetPrerequisites.map((item) => item.title).join(', ')}',
                                  '等待前置任务：${unmetPrerequisites.map((item) => item.title).join('、')}',
                                ),
                                child: Text(
                                  tr(
                                    'Blocked by ${unmetPrerequisites.length}',
                                    '受 ${unmetPrerequisites.length} 项前置任务阻塞',
                                  ),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.error,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (task.priority >= 2)
                Icon(
                  Icons.flag_outlined,
                  size: 18,
                  color: task.priority == 3 ? scheme.error : scheme.primary,
                ),
              if (task.isOpen)
                IconButton(
                  tooltip: task.status == TaskStatus.inProgress
                      ? tr('Work or focus actions', '任务与专注操作')
                      : tr('Start task or focus', '开始任务或专注'),
                  onPressed: () => _quickStart(task),
                  icon: Icon(
                    focusActive ? Icons.timer : Icons.play_circle_outline,
                  ),
                ),
              PopupMenuButton<String>(
                tooltip: tr('Task actions', '任务操作'),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'edit', child: Text(tr('Edit', '编辑'))),
                  PopupMenuItem(
                    value: 'complete',
                    child: Text(
                      done ? tr('Reopen', '重新打开') : tr('Complete', '标记完成'),
                    ),
                  ),
                  if (task.isOpen)
                    PopupMenuItem(
                      value: 'reschedule',
                      child: Text(tr('Smart Reschedule', '智能重排')),
                    ),
                  PopupMenuItem(
                    value: 'archive',
                    child: Text(
                      task.recurrenceSeriesId == null
                          ? tr('Archive', '归档')
                          : tr('Archive occurrence', '归档本次任务'),
                    ),
                  ),
                  if (task.recurrenceSeriesId != null)
                    PopupMenuItem(
                      value: 'archiveSeries',
                      child: Text(tr('Archive entire series', '归档整个系列')),
                    ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      task.recurrenceSeriesId == null
                          ? tr('Delete', '删除')
                          : tr('Move occurrence to Trash', '将本次任务移入回收站'),
                    ),
                  ),
                  if (task.recurrenceSeriesId != null)
                    PopupMenuItem(
                      value: 'deleteSeries',
                      child: Text(
                        tr('Move entire series to Trash', '将整个系列移入回收站'),
                      ),
                    ),
                ],
                onSelected: (action) async {
                  if (action == 'edit') {
                    setState(() => creating = false);
                    controller.select(task.id);
                    if (!wide) _showNarrowEditor(task);
                  } else if (action == 'complete') {
                    _run(() => controller.setComplete(task, !done));
                  } else if (action == 'reschedule') {
                    _showSmart(taskIds: [task.id], scope: 'task:${task.id}');
                  } else if (action == 'archive') {
                    _run(() => controller.archiveTask(task));
                  } else if (action == 'archiveSeries') {
                    if (await _confirm(
                      tr('Archive entire series?', '归档整个系列？'),
                      tr(
                        'Hide every occurrence in this series? History is retained and the series can be restored.',
                        '隐藏此系列中的所有任务实例？历史记录会被保留，且随时可恢复整个系列。',
                      ),
                      confirmLabel: tr('Archive series', '归档系列'),
                    )) {
                      _run(() => controller.archiveSeries(task));
                    }
                  } else if (action == 'deleteSeries') {
                    if (await _confirm(
                      tr('Move entire series to Trash?', '将整个系列移入回收站？'),
                      tr(
                        'Every occurrence will be hidden. Restoring the series preserves its history.',
                        '此系列中的所有任务实例都将被隐藏。恢复该系列可保留其全部历史记录。',
                      ),
                    )) {
                      _run(() => controller.deleteSeries(task));
                    }
                  } else if (await _confirm(
                    tr('Delete task?', '删除任务？'),
                    tr(
                      'Move “${task.title}” to Trash? It can be restored with its history.',
                      '将“${task.title}”移入回收站？可连同历史记录一起恢复。',
                    ),
                  )) {
                    _run(() => controller.deleteTask(task.id));
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showNarrowEditor(LifeTask task) async {
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: SizedBox(
          width: math.min(520, MediaQuery.sizeOf(context).width - 48),
          height: math.min(620, MediaQuery.sizeOf(context).height - 64),
          child: TaskEditor(
            task: task,
            onSaved: () => Navigator.pop(context),
            onCancel: () => Navigator.pop(context),
          ),
        ),
      ),
    );
    if (mounted) ref.read(appControllerProvider).select(null);
  }
}
