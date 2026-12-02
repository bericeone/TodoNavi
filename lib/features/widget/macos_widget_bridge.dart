import 'dart:async';

import 'package:crypto/crypto.dart';

import 'dart:convert';

import 'package:flutter/services.dart';

import '../../app/app_controller.dart';
import '../../app/privacy_manager.dart';
import '../../data/profile_paths.dart';
import '../../data/life_repository.dart';
import '../../data/widget_configuration_store.dart';
import '../../domain/models.dart';
import '../../domain/time_tracking.dart';
import '../../domain/widget_configuration.dart';
import '../../l10n/app_locale.dart';

/// The native panels render snapshots; every edit stays in LifeRepository.
/// One Flutter engine owns the database, timer and privacy session.
class MacOSWidgetBridge {
  MacOSWidgetBridge(this.controller, this.privacy, this.store);

  static const channel = MethodChannel('life_manager/macos_widgets');
  final AppController controller;
  final PrivacyManager privacy;
  final WidgetConfigurationStore store;
  Future<void> _queue = Future<void>.value();
  Timer? _refresh;
  bool _disposed = false;
  int _revision = 0;
  DateTime _month = DateTime.now();

  Future<void> start() async {
    channel.setMethodCallHandler(_handle);
    controller.addListener(_changed);
    privacy.addListener(_changed);
    // Refresh midnight, clock and external profile changes while the main
    // window is hidden. This does not write or migrate the native side.
    _refresh = Timer.periodic(const Duration(seconds: 30), (_) => _changed());
    await publish();
    await channel.invokeMethod<void>('command', 'restore');
  }

  void _changed() {
    if (privacy.locked) {
      unawaited(channel.invokeMethod<void>('lock').catchError((Object _) {}));
    }
    unawaited(publish().catchError((Object _) {}));
  }

  Future<void> publish() async {
    final revision = ++_revision;
    final locked = privacy.locked;
    final configs = <String, Object>{};
    for (final kind in DesktopWidgetKind.values) {
      configs[kind.name] = (await store.load(kind)).toJson();
    }
    final now = DateTime.now();
    final first = DateTime(_month.year, _month.month, 1);
    final last = DateTime(_month.year, _month.month + 1, 0);
    final events = locked
        ? <FixedEvent>[]
        : await controller.repository.eventOccurrences(
            localDate(first.subtract(const Duration(days: 7))),
            localDate(last.add(const Duration(days: 7))),
          );
    if (_disposed || revision != _revision || privacy.locked != locked) return;
    final run = locked ? null : controller.activeTimer;
    final elapsed = run == null
        ? Duration.zero
        : TimeEntry.distinctDuration(
            controller.timeEntries.where((entry) => entry.timerRunId == run.id),
            now,
          );
    await channel.invokeMethod<void>('snapshot', <String, Object?>{
      'profile': sha256
          .convert(utf8.encode(ProfilePaths.activeDirectory().path))
          .toString()
          .substring(0, 16),
      'chinese': controller.language == AppLanguage.zh,
      'locked': locked,
      'today': localDate(now),
      'theme': controller.theme.name,
      'firstWeekday': controller.firstWeekday,
      'configs': configs,
      'tasks': locked
          ? <Object>[]
          : [
              for (final task in controller.tasks.where((t) => t.isOpen))
                {
                  'id': task.id,
                  'title': task.title,
                  'scheduled': task.scheduledDate,
                  'deadline': task.deadlineDate,
                  'inbox': task.categoryId == null,
                  'updatedAt': task.updatedAt.toUtc().toIso8601String(),
                },
            ],
      'events': [
        for (final event in events.where((e) => !e.cancelled))
          {
            'id': event.id,
            'title': event.title,
            'start': event.startsAt.millisecondsSinceEpoch / 1000,
            'end': event.endsAt.millisecondsSinceEpoch / 1000,
            'allDay': event.allDay,
          },
      ],
      'sessions': locked
          ? <Object>[]
          : [
              for (final session in controller.sessions)
                {
                  'id': session.id,
                  'title':
                      controller.tasks
                          .where((t) => t.id == session.taskId)
                          .firstOrNull
                          ?.title ??
                      tr('Work session', '工作时段'),
                  'start': session.startsAt.millisecondsSinceEpoch / 1000,
                  'end': session.endsAt.millisecondsSinceEpoch / 1000,
                },
            ],
      'timer': run == null
          ? null
          : {
              'id': run.id,
              'taskId': run.taskId,
              'state': run.state.name,
              'title':
                  controller.tasks
                      .where((t) => t.id == run.taskId)
                      .firstOrNull
                      ?.title ??
                  tr('Focus', '专注'),
              'elapsed': elapsed.inSeconds,
              'sampledAt': now.millisecondsSinceEpoch / 1000,
              'needsReview': run.needsReview(now),
            },
    });
  }

