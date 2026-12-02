import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/reminder_coordinator.dart';
import '../../app/sound_service.dart';
import '../../domain/reminders.dart';
import '../../l10n/app_locale.dart';
import '../../theme/onetake_theme.dart';
import '../ai/navi_avatar.dart';
import '../ai/navi_stage.dart';
import '../shared/onetake_motion.dart';
import '../shared/windows_window_chrome.dart';

/// Floating reminder bubble hosted inside [NaviStageHost].
///
/// When a reminder fires, [NaviStageController] swoops the persistent living
/// Navi fairy right to the perch beside this card, trailing blue-white sparkles.
/// In reduced-motion mode or automated tests, a deterministic [NaviAvatar] is
/// rendered directly in the perch slot.
class NaviReminderOverlay extends ConsumerStatefulWidget {
  const NaviReminderOverlay({
    super.key,
    required this.onOpenReminder,
    this.enableTransitionsInTest = false,
  });

  final ReminderNavigationCallback onOpenReminder;

  /// Allows widget tests to exercise non-zero [AnimatedSwitcher] transitions.
  final bool enableTransitionsInTest;

  @override
  ConsumerState<NaviReminderOverlay> createState() =>
      _NaviReminderOverlayState();
}

class _NaviReminderOverlayState extends ConsumerState<NaviReminderOverlay> {
  String? _activeKeyToken;
  GlobalKey? _activeAnchorKey;
  NaviStageController? _stage;
  int _lastArrivalRevision = -1;
  bool _stageActive = false;

  bool get _isAutomatedTest => Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextStage = NaviStageScope.maybeOf(context);
    if (_stage != nextStage) {
      if (_stageActive) {
        _stage?.setReminderState(active: false);
      }
      if (_activeAnchorKey != null) {
        _stage?.unregisterReminderAnchor(_activeAnchorKey!);
      }
      _stage = nextStage;
      _stageActive = false;
    }
  }

  GlobalKey? _ensureAnchorKey(ReminderItem? item, int arrivalRevision) {
    if (item == null) {
      _activeKeyToken = null;
      return null;
    }
    final token = '${item.id}#$arrivalRevision';
    if (_activeKeyToken != token || _activeAnchorKey == null) {
      _activeKeyToken = token;
      _activeAnchorKey = GlobalKey(debugLabel: 'navi-reminder-anchor-$token');
    }
    return _activeAnchorKey;
  }

  void _syncStage(
    ReminderItem? item,
    GlobalKey? anchorKey,
    int arrivalRevision,
  ) {
    final stage = _stage;
    if (stage == null) return;
    final active = item != null && anchorKey != null;
    final pulsed = active && arrivalRevision != _lastArrivalRevision;
    _lastArrivalRevision = arrivalRevision;
    if (active) {
      stage.registerReminderAnchor(anchorKey);
      if (!_stageActive || pulsed) {
        stage.setReminderState(active: true, arrivalPulse: pulsed);
        _stageActive = true;
      }
    } else if (_stageActive) {
      stage.setReminderState(active: false);
      if (_activeAnchorKey != null) {
        stage.unregisterReminderAnchor(_activeAnchorKey!);
      }
      _stageActive = false;
    }
  }

  @override
  void dispose() {
    if (_stageActive) {
      _stage?.setReminderState(active: false);
    }
    if (_activeAnchorKey != null) {
      _stage?.unregisterReminderAnchor(_activeAnchorKey!);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final coordinator = ref.watch(reminderCoordinatorProvider);
    final item = coordinator?.activeReminder;
    final queuedCount = coordinator?.queuedReminders.length ?? 0;
    final preferences =
        coordinator?.preferences ?? const ReminderPreferences();
    final arrivalRevision = coordinator?.arrivalRevision ?? 0;

    final anchorKey = _ensureAnchorKey(item, arrivalRevision);
    _syncStage(item, anchorKey, arrivalRevision);

    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final disableSwitcher =
        reducedMotion || (_isAutomatedTest && !widget.enableTransitionsInTest);
    final staticAvatar = _isAutomatedTest || reducedMotion || _stage == null;
    final topInset = WindowsWindowChrome.topInsetOf(context);
    final alignment = preferences.flyoutCorner == ReminderFlyoutCorner.bottomRight
        ? Alignment.bottomRight
        : Alignment.topRight;

    return IgnorePointer(
      ignoring: item == null,
      child: Align(
        alignment: alignment,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            preferences.flyoutCorner == ReminderFlyoutCorner.topRight
                ? topInset + 14
                : 16,
            18,
            18,
          ),
          child: AnimatedSwitcher(
            duration: disableSwitcher
                ? Duration.zero
                : const Duration(milliseconds: 340),
            reverseDuration: disableSwitcher
                ? Duration.zero
                : const Duration(milliseconds: 210),
            switchInCurve: OnetakeSpringCurve.bouncy,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) {
              if (disableSwitcher) return child;
              final slide = Tween<Offset>(
                begin: const Offset(0.18, -0.05),
                end: Offset.zero,
              ).animate(animation);
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: slide,
                  child: ScaleTransition(
                    scale: Tween<double>(
                      begin: 0.94,
                      end: 1.0,
                    ).animate(animation),
                    child: child,
                  ),
                ),
              );
            },
            child: item == null || coordinator == null || anchorKey == null
                ? const SizedBox.shrink(key: ValueKey('navi-reminder-empty'))
                : _NaviReminderCard(
                    key: ValueKey('navi-reminder-${_activeKeyToken!}'),
                    item: item,
                    queuedCount: queuedCount,
                    defaultSnoozeMinutes: preferences.defaultSnoozeMinutes,
                    anchorKey: anchorKey,
                    useInlineAvatar: staticAvatar,
                    onPokeNavi: () {
                      if (_stage != null && !staticAvatar) {
                        _stage!.triggerSparkle();
                      } else {
                        SoundService.instance.playNaviPoke();
                      }
                    },
                    onComplete: item.canComplete
                        ? () => coordinator.completeActive()
                        : null,
                    onSnooze: item.canSnooze
                        ? (minutes) =>
                            coordinator.snoozeActive(Duration(minutes: minutes))
                        : null,
                    onOpen: item.canOpen
                        ? () => coordinator.openActive(widget.onOpenReminder)
                        : null,
                    onDismiss: coordinator.dismissActive,
                    onDismissAll: queuedCount > 0 ? coordinator.dismissAll : null,
                  ),
          ),
        ),
      ),
    );
  }
}

