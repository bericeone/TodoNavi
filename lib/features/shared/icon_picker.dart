import 'package:flutter/material.dart';

import '../../l10n/app_locale.dart';

const builtInIcons = <String, IconData>{
  'task': Icons.task_alt_outlined,
  'school': Icons.school_outlined,
  'book': Icons.menu_book_outlined,
  'code': Icons.code,
  'work': Icons.work_outline,
  'home': Icons.home_outlined,
  'fitness': Icons.fitness_center,
  'music': Icons.music_note_outlined,
  'travel': Icons.flight_outlined,
  'shopping': Icons.shopping_bag_outlined,
  'science': Icons.science_outlined,
  'calendar': Icons.calendar_month_outlined,
  'health': Icons.medical_services_outlined,
  'folder': Icons.folder_outlined,
  'star': Icons.star_outline,
  'energy': Icons.bolt_outlined,
  'coffee': Icons.coffee_outlined,
  'heart': Icons.favorite_outline,
  'pets': Icons.pets_outlined,
  'language': Icons.language_outlined,
  'group': Icons.groups_outlined,
  'database': Icons.storage_outlined,
  'draw': Icons.brush_outlined,
  'money': Icons.savings_outlined,
  'time': Icons.schedule_outlined,
  'camera': Icons.camera_alt_outlined,
  'food': Icons.restaurant_outlined,
  'garden': Icons.park_outlined,
  'idea': Icons.lightbulb_outline,
  'build': Icons.build_outlined,
};

String _iconLabel(String key) => switch (key) {
  'task' => tr('task', '任务'),
  'school' => tr('school', '学习'),
  'book' => tr('book', '阅读'),
  'code' => tr('code', '编程'),
  'work' => tr('work', '工作'),
  'home' => tr('home', '家庭'),
  'fitness' => tr('fitness', '健身'),
  'music' => tr('music', '音乐'),
  'travel' => tr('travel', '旅行'),
  'shopping' => tr('shopping', '购物'),
  'science' => tr('science', '科学'),
  'calendar' => tr('calendar', '日历'),
  'health' => tr('health', '健康'),
  'folder' => tr('folder', '文件夹'),
  'star' => tr('star', '星标'),
  'energy' => tr('energy', '精力'),
  'coffee' => tr('coffee', '咖啡'),
  'heart' => tr('heart', '喜爱'),
  'pets' => tr('pets', '宠物'),
  'language' => tr('language', '语言'),
  'group' => tr('group', '团队'),
  'database' => tr('database', '数据'),
  'draw' => tr('draw', '绘画'),
  'money' => tr('money', '财务'),
  'time' => tr('time', '时间'),
  'camera' => tr('camera', '摄影'),
  'food' => tr('food', '饮食'),
  'garden' => tr('garden', '户外'),
  'idea' => tr('idea', '灵感'),
  'build' => tr('build', '工具'),
  _ => key,
};

IconData iconForKey(String? key, IconData fallback) =>
    builtInIcons[key] ?? fallback;

Future<(bool, String?)> chooseBuiltInIcon(
  BuildContext context, {
  required String? current,
}) async {
  String query = '';
  final result = await showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) {
        final q = query.toLowerCase().trim();
        final matches = builtInIcons.entries
            .where(
              (entry) =>
                  entry.key.contains(q) ||
                  _iconLabel(entry.key).toLowerCase().contains(q),
            )
            .toList();
        return AlertDialog(
          title: Text(tr('Choose icon', '选择图标')),
          content: SizedBox(
            width: 360,
            height: 340,
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    labelText: tr('Search icons', '搜索图标'),
                  ),
                  onChanged: (value) => refresh(() => query = value),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 5,
                          mainAxisSpacing: 4,
                          crossAxisSpacing: 4,
                        ),
                    itemCount: matches.length,
                    itemBuilder: (context, index) {
                      final entry = matches[index];
                      final selected = current == entry.key;
                      final label = _iconLabel(entry.key);
                      return Tooltip(
                        message: label,
                        child: Semantics(
                          selected: selected,
                          label: tr('${entry.key} icon', '$label 图标'),
                          child: IconButton(
                            tooltip: label,
                            style: IconButton.styleFrom(
                              backgroundColor: selected
                                  ? Theme.of(context)
                                        .colorScheme
                                        .primaryContainer
                                  : Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHigh,
                              foregroundColor: selected
                                  ? Theme.of(context)
                                        .colorScheme
                                        .onPrimaryContainer
                                  : Theme.of(context).colorScheme.onSurface,
                            ),
                            onPressed: () => Navigator.pop(context, entry.key),
                            icon: Icon(entry.value),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel', '取消')),
            ),
            TextButton(
              onPressed: current == null
                  ? null
                  : () => Navigator.pop(context, '__reset__'),
              child: Text(tr('Reset to default', '恢复默认')),
            ),
          ],
        );
      },
    ),
  );
  if (result == null) return (false, current);
  return (true, result == '__reset__' ? null : result);
}
