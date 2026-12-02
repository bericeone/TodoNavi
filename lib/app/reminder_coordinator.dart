import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../data/life_repository.dart';
import '../data/reminder_preference_store.dart';
import '../domain/habits.dart';
import '../domain/models.dart';
import '../domain/notifications.dart';
import '../domain/reminders.dart';
import '../l10n/app_locale.dart';
import 'app_controller.dart';
import 'privacy_manager.dart';
import 'sound_service.dart';
import 'window_attention_service.dart';

final reminderCoordinatorProvider =
    ChangeNotifierProvider<ReminderCoordinator?>((ref) => null);

/// Optional callback invoked when the user clicks "Open" on a reminder card.
typedef ReminderNavigationCallback = void Function(ReminderItem item);

/// Optional habit-reminder evaluator hook plugged in from `HabitReminderSchedule`.
typedef HabitReminderProvider = List<ReminderItem> Function({
  required DateTime nowLocal,
  required List<Habit> habits,
  required List<HabitRestDay> restDays,
  required List<HabitEntry> entries,
  required bool isZh,
});

/// Coordinates in-app reminder evaluation, deduplication, snoozes, sound cues,
/// Windows background attention, and the active Navi flyout queue.
class ReminderCoordinator extends ChangeNotifier {
  ReminderCoordinator({
    required this.appController,
    this.privacyManager,
    SoundService? soundService,
    WindowAttentionService? windowAttention,
    ReminderPreferenceStore? preferenceStore,
    ReminderStateStore? stateStore,
    DateTime Function()? clock,
    bool? disableTimerOverride,
    HabitReminderProvider? habitReminderProvider,
  }) : _sound = soundService ?? SoundService.instance,
       _attention = windowAttention ?? WindowAttentionService.instance,
       _clock = clock ?? DateTime.now {
    _preferenceStore = preferenceStore;
    _stateStore = stateStore;
    _disableTimerOverride = disableTimerOverride;
    _habitReminderProvider = habitReminderProvider;
  }

  final AppController appController;
  final PrivacyManager? privacyManager;
  final SoundService _sound;
  final WindowAttentionService _attention;
  ReminderPreferenceStore? _preferenceStore;
  ReminderStateStore? _stateStore;
  final DateTime Function() _clock;
  late final bool? _disableTimerOverride;
  HabitReminderProvider? _habitReminderProvider;

  ReminderPreferences _preferences = const ReminderPreferences();
  ReminderRuntimeState _runtimeState = const ReminderRuntimeState();
  NotificationSettings _notificationSettings = const NotificationSettings();

  final List<ReminderItem> _queue = <ReminderItem>[];
  final Set<String> _inFlightIds = <String>{};

  Timer? _pollTimer;
  Timer? _vocalCueTimer;
  bool _initialized = false;
  bool _checking = false;
  bool _disposed = false;
  int _voiceCursor = 0;
  int _arrivalRevision = 0;

  ReminderPreferences get preferences => _preferences;
  NotificationSettings get notificationSettings => _notificationSettings;

  /// Currently displayed reminder (hidden while privacy lock is active).
  ReminderItem? get activeReminder {
    if (privacyManager?.locked == true) return null;
    return _queue.isEmpty ? null : _queue.first;
  }

  /// Additional queued reminders waiting behind [activeReminder].
  List<ReminderItem> get queuedReminders {
    if (privacyManager?.locked == true || _queue.length <= 1) return const [];
    return List.unmodifiable(_queue.sublist(1));
  }

  int get pendingCount =>
      privacyManager?.locked == true ? 0 : _queue.length;

  /// Increments every time a new reminder arrives at the front so Navi can
  /// play an arrival hop / sparkle pulse.
  int get arrivalRevision => _arrivalRevision;

  bool get _timerDisabled =>
      _disableTimerOverride ?? Platform.environment.containsKey('FLUTTER_TEST');

  void setHabitReminderProvider(HabitReminderProvider? provider) {
    _habitReminderProvider = provider;
  }

  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    _initialized = true;
    try {
      _preferenceStore ??= await ReminderPreferenceStore.openDefault();
      _preferences = await _preferenceStore!.load();
    } catch (_) {}
    try {
      _stateStore ??= await ReminderStateStore.openDefault();
      final loaded = await _stateStore!.load();
      final yesterday = localDate(
        _clock().subtract(const Duration(days: 1)),
      );
      _runtimeState = loaded.pruned(yesterday);
    } catch (_) {}
    await reloadNotificationSettings();