class _NaviReminderCard extends StatelessWidget {
  const _NaviReminderCard({
    super.key,
    required this.item,
    required this.queuedCount,
    required this.defaultSnoozeMinutes,
    required this.anchorKey,
    required this.useInlineAvatar,
    required this.onPokeNavi,
    required this.onDismiss,
    this.onComplete,
    this.onSnooze,
    this.onOpen,
    this.onDismissAll,
  });

  final ReminderItem item;
  final int queuedCount;
  final int defaultSnoozeMinutes;
  final GlobalKey anchorKey;
  final bool useInlineAvatar;
  final VoidCallback onPokeNavi;
  final VoidCallback? onComplete;
  final ValueChanged<int>? onSnooze;
  final VoidCallback? onOpen;
  final VoidCallback onDismiss;
  final VoidCallback? onDismissAll;

  (IconData, String, Color) _kindVisual(BuildContext context, OnetakeTheme ot) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return switch (item.kind) {
      ReminderKind.task => (
        Icons.task_alt_rounded,
        tr('Task reminder', '任务提醒'),
        ot.accent,
      ),
      ReminderKind.session => (
        Icons.timer_outlined,
        tr('Work session', '工作时段'),
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
      ),
      ReminderKind.event => (
        Icons.event_available_rounded,
        tr('Calendar event', '日程提醒'),
        isDark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED),
      ),
      ReminderKind.habitInterval || ReminderKind.habitFixed => (
        Icons.spa_rounded,
        tr('Habit check-in', '习惯提醒'),
        isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
      ),
      ReminderKind.dailyDue => (
        Icons.warning_amber_rounded,
        tr('Due today', '到期提醒'),
        ot.error,
      ),
      ReminderKind.dailySummary => (
        Icons.wb_sunny_outlined,
        tr('Daily summary', '每日摘要'),
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
      ),
      ReminderKind.preview => (
        Icons.auto_awesome_rounded,
        tr('Navi reminder', 'Navi 提醒预览'),
        isDark ? const Color(0xFFF0ABFC) : const Color(0xFF6366F1),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ot = OnetakeTheme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final (icon, kindLabel, accent) = _kindVisual(context, ot);
    final maxWidth = math.min(410.0, MediaQuery.sizeOf(context).width - 32);

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          DismissIntent: CallbackAction<DismissIntent>(
            onInvoke: (_) {
              onDismiss();
              return null;
            },
          ),
        },
        child: Semantics(
          liveRegion: true,
          label: '$kindLabel: ${item.title}',
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Navi perch beside the reminder bubble.
                Padding(
                  padding: const EdgeInsets.only(top: 10, right: 8),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onPokeNavi,
                      child: SizedBox(
                        key: anchorKey,
                        width: 52,
                        height: 52,
                        child: useInlineAvatar
                            ? const Center(
                                child: NaviAvatar(size: 46, active: true),
                              )
                            : DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      accent.withValues(
                                        alpha: isDark ? 0.24 : 0.16,
                                      ),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
                // Floating reminder speech card.
                Flexible(
                  child: Material(
                    color: Colors.transparent,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color.lerp(
                          ot.cardSurface,
                          accent,
                          isDark ? 0.08 : 0.035,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: accent.withValues(
                            alpha: isDark ? 0.50 : 0.36,
                          ),
                          width: 1.25,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.44 : 0.14,
                            ),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                          BoxShadow(
                            color: accent.withValues(
                              alpha: isDark ? 0.18 : 0.10,
                            ),
                            blurRadius: 16,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 11, 10, 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Top row: kind pill, snoozed/queue chips, close icon.
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(
                                      alpha: isDark ? 0.22 : 0.12,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(icon, size: 13, color: accent),
                                      const SizedBox(width: 5),
                                      Text(
                                        kindLabel,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: accent,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (item.isSnoozed) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: ot.deepSurface,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: ot.hairline),
                                    ),
                                    child: Text(
                                      tr('Snoozed', '稍后提醒'),
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(color: ot.mute),
                                    ),
                                  ),
                                ],
                                if (queuedCount > 0) ...[
                                  const SizedBox(width: 6),
                                  Tooltip(
                                    message: tr(
                                      '$queuedCount more reminder${queuedCount == 1 ? '' : 's'} waiting',
                                      '还有 $queuedCount 条提醒等待显示',
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: theme
                                            .colorScheme
                                            .secondaryContainer,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Text(
                                        '+$queuedCount',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                  ),
                                ],
                                const Spacer(),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 28,
                                    minHeight: 28,
                                  ),
                                  tooltip: tr('Dismiss', '忽略'),
                                  onPressed: onDismiss,
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 16,
                                    color: ot.mute,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: ot.ink,
                              ),
                            ),
                            if (item.body.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                item.body,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: ot.mute,
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (onComplete != null)
                                  FilledButton.tonalIcon(
                                    style: FilledButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                    ),
                                    onPressed: onComplete,
                                    icon: const Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                    ),
                                    label: Text(
                                      item.isHabit
                                          ? tr('Check in', '已打卡')
                                          : tr('Done', '完成'),
                                    ),
                                  ),
                                if (onSnooze != null)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                        ),
                                        onPressed: () =>
                                            onSnooze!(defaultSnoozeMinutes),
                                        icon: const Icon(
                                          Icons.snooze_rounded,
                                          size: 15,
                                        ),
                                        label: Text(
                                          tr(
                                            'Snooze ${defaultSnoozeMinutes}m',
                                            '稍后 $defaultSnoozeMinutes 分钟',
                                          ),
                                        ),
                                      ),
                                      PopupMenuButton<int>(
                                        tooltip: tr(
                                          'More snooze options',
                                          '更多延后时长',
                                        ),
                                        padding: EdgeInsets.zero,
                                        iconSize: 18,
                                        onSelected: onSnooze,
                                        itemBuilder: (_) => [
                                          for (final minutes
                                              in ReminderPreferences
                                                  .supportedSnoozeOptions)
                                            PopupMenuItem<int>(
                                              value: minutes,
                                              child: Text(
                                                minutes == 60
                                                    ? tr('1 hour', '1 小时后')
                                                    : tr(
                                                        '$minutes minutes',
                                                        '$minutes 分钟后',
                                                      ),
                                              ),
                                            ),
                                        ],
                                        icon: Icon(
                                          Icons.arrow_drop_down_rounded,
                                          color: ot.mute,
                                        ),
                                      ),
                                    ],
                                  ),
                                if (onOpen != null)
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 6,
                                      ),
                                    ),
                                    onPressed: onOpen,
                                    icon: const Icon(
                                      Icons.open_in_new_rounded,
                                      size: 15,
                                    ),
                                    label: Text(tr('Open', '查看')),
                                  ),
                                if (onDismissAll != null)
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 6,
                                      ),
                                    ),
                                    onPressed: onDismissAll,
                                    child: Text(
                                      tr('Clear all', '全部忽略'),
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(color: ot.mute),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
