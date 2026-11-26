import 'dart:ui';

import '../domain/models.dart';
import '../domain/recurrence.dart';

enum AppLanguage {
  zh('zh', '简体中文'),
  en('en', 'English');

  const AppLanguage(this.code, this.displayName);
  final String code;
  final String displayName;

  Locale get locale => switch (this) {
    AppLanguage.zh => const Locale('zh', 'CN'),
    AppLanguage.en => const Locale('en', 'US'),
  };

  static AppLanguage fromCode(String? raw) =>
      raw?.toLowerCase() == 'en' ? AppLanguage.en : AppLanguage.zh;
}

class AppLocale {
  static AppLanguage current = AppLanguage.zh;
  static bool get isZh => current == AppLanguage.zh;
  static Locale get locale => current.locale;
}

/// Returns [zh] when Simplified Chinese is active, otherwise [en].
String tr(String en, String zh) => AppLocale.isZh ? zh : en;

String taskStatusLabel(TaskStatus status) => switch (status) {
  TaskStatus.notStarted => tr('Not started', '未开始'),
  TaskStatus.inProgress => tr('In progress', '进行中'),
  TaskStatus.waiting => tr('Waiting', '等待中'),
  TaskStatus.onHold => tr('On hold', '已搁置'),
  TaskStatus.completed => tr('Completed', '已完成'),
  TaskStatus.cancelled => tr('Cancelled', '已取消'),
};

String priorityLabel(int priority) => switch (priority) {
  1 => tr('Low', '低'),
  2 => tr('Medium', '中'),
  3 => tr('High', '高'),
  _ => tr('None', '无'),
};

String recurrenceKindLabel(RecurrenceKind kind) => switch (kind) {
  RecurrenceKind.daily => tr('Daily', '每天'),
  RecurrenceKind.weekly => tr('Weekly', '每周'),
  RecurrenceKind.weekdays => tr('Selected weekdays', '指定星期'),
  RecurrenceKind.monthly => tr('Monthly', '每月'),
  RecurrenceKind.yearly => tr('Yearly', '每年'),
  RecurrenceKind.afterCompletion => tr('After completion', '完成后间隔'),
};

String eventRepeatKindLabel(EventRepeatKind kind) => switch (kind) {
  EventRepeatKind.daily => tr('Daily', '每天'),
  EventRepeatKind.weekly => tr('Weekly', '每周'),
  EventRepeatKind.weekdays => tr('Selected weekdays', '指定星期'),
  EventRepeatKind.monthly => tr('Monthly', '每月'),
  EventRepeatKind.yearly => tr('Yearly', '每年'),
};

String sessionOutcomeLabel(SessionOutcome outcome) => switch (outcome) {
  SessionOutcome.upcoming => tr('Upcoming', '待开始'),
  SessionOutcome.inProgress => tr('In progress', '进行中'),
  SessionOutcome.completed => tr('Completed', '已完成'),
  SessionOutcome.partial => tr('Partial', '部分完成'),
  SessionOutcome.missed => tr('Missed', '已错过'),
  SessionOutcome.skipped => tr('Skipped', '已跳过'),
};

/// [day] uses Dart's 1=Monday .. 7=Sunday convention.
String weekdayShortLabel(int day) {
  const en = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const zh = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  final index = (day - 1).clamp(0, 6);
  return AppLocale.isZh ? zh[index] : en[index];
}

String weekdayNarrowLabel(int day) {
  const en = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  const zh = ['一', '二', '三', '四', '五', '六', '日'];
  final index = (day - 1).clamp(0, 6);
  return AppLocale.isZh ? zh[index] : en[index];
}

String weekdayFullLabel(int day) {
  const en = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  const zh = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
  final index = (day - 1).clamp(0, 6);
  return AppLocale.isZh ? zh[index] : en[index];
}

String monthNameLabel(int month, {bool short = false}) {
  const enFull = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  const enShort = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final index = (month - 1).clamp(0, 11);
  if (AppLocale.isZh) return '$month月';
  return short ? enShort[index] : enFull[index];
}

String monthYearLabel(int year, int month, {bool short = false}) =>
    AppLocale.isZh
    ? '$year年$month月'
    : '${monthNameLabel(month, short: short)} $year';

String presetDisplayLabel(String name) => switch (name) {
  'Default' => tr('Default', '默认'),
  'Custom' => tr('Custom', '自定义'),
  'Minimal' => tr('Minimal', '极简'),
  'Compact' => tr('Compact', '紧凑'),
  'Comfortable' => tr('Comfortable', '宽松'),
  'Agenda Focus' => tr('Agenda Focus', '日程优先'),
  'Calendar Focus' => tr('Calendar Focus', '月历优先'),
  'Transparent' => tr('Transparent', '透明'),
  'Ocean' => tr('Ocean', '海洋'),
  'Dusk' => tr('Dusk', '暮色'),
  _ => name,
};
