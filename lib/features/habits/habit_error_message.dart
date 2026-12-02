import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';

String habitErrorMessage(Object failure) {
  final message = switch (failure) {
    FormatException(:final message) => message,
    ArgumentError(:final message) => message.toString(),
    StateError(:final message) => message,
    _ => failure.toString(),
  };
  final translated = switch (message) {
    'Repeat interval must be positive' ||
    'Recurrence interval must be positive' => '重复间隔必须是正整数。',
    'Enter a positive numeric target' ||
    'Numeric habits need a positive target' => '请输入大于 0 的目标值。',
    'Habit title is required' => '请输入习惯标题。',
    'Habits need a fixed schedule without a count limit' =>
      '习惯需要固定的重复周期，且不能设置重复次数上限。',
    'Yes/No habits have no numeric target or unit' => '是 / 否习惯无需填写目标值或单位。',
    'Recurrence end is before its start' => '结束日期不能早于开始日期。',
    'Select at least one valid weekday' => '请至少选择一个打卡日。',
    'The first planned day must be selected' => '请选择开始日期所在的星期。',
    'Remove goal links before changing this Yes/No habit' =>
      '请先解除此习惯与目标的关联，再修改衡量方式。',
    'Habit changed. Reopen it before editing.' ||
    'Habit changed. Reopen it before archiving.' ||
    'Habit changed. Reopen it before deleting.' ||
    'Habit rule changed. Reopen it before logging.' ||
    'Habit rule changed. Reopen it before resting.' => '习惯已更改。请重新打开后再试。',
    'Invalid habit active time window' => '生效时段无效，结束时间需晚于开始时间。',
    'Habit active time windows must not overlap' => '生效时段不能重叠。',
    'Too many habit active time windows' => '生效时段最多设置 8 个。',
    'Too many habit reminder rules' => '提醒规则最多设置 12 条。',
    'Duplicate habit reminder rule ID' => '提醒规则标识重复。',
    'Habit reminder rule ID is required' => '提醒规则缺少标识。',
    'Habit reminder label is too long' => '提醒文案过长（最多 200 字）。',
    'Fixed habit reminder needs a valid time of day' => '定时提醒需要有效的时刻。',
    'Interval habit reminder must be between 5 and 720 minutes' =>
      '间隔提醒时长需在 5 到 720 分钟之间。',
    'Interval habit reminders require at least one active time window' =>
      '间隔提醒需要至少配置一个生效时段。',
    'Habit entry changed. Reopen it first.' ||
    'Day already logged. Reopen it first.' => '当天的打卡记录已更改。请重新打开后再试。',
    'Archived habit is read only' => '已归档的习惯仅供查看。',
    'Future outcomes cannot be logged' => '只能记录今天或过去日期的打卡情况。',
    'Day is outside the habit schedule' => '所选日期不在习惯的打卡计划内。',
    'Invalid habit value' => '打卡数值无效。',
    'Entry does not match this habit day' => '打卡记录与所选习惯或日期不符。',
    'Remove the rest day before logging' => '请先取消休息日，再记录打卡。',
    'Clear the logged value before resting' => '请先清除当天的打卡记录，再设为休息日。',
    'Rest day changed or habit is archived' => '休息日已更改，或该习惯已归档。',
    _ => null,
  };
  return translated == null
      ? failureMessage(failure, 'Could not update the habit.', '无法更新习惯。')
      : tr(message, translated);
}
