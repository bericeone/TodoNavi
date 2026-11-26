import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/app/app_controller.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/appearance_preference_store.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/domain/appearance.dart';
import 'package:life_manager/domain/task_view_preferences.dart';
import 'package:life_manager/l10n/app_locale.dart';

void main() {
  test('saving a language preserves an unreadable preferences file', () async {
    final directory = await Directory.systemTemp.createTemp(
      'todorbit-invalid-appearance-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/appearance-settings.json');
    const original = '{"language":';
    await file.writeAsString(original);
    final store = AppearancePreferenceStore(file);
    await expectLater(
      store.saveLanguage(AppLanguage.en),
      throwsFormatException,
    );
    expect(await file.readAsString(), original);

    await file.writeAsString('{"theme":"dark"}');
    await store.saveLanguage(AppLanguage.en);
    expect(await store.load(), ThemeModePreference.dark);
    expect(await store.loadLanguage(), AppLanguage.en);
  });

  test(
    'a second Windows writer waits and merges the latest profile settings',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'todorbit-shared-appearance-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/appearance-settings.json');
      final store = AppearancePreferenceStore(file);
      final writer = await File('${file.path}.lock')
          .open(mode: FileMode.append);
      await writer.lock(FileLock.exclusive, 0, 1);
      final save = store.saveLanguage(AppLanguage.en);
      try {
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(await store.loadLanguage(), AppLanguage.zh);
        await file.writeAsString('{"theme":"dark","firstWeekday":1}');
      } finally {
        await writer.close();
        await save;
      }
      expect(await store.loadLanguage(), AppLanguage.en);
      expect(await store.load(), ThemeModePreference.dark);
      expect(await store.loadFirstWeekday(), DateTime.monday);
    },
    skip: !Platform.isWindows,
  );

  test(
    'saving language alongside appearance preferences preserves both',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'todorbit-language-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/appearance-settings.json');
      final store = AppearancePreferenceStore(file);

      expect(await store.loadLanguage(), AppLanguage.zh);
      await Future.wait([
        store.saveLanguage(AppLanguage.en),
        store.saveFirstWeekday(DateTime.monday),
      ]);

      final reopened = AppearancePreferenceStore(file);
      expect(await reopened.loadLanguage(), AppLanguage.en);
      expect(await reopened.loadFirstWeekday(), DateTime.monday);
      await reopened.saveLanguage(AppLanguage.zh);
      expect(
        await AppearancePreferenceStore(file).loadLanguage(),
        AppLanguage.zh,
      );
    },
  );

  test('appearance persists and synchronizes between process stores', () async {
    final directory = await Directory.systemTemp.createTemp(
      'life-manager-appearance-test-',
    );
    final file = File(
      '${directory.path}${Platform.pathSeparator}appearance.json',
    );
    final firstDatabase = AppDatabase(NativeDatabase.memory());
    final first = AppController(
      LifeRepository(firstDatabase),
      appearanceStore: AppearancePreferenceStore(file),
    );
    try {
      await first.initialize();
      await first.setTheme(ThemeModePreference.dark);
      final secondProcessStore = AppearancePreferenceStore(file);
      expect(await secondProcessStore.load(), ThemeModePreference.dark);

      await secondProcessStore.save(ThemeModePreference.light);
      await first.reloadTheme();
      expect(first.theme, ThemeModePreference.light);
      expect(
        await AppearancePreferenceStore(file).load(),
        ThemeModePreference.light,
      );
      expect(
        first.taskViewPreferences.newTaskPlannedDay,
        NewTaskPlannedDay.today,
      );
      await first.setTaskViewPreferences(
        const TaskViewPreferences(
          newTaskPlannedDay: NewTaskPlannedDay.noDate,
          keepCompletedVisible: true,
          compositionTextDisplay: CompositionTextDisplay.full,
        ),
      );
      final persisted = await secondProcessStore.loadTaskViewPreferences();
      expect(persisted.newTaskPlannedDay, NewTaskPlannedDay.noDate);
      expect(persisted.keepCompletedVisible, isTrue);
      expect(persisted.compositionTextDisplay, CompositionTextDisplay.full);
      expect(await secondProcessStore.load(), ThemeModePreference.light);
    } finally {
      await firstDatabase.close();
      await directory.delete(recursive: true);
    }
  });
}
