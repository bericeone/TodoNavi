import 'dart:io';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../app/sound_service.dart';
import '../../data/app_database.dart';
import '../../data/life_repository.dart';
import '../../domain/appearance.dart';
import '../../domain/models.dart';
import '../../domain/navigation_request.dart';
import '../../domain/reminders.dart';
import '../calendar/event_editor.dart';
import '../calendar/session_editor.dart';
import '../reminders/navi_reminder_overlay.dart';
import '../../domain/widget_configuration.dart';
import '../../domain/recurrence.dart';
import '../../domain/time_tracking.dart';
import '../../domain/saved_views.dart';
import '../../domain/hotkeys.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../ai/ai_chat_panel.dart';
import '../ai/navi_stage.dart';
import '../calendar/calendar_view.dart';
import '../habits/habits_view.dart';
import '../goals/goals_view.dart';
import '../reports/reports_view.dart';
import '../shared/about_view_button.dart';
import '../time_tracking/time_tracking_dialog.dart';
import '../templates/templates_dialog.dart';
import '../search/advanced_search_dialog.dart';
import '../settings/backup_dialog.dart';
import '../settings/theme_dialog.dart';
import '../settings/settings_hub_dialog.dart';
import '../settings/widget_settings_page.dart';
import '../scheduling/smart_reschedule.dart';
import '../shared/icon_picker.dart';
import '../shared/event_color_picker.dart';
import '../shared/sidebar_items.dart';
import '../shared/liquid_glass.dart';
import '../shared/liquid_glass_menu.dart';
import '../shared/liquid_glass_nav.dart';
import '../shared/onetake_controls.dart';
import '../shared/onetake_motion.dart';
import '../shared/windows_window_chrome.dart';
import '../../theme/onetake_theme.dart';
import '../widget/native_widget_service.dart';
import 'task_editor.dart';
import 'sequence_dialog.dart';
import 'quick_search.dart';
import 'trash_dialog.dart';
import 'workspace_frosted_background.dart';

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

  static double sidebarWidthFor(double windowWidth, int preferredWidth) =>
      windowWidth < 760 ? 190 : preferredWidth.toDouble();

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
  WorkspaceView.project => tr('Tasks assigned to this project.', '归属于此项目的任务。'),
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
  int _navDirection = 1;

  int _sidebarRank(
    AppController controller,
    WorkspaceView view,
    String? scopeId,
  ) {
    final mainIndex = controller.sidebarOrder.indexOf(view);
    if (mainIndex >= 0) return mainIndex;
    var offset = controller.sidebarOrder.length;
    for (final category in controller.categories) {
      if (view == WorkspaceView.category && scopeId == category.id) {
        return offset;
      }
      offset++;
      for (final project in controller.projects.where(
        (p) => p.categoryId == category.id,
      )) {
        if (view == WorkspaceView.project && scopeId == project.id) {
          return offset;
        }
        offset++;
      }
    }
    for (final savedView in controller.savedViews) {
      if (view == WorkspaceView.saved && scopeId == savedView.id) {
        return offset;
      }
      offset++;
    }
    if (view == WorkspaceView.reports) return offset;
    return offset + 1;
  }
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
          content: Text(tr('Cannot open widget item: $e', '无法打开小组件条目：$e')),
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
          throw UserFacingStateError(
            tr('Task is no longer available', '该任务已不可用'),
          );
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
            throw UserFacingStateError(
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
            throw UserFacingStateError(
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
            content: Text(tr('Cannot open widget item: $e', '无法打开小组件条目：$e')),
          ),
        );
      }
    } finally {
      navigating = false;
    }
  }

  void _openReminderItem(ReminderItem item) {
    final controller = ref.read(appControllerProvider);
    switch (item.kind) {
      case ReminderKind.task:
      case ReminderKind.session:
        if (item.sourceId != null) {
          receiveNavigation(
            NavigationRequest(kind: 'task', id: item.sourceId!).encode(),
          );
        }
      case ReminderKind.event:
        if (item.sourceId != null) {
          final day =
              item.nominalDate ??
              localDate(
                (item.eventStartsAtUtc ?? item.scheduledAtUtc).toLocal(),
              );
          receiveNavigation(
            NavigationRequest(
              kind: 'event',
              id: item.sourceId!,
              day: day,
              nominalDate: item.nominalDate,
            ).encode(),
          );
        }
      case ReminderKind.habitInterval:
      case ReminderKind.habitFixed:
        controller.navigate(WorkspaceView.habits);
      case ReminderKind.dailyDue:
        final today = localDate(DateTime.now());
        final hasOverdue = controller.tasks.any(
          (t) =>
              t.isOpen &&
              t.deadlineDate != null &&
              t.deadlineDate!.compareTo(today) < 0,
        );
        controller.navigate(
          hasOverdue ? WorkspaceView.overdue : WorkspaceView.today,
        );
      case ReminderKind.dailySummary:
        controller.navigate(WorkspaceView.today);
      case ReminderKind.preview:
        break;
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
                'TodoNavi has started with an empty profile. Your older Life Manager data has not been opened or changed. You can review a verified import before choosing whether to replace this empty profile.',
                'TodoNavi 已使用空白配置启动。您旧版的 Life Manager 数据尚未被打开或修改。您可以先预览并校验导入内容，再决定是否替换当前空白配置。',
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
            'TodoNavi stores this user’s tasks and settings in the '
                'per-user data folder. Updating or reinstalling the app keeps this '
                'profile. A different OS user starts with an empty profile.\n\n'
                'Database: ${file.path}\n\n'
                'To move data to another computer, use Settings > Backups & Cloud and Export. '
                'This screen does not change any records.',
            'TodoNavi 将当前系统用户的任务和设置保存在用户专属数据文件夹中。'
                '更新或重新安装应用都会保留此配置档案；其他系统用户登录时将使用独立的空白配置。\n\n'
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
          SnackBar(
            content: Text(failureMessage(error, 'Action failed.', '操作失败。')),
          ),
        );
      }
    }
  }

  Future<String?> _nameDialog(String title, {String initial = ''}) async {
    var name = initial;
    return showOnetakeDialog<String>(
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
          OnetakePressScale(
            child: FilledButton(
              onPressed: () => Navigator.pop(context, name.trim()),
              child: Text(tr('Save', '保存')),
            ),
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
    SoundService.instance.play(AppSound.naviWatchOut);
    final effectiveConfirmLabel = confirmLabel ?? tr('Delete', '删除');
    return await showOnetakeDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Cancel', '取消')),
              ),
              OnetakePressScale(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(effectiveConfirmLabel),
                ),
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
    await showOnetakeDialog<bool>(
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

  Future<void> _showHistory() => showOnetakeDialog<void>(
    context: context,
    builder: (_) => const ScheduleHistoryDialog(),
  );

  Future<void> _showSearch() => showOnetakeDialog<void>(
    context: context,
    builder: (_) => const QuickSearchDialog(),
  );

  Future<void> _showTemplates() => showOnetakeDialog<void>(
    context: context,
    builder: (_) => const TemplatesDialog(),
  );

  Future<void> _showArchiveTrash() => showOnetakeDialog<void>(
    context: context,
    builder: (_) => const ArchiveTrashDialog(),
  );

  Future<void> _showAdvancedSearch([SavedView? savedView]) =>
      showOnetakeDialog<void>(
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
                          child: Text(tr('Open requested item', '打开请求的条目')),
                        ),
                        IconButton(
                          tooltip: tr('Dismiss navigation request', '忽略打开请求'),
                          onPressed: () =>
                              setState(() => pendingNavigation = null),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                ),
          body: NaviStageHost(
            inAiView: controller.view == WorkspaceView.ai,
            child: Stack(
              fit: StackFit.expand,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                final wide = constraints.maxWidth >= 1050;
                final editor = creating || controller.selectedTask != null;
                final topInset = WindowsWindowChrome.topInsetOf(context);
                final backgroundBrightness = switch (controller.theme) {
                  ThemeModePreference.light => Brightness.light,
                  ThemeModePreference.dark => Brightness.dark,
                  ThemeModePreference.system =>
                    MediaQuery.platformBrightnessOf(context),
                };
                return Row(
                  children: [
                    SizedBox(
                      width: Workspace.sidebarWidthFor(
                        constraints.maxWidth,
                        controller.customization.sidebarWidth,
                      ),
                      child: _sidebar(controller),
                    ),
                    VerticalDivider(
                      width: 1,
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    Expanded(
                      child: WorkspaceFrostedBackground(
                        palette: backgroundBrightness == Brightness.dark
                            ? controller.customization.dark
                            : controller.customization.light,
                        brightness: backgroundBrightness,
                        child: Padding(
                          padding: EdgeInsets.only(top: topInset),
                          child: OnetakeViewTransition(
                            direction: _navDirection,
                            child: KeyedSubtree(
                              key: ValueKey(
                                '${controller.view.name}:${controller.scopeId ?? ''}',
                              ),
                              child: _mainPanel(controller, wide),
                            ),
                          ),
                        ),
                      ),
                    ),
                    OnetakeInspectorReveal(
                      visible: wide && editor,
                      width: (constraints.maxWidth >= 1200 ? 440 : 370) + 1,
                      child: (wide && editor)
                          ? Row(
                              children: [
                                VerticalDivider(
                                  width: 1,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .outlineVariant,
                                ),
                                Expanded(
                                  child: Material(
                                    color: OnetakeTheme.of(context).deepSurface,
                                    child: Padding(
                                      padding: EdgeInsets.only(top: topInset),
                                      child: OnetakeViewTransition(
                                        slideOffset: const Offset(0.03, 0),
                                        beginScale: 0.985,
                                        child: TaskEditor(
                                          key: ValueKey(
                                            creating
                                                ? 'new'
                                                : controller.selectedTask!.id,
                                          ),
                                          task: creating
                                              ? null
                                              : controller.selectedTask,
                                          initialScheduled: creating
                                              ? newTaskInitialDate
                                              : null,
                                          onSaved: _closeEditor,
                                          onCancel: _closeEditor,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                );
              },
                ),
                Positioned.fill(
                  child: NaviReminderOverlay(
                    onOpenReminder: _openReminderItem,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  int? _sidebarCount(AppController controller, WorkspaceView view) {
    final today = localDate(DateTime.now());
    return switch (view) {
      WorkspaceView.today =>
        controller.tasks
            .where((t) => t.isOpen && t.scheduledDate == today)
            .length,
      WorkspaceView.all => controller.tasks.where((t) => t.isOpen).length,
      WorkspaceView.inbox =>
        controller.tasks
            .where(
              (t) => t.isOpen && t.categoryId == null && t.projectId == null,
            )
            .length,
      WorkspaceView.overdue =>
        controller.tasks
            .where(
              (t) =>
                  t.isOpen &&
                  t.deadlineDate != null &&
                  t.deadlineDate!.compareTo(today) < 0,
            )
            .length,
      _ => null,
    };
  }

  Widget _sidebar(AppController controller) {
    final ot = OnetakeTheme.of(context);
    return Material(
      color: ot.deepSurface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (controller.activeTimer case final run?)
            Container(
              margin: const EdgeInsets.fromLTRB(10, 10, 10, 0),
              decoration: BoxDecoration(
                color: ot.cardSurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: ot.hairline),
                boxShadow: ot.cardShadows,
              ),
              child: Material(
                type: MaterialType.transparency,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 2,
                  ),
                leading: run.needsReview(DateTime.now())
                    ? Icon(Icons.warning_amber_rounded, color: ot.warning)
                    : Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: ot.accent,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: ot.accentGlow,
                              blurRadius: 0,
                              spreadRadius: 4,
                            ),
                          ],
                        ),
                      ),
                title: Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      formatWorkClock(
                        TimeEntry.distinctDuration(
                          controller.timeEntries.where(
                            (entry) => entry.timerRunId == run.id,
                          ),
                          run.needsReview(DateTime.now())
                              ? run.lastSeenAt
                              : DateTime.now(),
                        ),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ot.monoStyle.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: ot.ink,
                      ),
                    ),
                    Text(
                      run.needsReview(DateTime.now())
                          ? tr('Review', '待确认')
                          : run.state == TimerState.running
                          ? tr('Running', '计时中')
                          : tr('Paused', '已暂停'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: run.needsReview(DateTime.now())
                            ? ot.warning
                            : ot.accent,
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  controller.tasks
                          .where((task) => task.id == run.taskId)
                          .map((task) => task.title)
                          .firstOrNull ??
                      tr('Deleted task', '已删除的任务'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: ot.mute),
                ),
                onTap: run.taskId == null
                    ? null
                    : () => _showActiveTimer(run.taskId!),
                trailing: run.needsReview(DateTime.now())
                    ? null
                    : LiquidGlassMenuButton<String>(
                        tooltip: tr('Timer controls', '计时器控制'),
                        bareIcon: true,
                        iconButtonSize: 32,
                        onSelected: (value) => _run(
                          () => value == 'stop'
                              ? controller.stopTimer()
                              : run.state == TimerState.running
                              ? controller.pauseTimer()
                              : controller.resumeTimer(),
                        ),
                        itemBuilder: (_) => [
                          LiquidGlassMenuItem(
                            value: 'toggle',
                            icon: run.state == TimerState.running
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            label: run.state == TimerState.running
                                ? tr('Pause', '暂停')
                                : tr('Resume', '继续'),
                          ),
                          LiquidGlassMenuItem(
                            value: 'stop',
                            icon: Icons.stop_rounded,
                            label: tr('Stop', '停止'),
                            danger: true,
                          ),
                        ],
                      ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 10, 12),
            child: Row(
              children: [
                const NaviHomePerch(size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'TodoNavi',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16.5,
                      letterSpacing: -0.35,
                      color: ot.ink,
                    ),
                  ),
                ),
                LiquidGlassIconButton(
                  size: 34,
                  tooltip: Theme.of(context).brightness == Brightness.dark
                      ? tr('Switch to Light Mode', '切换至浅色模式（暖案浅）')
                      : tr('Switch to Dark Mode', '切换至深色模式（暖案炭黑）'),
                  onPressed: () {
                    final isDark =
                        Theme.of(context).brightness == Brightness.dark;
                    _run(
                      () => controller.setTheme(
                        isDark
                            ? ThemeModePreference.light
                            : ThemeModePreference.dark,
                      ),
                    );
                  },
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    transitionBuilder: (child, animation) {
                      final spring = CurvedAnimation(
                        parent: animation,
                        curve: OnetakeSpringCurve.snappyBounce,
                      );
                      return RotationTransition(
                        turns: Tween<double>(
                          begin: 0.85,
                          end: 1.0,
                        ).animate(spring),
                        child: ScaleTransition(
                          scale: Tween<double>(
                            begin: 0.78,
                            end: 1.0,
                          ).animate(spring),
                          child: FadeTransition(
                            opacity: CurvedAnimation(
                              parent: animation,
                              curve: Curves.easeOutCubic,
                            ),
                            child: child,
                          ),
                        ),
                      );
                    },
                    child: Icon(
                      Theme.of(context).brightness == Brightness.dark
                          ? Icons.light_mode_outlined
                          : Icons.dark_mode_outlined,
                      key: ValueKey(Theme.of(context).brightness),
                      size: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                LiquidGlassIconButton(
                  size: 34,
                  tooltip: tr('Archive and Trash', '归档与回收站'),
                  onPressed: _showArchiveTrash,
                  icon: const Icon(Icons.archive_outlined, size: 18),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                LiquidGlassNavTrack(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final view in controller.sidebarOrder)
                        _nav(
                          controller,
                          view,
                          sidebarName(view),
                          sidebarIcon(view),
                          count: _sidebarCount(controller, view),
                        ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: Text(
                          tr('CATEGORIES', '分类'),
                          style: ot.monoStyle.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.9,
                            color: ot.mute,
                          ),
                        ),
                      ),
                    ),
                    LiquidGlassIconButton(
                      size: 30,
                      bare: true,
                      tooltip: tr('Add category', '添加分类'),
                      icon: const Icon(Icons.add, size: 17),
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
                      tr('Organize tasks with categories', '使用分类整理你的任务'),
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
                    trailing: LiquidGlassMenuButton<String>(
                      tooltip: tr('Category actions', '分类操作'),
                      bareIcon: true,
                      iconButtonSize: 30,
                      itemBuilder: (_) => [
                        LiquidGlassMenuItem(
                          value: 'project',
                          icon: Icons.create_new_folder_outlined,
                          label: tr('Add project', '添加项目'),
                        ),
                        LiquidGlassMenuItem(
                          value: 'rename',
                          icon: Icons.drive_file_rename_outline,
                          label: tr('Rename', '重命名'),
                        ),
                        LiquidGlassMenuItem(
                          value: 'event-color',
                          icon: Icons.palette_outlined,
                          label: tr('Default event color', '默认日程颜色'),
                        ),
                        LiquidGlassMenuItem(
                          value: 'icon',
                          icon: Icons.emoji_symbols_outlined,
                          label: tr('Change icon', '更换图标'),
                        ),
                        const LiquidGlassMenuDivider(),
                        LiquidGlassMenuItem(
                          value: 'delete',
                          icon: Icons.delete_outline,
                          label: tr('Delete', '删除'),
                          danger: true,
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
                        trailing: LiquidGlassMenuButton<String>(
                          tooltip: tr('Project actions', '项目操作'),
                          bareIcon: true,
                          iconButtonSize: 30,
                          itemBuilder: (_) => [
                            LiquidGlassMenuItem(
                              value: 'template',
                              icon: Icons.copy_all_outlined,
                              label: tr('Save as template', '保存为模板'),
                            ),
                            LiquidGlassMenuItem(
                              value: 'rename',
                              icon: Icons.drive_file_rename_outline,
                              label: tr('Rename', '重命名'),
                            ),
                            LiquidGlassMenuItem(
                              value: 'icon',
                              icon: Icons.emoji_symbols_outlined,
                              label: tr('Change icon', '更换图标'),
                            ),
                            const LiquidGlassMenuDivider(),
                            LiquidGlassMenuItem(
                              value: 'delete',
                              icon: Icons.delete_outline,
                              label: tr('Delete', '删除'),
                              danger: true,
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
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: Text(
                          tr('SAVED VIEWS', '已保存视图'),
                          style: ot.monoStyle.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.9,
                            color: ot.mute,
                          ),
                        ),
                      ),
                    ),
                    LiquidGlassIconButton(
                      size: 30,
                      bare: true,
                      tooltip: tr('Create saved view', '新建已保存视图'),
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) =>
                            const AdvancedSearchDialog(creatingSavedView: true),
                      ),
                      icon: const Icon(Icons.add, size: 17),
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
                    trailing: LiquidGlassMenuButton<String>(
                      tooltip: tr('Saved view actions', '已保存视图操作'),
                      bareIcon: true,
                      iconButtonSize: 30,
                      itemBuilder: (_) => [
                        LiquidGlassMenuItem(
                          value: 'edit',
                          icon: Icons.tune_outlined,
                          label: tr('Edit filters', '编辑筛选条件'),
                        ),
                        LiquidGlassMenuItem(
                          value: 'delete',
                          icon: Icons.delete_outline,
                          label: tr('Delete view', '删除视图'),
                          danger: true,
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
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
            child: LiquidGlassDock(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LiquidGlassIconButton(
                      size: 36,
                      bare: true,
                      tooltip: tr(
                        'Quick Search (${controller.hotkeys.bindings[HotkeyAction.quickSearch]!.display})',
                        '快速搜索 (${controller.hotkeys.bindings[HotkeyAction.quickSearch]!.display})',
                      ),
                      onPressed: _showSearch,
                      icon: const Icon(Icons.search_outlined, size: 19),
                    ),
                    const SizedBox(width: 4),
                    LiquidGlassIconButton(
                      size: 36,
                      bare: true,
                      tooltip: tr('Advanced search', '高级搜索'),
                      onPressed: () => _showAdvancedSearch(),
                      icon: const Icon(Icons.manage_search_outlined, size: 19),
                    ),
                    const SizedBox(width: 4),
                    LiquidGlassIconButton(
                      size: 36,
                      bare: true,
                      tooltip: tr('Task sequences', '任务序列'),
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => const SequenceDialog(),
                      ),
                      icon: const Icon(Icons.format_list_numbered, size: 19),
                    ),
                    const SizedBox(width: 4),
                    LiquidGlassIconButton(
                      size: 36,
                      bare: true,
                      tooltip: tr('Templates', '模板'),
                      onPressed: _showTemplates,
                      icon: const Icon(Icons.copy_all_outlined, size: 19),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
            child: LiquidGlassMenuButton<String>(
              tooltip: nativeWidget.isAvailable
                  ? Platform.isMacOS ? tr('Mac floating windows', 'Mac 桌面悬浮窗') : tr('Native Windows widget', 'Windows 原生小组件')
                  : tr(
                      'Native widget companion is unavailable in this build',
                      '当前构建版本未包含原生小组件配套程序',
                    ),
              enabled: nativeWidget.isAvailable,
              minWidth: 210,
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
                LiquidGlassMenuItem(
                  value: 'show',
                  icon: Icons.visibility_outlined,
                  label: tr('Show widget', '显示小组件'),
                ),
                LiquidGlassMenuItem(
                  value: 'hide',
                  icon: Icons.visibility_off_outlined,
                  label: tr('Hide widget', '隐藏小组件'),
                ),
                const LiquidGlassMenuDivider(),
                LiquidGlassMenuItem(
                  value: 'today',
                  icon: Icons.today_outlined,
                  label: tr('Show Today', '显示“今天”'),
                ),
                LiquidGlassMenuItem(
                  value: 'inbox',
                  icon: Icons.inbox_outlined,
                  label: tr('Show Inbox', '显示“收件箱”'),
                ),
                LiquidGlassMenuItem(
                  value: 'all',
                  icon: Icons.checklist_outlined,
                  label: tr('Show All Tasks', '显示“全部任务”'),
                ),
                LiquidGlassMenuItem(
                  value: 'upcoming',
                  icon: Icons.upcoming_outlined,
                  label: tr('Show Upcoming', '显示“即将到来”'),
                ),
                const LiquidGlassMenuDivider(),
                LiquidGlassMenuItem(
                  value: 'close',
                  icon: Icons.power_settings_new_rounded,
                  label: tr('Close widget', '关闭小组件'),
                  danger: true,
                ),
              ],
              triggerBuilder: (context, open, openMenu) => LiquidGlassRowButton(
                enabled: nativeWidget.isAvailable,
                active: open,
                onTap: nativeWidget.isAvailable ? openMenu : null,
                leading: const Icon(Icons.widgets_outlined),
                title: Text(Platform.isMacOS ? tr('Floating windows', '桌面悬浮窗') : tr('Windows widget', 'Windows 小组件')),
                trailing: AnimatedRotation(
                  turns: open ? 0.5 : 0.0,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: LiquidSpringCurve.buttonRebound,
                  child: const Icon(Icons.expand_more),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
            child: LiquidGlassRowButton(
              leading: const Icon(Icons.settings_outlined),
              title: Text(tr('Settings', '设置')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showOnetakeDialog<void>(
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
    int? count,
  }) {
    final ot = OnetakeTheme.of(context);
    final active = controller.view == view && controller.scopeId == id;
    final effectiveTrailing =
        trailing ??
        (count != null && count > 0
            ? Text(
                '$count',
                style: ot.monoStyle.copyWith(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? ot.ink : ot.mute,
                ),
              )
            : null);
    return OnetakeSelectableTile(
      key: ValueKey((view, id)),
      selected: active,
      leadingIcon: icon,
      title: title,
      trailing: effectiveTrailing,
      onTap: () {
        final prevRank = _sidebarRank(
          controller,
          controller.view,
          controller.scopeId,
        );
        final nextRank = _sidebarRank(controller, view, id);
        setState(() {
          creating = false;
          if (nextRank != prevRank) {
            _navDirection = nextRank > prevRank ? 1 : -1;
          }
        });
        controller.navigate(view, id: id);
      },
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
    if (controller.view == WorkspaceView.ai) {
      return AiChatPanel(
        onOpenSettings: () => showOnetakeDialog<void>(
          context: context,
          builder: (_) => SettingsHubDialog(
            nativeWidget: nativeWidget,
            showDataProfile: _showDataProfile,
            openAi: true,
          ),
        ),
      );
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
      WorkspaceView.ai => tr('AI Assistant', 'AI 助手'),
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
              spacing: 8,
              runSpacing: 8,
              children: [
                SizedBox(
                  width: constraints.maxWidth < 700
                      ? constraints.maxWidth
                      : math.max(180, constraints.maxWidth - 440),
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
                        style: OnetakeTheme.of(context).monoStyle.copyWith(
                          fontSize: 13,
                          color: OnetakeTheme.of(context).mute,
                        ),
                      ),
                    ],
                  ),
                ),
                AboutViewButton(description: _viewDescription(controller.view)),
                LiquidGlassMenuButton<TaskSort>(
                  tooltip: tr('Sort tasks', '任务排序'),
                  iconButtonSize: 36,
                  preferRightAlign: true,
                  onSelected: controller.setSort,
                  itemBuilder: (_) => [
                    LiquidGlassMenuItem(
                      value: TaskSort.schedule,
                      icon: Icons.event_outlined,
                      label: tr('Scheduled date', '计划日期'),
                      selected: controller.sort == TaskSort.schedule,
                    ),
                    LiquidGlassMenuItem(
                      value: TaskSort.priority,
                      icon: Icons.flag_outlined,
                      label: tr('Priority', '优先级'),
                      selected: controller.sort == TaskSort.priority,
                    ),
                    LiquidGlassMenuItem(
                      value: TaskSort.title,
                      icon: Icons.sort_by_alpha_rounded,
                      label: tr('Title', '标题'),
                      selected: controller.sort == TaskSort.title,
                    ),
                    LiquidGlassMenuItem(
                      value: TaskSort.created,
                      icon: Icons.schedule_outlined,
                      label: tr('Newest first', '最新创建优先'),
                      selected: controller.sort == TaskSort.created,
                    ),
                  ],
                  icon: const Icon(Icons.sort),
                ),
                LiquidGlassSurface(
                  blurSigma: 14.0,
                  elevation: 0.65,
                  child: IconButton(
                    key: const ValueKey('schedule-history-button'),
                    tooltip: tr('Schedule History', '重排历史'),
                    onPressed: _showHistory,
                    constraints: const BoxConstraints.tightFor(
                      width: 36,
                      height: 36,
                    ),
                    padding: EdgeInsets.zero,
                    iconSize: 18.5,
                    style: ButtonStyle(
                      foregroundColor: WidgetStateProperty.resolveWith((
                        states,
                      ) {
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
                ),
                LiquidGlassButton(
                  tone: LiquidGlassTone.clear,
                  onPressed: items.any((task) => task.isOpen)
                      ? () => _showSmart()
                      : null,
                  icon: Icons.auto_fix_high,
                  label: tr('Reschedule', '智能重排'),
                ),
                LiquidGlassButton(
                  tone: LiquidGlassTone.primary,
                  onPressed: _newTask,
                  icon: Icons.add,
                  label: tr('New task', '新建任务'),
                ),
              ],
            ),
          ),
        ),
        if (controller.view == WorkspaceView.today)
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 24, 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OnetakeMetricPill(
                  dotColor: OnetakeTheme.of(context).accent,
                  count: today,
                  label: tr(
                    '· ${items.length} planned tasks',
                    '· ${items.length} 项计划任务',
                  ),
                ),
                OnetakeMetricPill(
                  icon: Icons.event_outlined,
                  count: '$todayEvents',
                  label: tr('events', '项日程'),
                  onPressed: () => controller.navigate(WorkspaceView.calendar),
                ),
                OnetakeMetricPill(
                  icon: Icons.schedule_outlined,
                  count: '$todaySessions',
                  label: tr('work sessions', '个工作时段'),
                  onPressed: () => controller.navigate(WorkspaceView.calendar),
                ),
                if (overdueCount > 0)
                  OnetakeMetricPill(
                    dotColor: OnetakeTheme.of(context).error,
                    tone: OnetakePillTone.danger,
                    count: '$overdueCount',
                    label: tr(
                      'overdue deadline${overdueCount == 1 ? '' : 's'}',
                      '项已逾期',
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
                  OnetakeMetricPill(
                    icon: Icons.flag_outlined,
                    tone: OnetakePillTone.accent,
                    label: tr('Goals due soon', '近期到期目标'),
                    onPressed: () => controller.navigate(WorkspaceView.goals),
                  ),
              ],
            ),
          ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 420),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: 30,
                      ),
                      decoration: BoxDecoration(
                        color: OnetakeTheme.of(context).cardSurface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: OnetakeTheme.of(context).hairline,
                        ),
                        boxShadow: OnetakeTheme.of(context).cardShadows,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: OnetakeTheme.of(context).accentSoft,
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: OnetakeTheme.of(context).accent
                                    .withValues(alpha: 0.25),
                              ),
                            ),
                            child: Icon(
                              Icons.task_alt_outlined,
                              size: 24,
                              color: OnetakeTheme.of(context).accent,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            controller.view == WorkspaceView.today
                                ? tr('No tasks planned for today', '今天暂无计划任务')
                                : tr('Nothing here yet', '这里还没有内容'),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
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
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 18),
                          LiquidGlassButton(
                            tone: LiquidGlassTone.primary,
                            onPressed: _newTask,
                            icon: Icons.add,
                            label: tr('Create your first task', '创建第一项任务'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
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
                    final isFirst = index == 0;
                    final isLast = index == roots.length - 1;
                    final ot = OnetakeTheme.of(context);
                    return OnetakeStaggeredEntry(
                      key: ValueKey('row:${controller.view.name}:${task.id}'),
                      index: index,
                      child: Container(
                        decoration: BoxDecoration(
                          color: ot.cardSurface,
                          borderRadius: BorderRadius.vertical(
                            top: isFirst
                                ? const Radius.circular(15)
                                : Radius.zero,
                            bottom: isLast
                                ? const Radius.circular(15)
                                : Radius.zero,
                          ),
                          border: Border(
                            top: BorderSide(color: ot.hairline),
                            left: BorderSide(color: ot.hairline),
                            right: BorderSide(color: ot.hairline),
                            bottom: isLast
                                ? BorderSide(color: ot.hairline)
                                : BorderSide.none,
                          ),
                          boxShadow: isLast ? ot.cardShadows : const [],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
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
                                Container(
                                  decoration: BoxDecoration(
                                    border: Border(
                                      top: BorderSide(
                                        color: ot.hairline.withValues(
                                          alpha: 0.7,
                                        ),
                                      ),
                                    ),
                                  ),
                                  padding: const EdgeInsets.only(left: 28),
                                  child: _taskRow(controller, child, wide),
                                ),
                          ],
                        ),
                      ),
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
    final ot = OnetakeTheme.of(context);
    final done = task.status == TaskStatus.completed;
    final focusActive = controller.activeTimer?.taskId == task.id;
    final selected = controller.selectedTaskId == task.id;
    final unmetPrerequisites = controller.unmetPrerequisites(task.id);
    final overdue =
        task.isOpen &&
        task.deadlineDate != null &&
        task.deadlineDate!.compareTo(localDate(DateTime.now())) < 0;
    final checklistTotal = controller.checklistItems
        .where((item) => item.taskId == task.id)
        .length;
    final checklistDone = checklistTotal == 0
        ? 0
        : controller.checklistItems
              .where((item) => item.taskId == task.id && item.done)
              .length;
    final completedChildren = childCount == 0
        ? 0
        : controller.tasks
              .where(
                (child) =>
                    controller.taskParents[child.id] == task.id &&
                    child.status == TaskStatus.completed,
              )
              .length;

    final reduced = MediaQuery.disableAnimationsOf(context);
    return OnetakeInteractiveRow(
      selected: selected,
      focusActive: focusActive,
      onTap: () {
        setState(() => creating = false);
        controller.select(task.id);
        if (!wide) _showNarrowEditor(task);
      },
      builder: (context, hovered) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            if (childCount > 0)
              OnetakePressScale(
                scaleDown: 0.92,
                hoverScale: 1.05,
                child: IconButton(
                  visualDensity: VisualDensity.compact,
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
                  icon: AnimatedRotation(
                    turns: expanded ? 0.25 : 0.0,
                    duration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    curve: OnetakeSpringCurve.snappyBounce,
                    child: Icon(Icons.chevron_right, size: 19, color: ot.mute),
                  ),
                ),
              ),
            Tooltip(
              message: done
                  ? tr('Reopen task', '重新打开任务')
                  : tr('Complete task', '完成任务'),
              child: OnetakeCheckbox(
                value: done,
                onChanged: (value) =>
                    _run(() => controller.setComplete(task, value ?? false)),
              ),
            ),
            const SizedBox(width: 4),
            AnimatedScale(
              scale: (!reduced && hovered) ? 1.08 : 1.0,
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: OnetakeSpringCurve.snappyBounce,
              child: Icon(
                iconForKey(
                  controller.iconForTask(task),
                  Icons.task_alt_outlined,
                ),
                size: 17,
                color: focusActive
                    ? ot.accent
                    : done
                    ? ot.mute.withValues(alpha: 0.5)
                    : hovered
                    ? ot.ink
                    : ot.mute,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AnimatedPadding(
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: OnetakeSpringCurve.snappyBounce,
                padding: EdgeInsets.only(left: (!reduced && hovered) ? 2.5 : 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.1,
                        decoration: done ? TextDecoration.lineThrough : null,
                        decorationColor: ot.hairlineStrong,
                        color: done ? ot.mute : ot.ink,
                      ),
                    ),
                    if (task.scheduledDate != null ||
                        task.deadlineDate != null ||
                        task.status == TaskStatus.inProgress ||
                        focusActive ||
                        childCount > 0 ||
                        checklistTotal > 0 ||
                        task.status == TaskStatus.waiting ||
                        task.status == TaskStatus.onHold ||
                        unmetPrerequisites.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (focusActive ||
                                task.status == TaskStatus.inProgress)
                              OnetakeMetaTag(
                                text: focusActive
                                    ? tr('Focus running', '专注计时中')
                                    : tr('In progress', '进行中'),
                                tone: OnetakePillTone.accent,
                                mono: false,
                              ),
                            if (childCount > 0)
                              OnetakeMetaTag(
                                text: tr(
                                  'Subtasks $completedChildren/$childCount',
                                  '子任务 $completedChildren/$childCount',
                                ),
                                emphasized: hovered,
                              ),
                            if (checklistTotal > 0)
                              OnetakeMetaTag(
                                text: tr(
                                  'Checklist $checklistDone/$checklistTotal',
                                  '检查项 $checklistDone/$checklistTotal',
                                ),
                                emphasized: hovered,
                              ),
                            if (task.scheduledDate != null)
                              OnetakeMetaTag(
                                text: tr(
                                  'Plan ${task.scheduledDate}',
                                  '计划 ${task.scheduledDate}',
                                ),
                                emphasized: hovered,
                              ),
                            if (task.deadlineDate != null)
                              OnetakeMetaTag(
                                text: tr(
                                  'Due ${task.deadlineDate}',
                                  '截止 ${task.deadlineDate}',
                                ),
                                tone: overdue
                                    ? OnetakePillTone.danger
                                    : OnetakePillTone.neutral,
                                emphasized: hovered,
                              ),
                            if (task.status == TaskStatus.waiting ||
                                task.status == TaskStatus.onHold)
                              OnetakeMetaTag(
                                text: taskStatusLabel(task.status),
                                mono: false,
                                emphasized: hovered,
                              ),
                            if (unmetPrerequisites.isNotEmpty)
                              Tooltip(
                                message: tr(
                                  'Waiting for ${unmetPrerequisites.map((item) => item.title).join(', ')}',
                                  '等待前置任务：${unmetPrerequisites.map((item) => item.title).join('、')}',
                                ),
                                child: OnetakeMetaTag(
                                  text: tr(
                                    'Blocked by ${unmetPrerequisites.length}',
                                    '受 ${unmetPrerequisites.length} 项前置任务阻塞',
                                  ),
                                  tone: OnetakePillTone.danger,
                                  mono: false,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (task.priority >= 2)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: task.priority == 3 ? ot.error : ot.accent,
                  ),
                ),
              ),
            if (task.isOpen)
              LiquidGlassIconButton(
                size: 34,
                bare: true,
                active: focusActive,
                tooltip: task.status == TaskStatus.inProgress
                    ? tr('Work or focus actions', '任务与专注操作')
                    : tr('Start task or focus', '开始任务或专注'),
                onPressed: () => _quickStart(task),
                icon: Icon(
                  focusActive ? Icons.timer : Icons.play_circle_outline,
                  size: 19,
                  color: focusActive
                      ? ot.accent
                      : hovered
                      ? ot.ink
                      : ot.mute,
                ),
              ),
            LiquidGlassMenuButton<String>(
              tooltip: tr('Task actions', '任务操作'),
              bareIcon: true,
              iconButtonSize: 34,
              preferRightAlign: true,
              icon: Icon(
                Icons.more_vert,
                size: 18,
                color: hovered ? ot.ink : ot.mute,
              ),
              itemBuilder: (_) => [
                LiquidGlassMenuItem(
                  value: 'edit',
                  icon: Icons.edit_outlined,
                  label: tr('Edit', '编辑'),
                ),
                LiquidGlassMenuItem(
                  value: 'complete',
                  icon: done
                      ? Icons.replay_outlined
                      : Icons.check_circle_outline,
                  label: done ? tr('Reopen', '重新打开') : tr('Complete', '标记完成'),
                ),
                if (task.isOpen)
                  LiquidGlassMenuItem(
                    value: 'reschedule',
                    icon: Icons.auto_fix_high_outlined,
                    label: tr('Smart Reschedule', '智能重排'),
                  ),
                const LiquidGlassMenuDivider(),
                LiquidGlassMenuItem(
                  value: 'archive',
                  icon: Icons.archive_outlined,
                  label: task.recurrenceSeriesId == null
                      ? tr('Archive', '归档')
                      : tr('Archive occurrence', '归档本次任务'),
                ),
                if (task.recurrenceSeriesId != null)
                  LiquidGlassMenuItem(
                    value: 'archiveSeries',
                    icon: Icons.inventory_2_outlined,
                    label: tr('Archive entire series', '归档整个系列'),
                  ),
                LiquidGlassMenuItem(
                  value: 'delete',
                  icon: Icons.delete_outline,
                  label: task.recurrenceSeriesId == null
                      ? tr('Delete', '删除')
                      : tr('Move occurrence to Trash', '将本次任务移入回收站'),
                  danger: true,
                ),
                if (task.recurrenceSeriesId != null)
                  LiquidGlassMenuItem(
                    value: 'deleteSeries',
                    icon: Icons.delete_sweep_outlined,
                    label: tr('Move entire series to Trash', '将整个系列移入回收站'),
                    danger: true,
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
    );
  }

  Future<void> _showNarrowEditor(LifeTask task) async {
    await showOnetakeDialog<void>(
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
