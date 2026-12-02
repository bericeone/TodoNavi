import 'test_privacy.dart';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/app/app_controller.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/domain/habits.dart';
import 'package:life_manager/domain/models.dart';
import 'package:life_manager/domain/recurrence.dart';
import 'package:life_manager/l10n/app_locale.dart';
import 'package:life_manager/main.dart';

void main() {
  testWidgets('Habits view creates and corrects a daily Yes/No log', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 700));
    final database = AppDatabase(NativeDatabase.memory());
    final repository = LifeRepository(database);
    final controller = AppController(repository);
    await controller.setLanguage(AppLanguage.en);
    await controller.refresh();
    try {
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
      await tester.tap(find.widgetWithText(ListTile, 'Habits'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('About this view'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('rest days without counting a miss'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('About this view'));
      await tester.pumpAndSettle();
      expect(
        find.text('No habits yet. Create one to track daily progress.'),
        findsOneWidget,
      );
      await tester.tap(find.text('New habit'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Title *'),
        'Drink water',
      );
      await tester.tap(find.text('Create habit'));
      await tester.pumpAndSettle();
      expect(find.text('Drink water'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect((await repository.habitEntries()).single.value, 1);
      expect(find.textContaining('Target met'), findsOneWidget);
      await tester.tap(find.text('Not done'));
      await tester.pumpAndSettle();
      expect((await repository.habitEntries()).single.value, 0);
      expect(find.textContaining('Target missed'), findsOneWidget);
      expect(
        (await database
                .customSelect('SELECT COUNT(*) AS n FROM habit_entry_history')
                .getSingle())
            .read<int>('n'),
        2,
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await database.close();
      await tester.binding.setSurfaceSize(null);
    }
  });

  testWidgets(
    'Chinese habit editing and logs preserve custom units in English',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 800));
      final database = AppDatabase(NativeDatabase.memory());
      final repository = LifeRepository(database);
      final controller = AppController(repository);
      final now = DateTime.now();
      final day = localDate(now);
      await repository.addHabit(
        HabitDraft(
          title: 'Walk',
          kind: HabitKind.minimum,
          target: 2,
          unit: 'km',
          rule: RecurrenceRule(
            kind: RecurrenceKind.weekdays,
            startDate: day,
            weekdays: {now.weekday},
          ),
        ),
      );
      await controller.setLanguage(AppLanguage.zh);
      await controller.refresh();
      try {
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
        await tester.tap(find.widgetWithText(ListTile, '习惯'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('编辑习惯'));
        await tester.pumpAndSettle();
        expect(find.text('至少达到目标值'), findsOneWidget);
        final title = find.byKey(const ValueKey('habit-editor-title'));
        await tester.enterText(title, '');
        await tester.tap(find.text('保存习惯'));
        await tester.pumpAndSettle();
        expect(find.text('请输入习惯标题。'), findsOneWidget);
        await tester.enterText(title, 'Walk 2 km');
        final form = find.byKey(const ValueKey('habit-editor-form-list'));
        await tester.scrollUntilVisible(
          find.text('周一'),
          100,
          scrollable: find.descendant(of: form, matching: find.byType(Scrollable)).first,
        );
        await tester.pumpAndSettle();
        expect(find.byTooltip('星期一'), findsOneWidget);
        await tester.tap(find.text('保存习惯'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('记录数值'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, '实际完成（km）'),
          '2.5',
        );
        await tester.tap(find.text('保存打卡'));
        await tester.pumpAndSettle();
        final parsed = DateTime.parse(day);
        final chineseDate = '${parsed.year}/${parsed.month}/${parsed.day}';
        expect(find.text('$chineseDate · 已达标 · 2.5 km'), findsOneWidget);
        expect(find.text('本周 1/1 · 完成率 100%'), findsOneWidget);
        await controller.setLanguage(AppLanguage.en);
        await tester.pumpAndSettle();
        expect(find.text('Walk 2 km'), findsOneWidget);
        final englishDate = MaterialLocalizations.of(
          tester.element(find.text('Walk 2 km').first),
        ).formatCompactDate(parsed);
        expect(find.text('$englishDate · Target met · 2.5 km'), findsOneWidget);
        expect(find.text('Week 1/1 · 100%'), findsOneWidget);
        expect((await repository.habits()).single.rule.weekdays, {now.weekday});
        expect((await repository.habitEntries()).single.value, 2.5);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await database.close();
        await tester.binding.setSurfaceSize(null);
      }
    },
  );
}