    appController.addListener(_onAppStateChanged);
    privacyManager?.addListener(_onPrivacyChanged);

    if (!_timerDisabled) {
      _pollTimer = Timer.periodic(
        const Duration(seconds: 10),
        (_) => unawaited(checkNow()),
      );
    }
    notifyListeners();
    if (!_timerDisabled) {
      unawaited(checkNow());
    }
  }

  Future<void> reloadNotificationSettings() async {
    try {
      _notificationSettings =
          await appController.repository.notificationSettings();
    } catch (_) {
      // Keep previous cached settings if DB is busy.
    }
  }

  Future<void> updatePreferences(ReminderPreferences next) async {
    _preferences = next;
    notifyListeners();
    try {
      await _preferenceStore?.save(next);
    } catch (_) {}
  }

  void _onAppStateChanged() {
    if (_disposed) return;
    if (!_timerDisabled) {
      unawaited(checkNow());
    }
  }

  void _onPrivacyChanged() {
    if (_disposed) return;
    notifyListeners();
    if (privacyManager?.locked == false && !_timerDisabled) {
      unawaited(checkNow());
    }
  }

  /// Triggers an immediate bilingual sample reminder so the user can preview
  /// Navi's fly-out animation, sound cue, and interactive actions.
  void triggerPreviewReminder({bool? isZh}) {
    final zh = isZh ?? AppLocale.isZh;
    final nowUtc = _clock().toUtc();
    final item = ReminderItem(
      id: 'preview:${nowUtc.microsecondsSinceEpoch}',
      kind: ReminderKind.preview,
      title: zh ? '嘿！该站起来喝口水啦' : 'Hey! Time to stretch & drink water',
      body: zh
          ? '这是 Navi 提醒预览 — 试试「完成」、「稍后提醒」或点一下 Navi！'
          : 'This is a Navi reminder preview — try Done, Snooze, or poke Navi!',
      scheduledAtUtc: nowUtc,
      canComplete: true,
      canSnooze: true,
      canOpen: false,
    );
    unawaited(_enqueueAndPresent([item], forceFlyout: true));
  }

  /// Evaluates all reminder sources at the current clock time and delivers any
  /// newly due, unclaimed items.
  Future<List<ReminderItem>> checkNow() async {
    if (_disposed || _checking) return const [];
    if (!_preferences.naviFlyoutEnabled) return const [];
    if (privacyManager?.locked == true) return const [];
    _checking = true;
    try {
      await reloadNotificationSettings();
      final nowLocal = _clock();
      final nowUtc = nowLocal.toUtc();
      final isZh = AppLocale.isZh;

      // Expand recurring calendar events & exceptions around `nowLocal`
      // (covers 5m catch-up and up to 7-day / 10080m advance reminders).
      final expandedEvents = await appController.repository.eventOccurrences(
        localDate(nowLocal.subtract(const Duration(days: 1))),
        localDate(nowLocal.add(const Duration(days: 8))),
        showCancelled: false,
      );

      final candidates = ReminderEvaluator.evaluateCore(
        nowLocal: nowLocal,
        tasks: appController.tasks,
        events: expandedEvents,
        sessions: appController.sessions,
        notificationSettings: _notificationSettings,
        snoozed: _runtimeState.snoozed,
        isZh: isZh,
      );

      final habitProvider = _habitReminderProvider;
      if (habitProvider != null) {
        candidates.addAll(
          habitProvider(
            nowLocal: nowLocal,
            habits: appController.habits,
            restDays: appController.habitRestDays,
            entries: appController.habitEntries,
            isZh: isZh,
          ),
        );
      } else {
        candidates.addAll(
          ReminderEvaluator.evaluateHabits(
            nowLocal: nowLocal,
            habits: appController.habits,
            restDays: appController.habitRestDays,
            entries: appController.habitEntries,
            isZh: isZh,
          ),
        );
      }

      if (candidates.isEmpty) return const [];

      final delivered = <ReminderItem>[];
      var stateDirty = false;
      var nextClaimed = Map<String, String>.of(
        _runtimeState.claimedHabitSlots,
      );
      var nextSnoozed = List<SnoozedReminder>.of(_runtimeState.snoozed);

      for (final item in candidates) {
        if (_inFlightIds.contains(item.id) ||
            _queue.any((q) => q.id == item.id)) {
          continue;
        }
        _inFlightIds.add(item.id);
        try {
          if (item.isSnoozed) {
            final beforeLen = nextSnoozed.length;
            nextSnoozed.removeWhere(
              (s) => s.reminder.id == item.id && !s.fireAtUtc.isAfter(nowUtc),
            );
            if (nextSnoozed.length != beforeLen) {
              stateDirty = true;
              delivered.add(item);
            }
            continue;
          }

          final claimed = await _claimItem(item, nextClaimed);
          if (claimed) {
            if (item.isHabit) {
              nextClaimed[item.id] =
                  item.habitLocalDate ?? localDate(nowLocal);
              stateDirty = true;
            }
            delivered.add(item);
          }
        } finally {
          _inFlightIds.remove(item.id);
        }
      }

      if (stateDirty) {
        final yesterday = localDate(
          nowLocal.subtract(const Duration(days: 1)),
        );
        _runtimeState = ReminderRuntimeState(
          claimedHabitSlots: nextClaimed,
          snoozed: nextSnoozed,
        ).pruned(yesterday);
        await _persistState();
      }

      if (delivered.isNotEmpty) {
        await _enqueueAndPresent(delivered);
      }
      return delivered;
    } catch (error) {
      debugPrint('Reminder check failed: $error');
      return const [];
    } finally {
      _checking = false;
    }
  }

  Future<bool> _claimItem(
    ReminderItem item,
    Map<String, String> claimedHabitSlots,
  ) async {
    switch (item.kind) {
      case ReminderKind.task:
      case ReminderKind.session:
        if (item.sourceId == null) return false;
        return appController.repository.claimTaskReminder(
          item.sourceId!,
          item.scheduledAtUtc,
        );
      case ReminderKind.event:
        if (item.sourceId == null ||
            item.nominalDate == null ||
            item.eventStartsAtUtc == null) {
          return false;
        }
        return appController.repository.claimEventReminder(
          item.sourceId!,
          item.nominalDate!,
          item.eventStartsAtUtc!,
        );
      case ReminderKind.dailyDue:
      case ReminderKind.dailySummary:
        if (item.dailyKind == null || item.dailyDay == null) return false;
        return appController.repository.claimDailyNotification(
          item.dailyKind!,
          item.dailyDay!,
        );
      case ReminderKind.habitInterval:
      case ReminderKind.habitFixed:
        return !claimedHabitSlots.containsKey(item.id);
      case ReminderKind.preview:
        return true;
    }
  }

  Future<void> _enqueueAndPresent(
    List<ReminderItem> items, {
    bool forceFlyout = false,
  }) async {
    if (_disposed || items.isEmpty) return;
    if (!forceFlyout && !_preferences.naviFlyoutEnabled) return;
    final wasEmpty = _queue.isEmpty;
    for (final item in items) {
      if (_queue.any((existing) => existing.id == item.id)) continue;
      if (item.kind == ReminderKind.preview) {
        _queue.insert(0, item);
      } else {
        _queue.add(item);
      }
    }
    _arrivalRevision++;
    notifyListeners();

    final front = _queue.first;
    _playArrivalAudio(front, isInitialArrival: wasEmpty || forceFlyout);
    if (!forceFlyout) {
      try {
        await _attention.notifyIfBackground(
          wakeWindow: _preferences.wakeWindowWhenBackground,
        );
      } catch (_) {}
    }
  }

  void _playArrivalAudio(ReminderItem item, {required bool isInitialArrival}) {
    if (!_preferences.playSound) return;
    if (isInitialArrival) {
      _sound.play(AppSound.naviFlyIn, force: true);
    }
    _vocalCueTimer?.cancel();
    final cue = _voiceFor(item);
    if (_timerDisabled) {
      _sound.play(cue, force: true);
      return;
    }
    _vocalCueTimer = Timer(const Duration(milliseconds: 190), () {
      if (_disposed || !_preferences.playSound) return;
      _sound.play(cue, force: true);
    });
  }

  AppSound _voiceFor(ReminderItem item) {
    if (item.urgent) return AppSound.naviWatchOut;
    if (item.isHabit) {
      const habitVoices = <AppSound>[
        AppSound.naviHey,
        AppSound.fairyHeal,
        AppSound.naviHello,
      ];
      return habitVoices[(_voiceCursor++) % habitVoices.length];
    }
    const standardVoices = <AppSound>[
      AppSound.naviHey,
      AppSound.naviListen,
      AppSound.naviLook,
    ];
    return standardVoices[(_voiceCursor++) % standardVoices.length];
  }

  /// Dismisses the active reminder and advances to the next queued item.
  void dismissActive() {
    if (_queue.isEmpty) return;
    _queue.removeAt(0);
    if (_queue.isEmpty && _preferences.playSound) {
      _sound.play(AppSound.naviFlyOut);
    } else if (_queue.isNotEmpty) {
      _arrivalRevision++;
    }
    notifyListeners();
  }

  /// Dismisses all currently queued reminders at once.
  void dismissAll() {
    if (_queue.isEmpty) return;
    _queue.clear();
    if (_preferences.playSound) {
      _sound.play(AppSound.naviFlyOut);
    }
    notifyListeners();
  }

  /// Snoozes the active reminder by [duration] (defaults to user's preferred snooze).
  Future<void> snoozeActive([Duration? duration]) async {
    if (_queue.isEmpty) return;
    final item = _queue.removeAt(0);
    final delay = duration ?? Duration(minutes: _preferences.defaultSnoozeMinutes);
    final fireAtUtc = _clock().toUtc().add(delay);

    final nextSnoozed = List<SnoozedReminder>.of(_runtimeState.snoozed)
      ..removeWhere((s) => s.reminder.id == item.id)
      ..add(
        SnoozedReminder(
          reminder: item.copyWith(isSnoozed: true),
          fireAtUtc: fireAtUtc,
        ),
      );
    _runtimeState = _runtimeState.copyWith(snoozed: nextSnoozed);
    if (_preferences.playSound) {
      _sound.play(
        _queue.isEmpty ? AppSound.naviFlyOut : AppSound.menuSelect,
      );
    }
    if (_queue.isNotEmpty) _arrivalRevision++;
    notifyListeners();
    await _persistState();
  }

  /// Completes a task or checks in a habit directly from Navi's reminder card.
  Future<void> completeActive() async {
    if (_queue.isEmpty) return;
    final item = _queue.removeAt(0);
    if (_queue.isNotEmpty) _arrivalRevision++;
    notifyListeners();

    if (item.kind == ReminderKind.preview) {
      if (_preferences.playSound) {
        _sound.play(AppSound.getHeart, force: true);
      }
      return;
    }

    if ((item.kind == ReminderKind.task || item.kind == ReminderKind.session) &&
        item.sourceId != null) {
      final task = appController.tasks
          .where((t) => t.id == item.sourceId)
          .firstOrNull;
      if (task != null && task.isOpen) {
        await appController.setComplete(task, true);
      }
      return;
    }

    if (item.isHabit && item.habitId != null) {
      final habit = appController.habits
          .where((h) => h.id == item.habitId)
          .firstOrNull;
      if (habit == null) return;
      final day = item.habitLocalDate ?? localDate(_clock());
      final existing = appController.habitEntries
          .where((e) => e.habitId == habit.id && e.localDate == day)
          .firstOrNull;
      switch (habit.kind) {
        case HabitKind.binary:
          if (existing == null || existing.value != 1) {
            await appController.recordHabitDay(
              habit,
              day,
              1,
              previous: existing,
            );
          } else if (_preferences.playSound) {
            _sound.play(AppSound.getHeart);
          }
        case HabitKind.minimum:
          await appController.recordHabitDay(
            habit,
            day,
            (existing?.value ?? 0) + 1,
            previous: existing,
          );
        case HabitKind.maximum:
          // Never auto-increment a "maximum" (limit) habit on check-in.
          if (_preferences.playSound) {
            _sound.play(AppSound.menuSelect);
          }
      }
    }
  }

  /// Opens the reminder's underlying entity in the workspace and dismisses it.
  void openActive(ReminderNavigationCallback onNavigate) {
    if (_queue.isEmpty) return;
    final item = _queue.removeAt(0);
    if (_queue.isNotEmpty) _arrivalRevision++;
    notifyListeners();
    onNavigate(item);
  }

  Future<void> _persistState() async {
    try {
      await _stateStore?.save(_runtimeState);
    } catch (_) {}
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _pollTimer?.cancel();
    _vocalCueTimer?.cancel();
    appController.removeListener(_onAppStateChanged);
    privacyManager?.removeListener(_onPrivacyChanged);
    super.dispose();
  }
}
