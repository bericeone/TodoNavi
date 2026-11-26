import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../l10n/app_locale.dart';

String sidebarName(WorkspaceView view) => switch (view) {
  WorkspaceView.today => tr('Today', '今天'),
  WorkspaceView.all => tr('All tasks', '全部任务'),
  WorkspaceView.inbox => tr('Inbox', '收件箱'),
  WorkspaceView.anytime => tr('Anytime', '随时'),
  WorkspaceView.calendar => tr('Calendar', '日历'),
  WorkspaceView.habits => tr('Habits', '习惯'),
  WorkspaceView.goals => tr('Goals', '目标'),
  WorkspaceView.upcoming => tr('Upcoming', '即将到来'),
  WorkspaceView.overdue => tr('Overdue', '已逾期'),
  WorkspaceView.waiting => tr('Waiting / On hold', '等待 / 搁置'),
  WorkspaceView.completed => tr('Completed', '已完成'),
  WorkspaceView.reports => tr('Reports', '统计报表'),
  WorkspaceView.contributors => tr('Community', '社区贡献'),
  WorkspaceView.ai => tr('AI Assistant', 'AI 助手'),
  _ => view.name,
};

IconData sidebarIcon(WorkspaceView view) => switch (view) {
  WorkspaceView.today => Icons.today_outlined,
  WorkspaceView.all => Icons.checklist_outlined,
  WorkspaceView.inbox => Icons.inbox_outlined,
  WorkspaceView.anytime => Icons.all_inclusive,
  WorkspaceView.calendar => Icons.calendar_month_outlined,
  WorkspaceView.habits => Icons.insights_outlined,
  WorkspaceView.goals => Icons.flag_outlined,
  WorkspaceView.ai => Icons.auto_awesome_outlined,
  WorkspaceView.upcoming => Icons.event_outlined,
  WorkspaceView.overdue => Icons.notification_important_outlined,
  WorkspaceView.waiting => Icons.pause_circle_outline,
  WorkspaceView.completed => Icons.task_alt_outlined,
  _ => Icons.circle_outlined,
};
