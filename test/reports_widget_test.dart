import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/app/app_controller.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/domain/models.dart';
import 'package:life_manager/l10n/app_locale.dart';
import 'package:life_manager/main.dart';

import 'test_privacy.dart';

void main() {
  testWidgets('reports retain the selected period and totals across languages', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1150, 800));
    final database = AppDatabase(NativeDatabase.memory());
    final repository = LifeRepository(database);
    final controller = AppController(repository);
    final previousLanguage = AppLocale.current;
    addTearDown(() => AppLocale.current = previousLanguage);
    try {
      final task = await repository.addTask(
        const TaskDraft(title: 'Report task'),
      );
      await repository.setComplete(task, true);
      await controller.refresh();
      await controller.setLanguage(AppLanguage.zh);
      controller.navigate(WorkspaceView.reports);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appControllerProvider.overrideWith((ref) => controller),
            privacyOverride,
          ],
          child: const LifeManagerApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('已完成任务'), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      await tester.tap(find.text('最近 30 天'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('最近 7 天').last);
      await tester.pumpAndSettle();
      final range = find.textContaining('本地自然日');
      final dateLabels = MaterialLocalizations.of(tester.element(range));
      expect(
        tester.widget<Text>(range).data,
        contains(dateLabels.formatCompactDate(DateTime.now())),
      );
      expect(find.text('最近 7 天'), findsOneWidget);
      await tester.tap(find.text('最近 7 天'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('自定义范围'));
      await tester.pumpAndSettle();
      expect(find.text('报表日期范围（最多 366 天）'), findsOneWidget);
      await tester.tap(find.byTooltip(dateLabels.closeButtonTooltip));
      await tester.pumpAndSettle();
      expect(find.text('最近 7 天'), findsOneWidget);
      await controller.setLanguage(AppLanguage.en);
      await tester.pumpAndSettle();
      expect(find.text('Statistics and reports'), findsOneWidget);
      expect(find.text('Completed tasks'), findsOneWidget);
      expect(find.text('Last 7 days'), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      expect((await repository.tasks()).single.id, task.id);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await database.close();
      await tester.binding.setSurfaceSize(null);
    }
  });
}