  Future<Object?> _handle(MethodCall call) async {
    if (call.method != 'action') throw MissingPluginException();
    final arguments = Map<String, dynamic>.from(call.arguments as Map);
    final result = Completer<Object?>();
    _queue = _queue.catchError((Object _) {}).then((_) async {
      try {
        await _act(arguments);
        await publish();
        result.complete(null);
      } catch (error) {
        result.completeError(
          PlatformException(code: 'widget_action_failed', message: '$error'),
        );
      }
    });
    return result.future;
  }

  Future<void> _act(Map<String, dynamic> args) async {
    final action = args['action'];
    if (action == 'refresh') {
      await controller.refresh();
      return;
    }
    if (action == 'month') {
      final value = DateTime.parse(args['date'] as String);
      _month = DateTime(value.year, value.month);
      return;
    }
    if (action == 'visibility') {
      final kind = DesktopWidgetKind.values.byName(args['kind'] as String);
      await store.save(
        kind,
        (await store.load(kind)).copyWith(enabled: args['enabled'] == true),
      );
      return;
    }
    if (privacy.locked) {
      throw StateError(tr('Unlock the main app first.', '请先在主应用中解锁。'));
    }
    privacy.activity();
    if (action == 'activity') return;
    if (action == 'openTask') {
      controller.select(args['id'] as String);
      return;
    }
    if (action == 'add') {
      final title = (args['title'] as String).trim();
      if (title.isEmpty || title.length > 1000) {
        throw const FormatException('Invalid task title');
      }
      await controller.addTask(
        TaskDraft(title: title, scheduledDate: args['date'] as String?),
      );
      return;
    }
    if (action == 'pause' || action == 'resume' || action == 'stop') {
      if (controller.activeTimer?.id != args['runId']) {
        throw StateError('Timer changed; refresh the widget.');
      }
      switch (action) {
        case 'pause':
          await controller.pauseTimer();
        case 'resume':
          await controller.resumeTimer();
        case 'stop':
          await controller.stopTimer();
      }
      return;
    }
    final task = controller.tasks.where((t) => t.id == args['id']).firstOrNull;
    if (task == null ||
        task.updatedAt.toUtc().toIso8601String() != args['updatedAt']) {
      throw StateError(
        tr('Task changed; refresh and try again.', '任务已变化，请刷新后重试。'),
      );
    }
    switch (action) {
      case 'complete':
        await controller.setComplete(task, true);
      case 'focus':
        if (controller.activeTimer != null) {
          throw StateError(tr('Stop the current timer first.', '请先停止当前计时。'));
        }
        await controller.startFocusTask(task);
      case 'rename':
        final title = (args['title'] as String).trim();
        if (title.isEmpty || title.length > 1000) {
          throw const FormatException('Invalid task title');
        }
        await controller.updateTask(
          task,
          TaskDraft(
            title: title,
            notes: task.notes,
            status: task.status,
            priority: task.priority,
            categoryId: task.categoryId,
            projectId: task.projectId,
            scheduledDate: task.scheduledDate,
            deadlineDate: task.deadlineDate,
            plannedDurationMinutes: task.plannedDurationMinutes,
            remainingWorkMinutes: task.remainingWorkMinutes,
            schedulingLocked: task.schedulingLocked,
            notification: task.notification,
          ),
        );
      default:
        throw UnsupportedError('Unknown widget action: $action');
    }
  }

  void dispose() {
    _disposed = true;
    _revision++;
    _refresh?.cancel();
    controller.removeListener(_changed);
    privacy.removeListener(_changed);
    channel.setMethodCallHandler(null);
  }
}
