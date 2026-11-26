import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../domain/appearance.dart';
import '../domain/task_view_preferences.dart';
import '../domain/hotkeys.dart';
import '../l10n/app_locale.dart';
import 'profile_paths.dart';

class AppearancePreferenceStore {
  AppearancePreferenceStore(this.file);

  final File file;
  Future<void> _pendingWrites = Future<void>.value();

  static Future<AppearancePreferenceStore> openDefault() async {
    final directory = ProfilePaths.activeDirectory();
    await directory.create(recursive: true);
    return AppearancePreferenceStore(
      File(path.join(directory.path, 'appearance-settings.json')),
    );
  }

  Future<ThemeModePreference> load() async => _theme(await _read());

  ThemeModePreference _theme(Map<String, dynamic> data) {
    final name = data['theme']?.toString().toLowerCase();
    return ThemeModePreference.values.firstWhere(
      (item) => item.name == name,
      orElse: () => ThemeModePreference.system,
    );
  }

  Future<void> save(ThemeModePreference theme) =>
      _update({'theme': theme.name});

  Future<AppLanguage> loadLanguage() async {
    final code = (await _read())['language']?.toString();
    return AppLanguage.fromCode(code);
  }

  Future<void> saveLanguage(AppLanguage language) =>
      _update({'language': language.code});

  Future<ThemeCustomization> loadCustomization() async =>
      _customization(await _read());

  ThemeCustomization _customization(Map<String, dynamic> data) {
    final value = data['customization'];
    try {
      final parsed = value == null
          ? const ThemeCustomization()
          : ThemeCustomization.fromJson(value);
      final opacity = data['widgetOpacity'];
      return opacity is int && opacity >= 0 && opacity <= 100
          ? parsed.copyWith(widgetOpacity: opacity)
          : parsed;
    } on FormatException {
      return const ThemeCustomization();
    }
  }

  Future<
    ({
      ThemeModePreference theme,
      AppLanguage language,
      ThemeCustomization customization,
    })
  >
  loadAppearance({bool requireValid = false}) async {
    final data = await _read(requireValid: requireValid);
    return (
      theme: _theme(data),
      language: AppLanguage.fromCode(data['language']?.toString()),
      customization: _customization(data),
    );
  }

  Future<void> saveCustomization(ThemeCustomization value) => _update({
    'customization': value.toJson(),
    'widgetOpacity': value.widgetOpacity,
  });

  Future<TaskViewPreferences> loadTaskViewPreferences() async {
    final data = await _read();
    return TaskViewPreferences(
      newTaskPlannedDay: data['newTaskPlannedDay'] == 'noDate'
          ? NewTaskPlannedDay.noDate
          : NewTaskPlannedDay.today,
      keepCompletedVisible: data['keepCompletedVisible'] == true,
      spellCheckEnabled: data['spellCheckEnabled'] != false,
      compositionTextDisplay: data['compositionTextDisplay'] == 'full'
          ? CompositionTextDisplay.full
          : CompositionTextDisplay.compact,
    );
  }

  Future<void> saveTaskViewPreferences(TaskViewPreferences value) => _update({
    'newTaskPlannedDay': value.newTaskPlannedDay.name,
    'keepCompletedVisible': value.keepCompletedVisible,
    'spellCheckEnabled': value.spellCheckEnabled,
    'compositionTextDisplay': value.compositionTextDisplay.name,
  });

  Future<HotkeyPreferences> loadHotkeys() async =>
      HotkeyPreferences.fromJson((await _read())['hotkeys']);

  Future<void> saveHotkeys(HotkeyPreferences value) =>
      _update({'hotkeys': value.toJson()});

  Future<int> loadFirstWeekday() async {
    final value = (await _read())['firstWeekday'];
    return value is int && value >= 1 && value <= 7 ? value : 7;
  }

  Future<void> saveFirstWeekday(int value) async {
    if (value < 1 || value > 7) throw ArgumentError.value(value);
    await _update({'firstWeekday': value});
  }

  Future<String?> loadLastCalendarMode() async {
    final value = (await _read())['lastCalendarMode'];
    return value is String && const ['day', 'week', 'month'].contains(value)
        ? value
        : null;
  }

  Future<void> saveLastCalendarMode(String value) async {
    if (!const ['day', 'week', 'month'].contains(value)) {
      throw ArgumentError.value(value);
    }
    await _update({'lastCalendarMode': value});
  }

  Future<List<String>> loadSidebarOrder(List<String> defaults) async {
    final value = (await _read())['sidebarOrder'];
    if (value is! List) return List.of(defaults);
    final saved = value.whereType<String>().where(defaults.contains).toSet();
    return [...saved, ...defaults.where((item) => !saved.contains(item))];
  }

  Future<void> saveSidebarOrder(List<String> value) =>
      _update({'sidebarOrder': List.of(value)});

  Future<void> _update(Map<String, dynamic> changes) {
    final write = _pendingWrites.then((_) async {
      await file.parent.create(recursive: true);
      // The Windows companion locks the same byte before updating this file.
      final lock = await File('${file.path}.lock').open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.blockingExclusive, 0, 1);
        await _write({...await _read(requireValid: true), ...changes});
      } finally {
        await lock.close();
      }
    });
    _pendingWrites = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }

  Future<Map<String, dynamic>> _read({bool requireValid = false}) async {
    if (!await file.exists()) return {};
    try {
      final value = jsonDecode(await file.readAsString());
      if (value is Map<String, dynamic>) return value;
      throw const FormatException('Expected an appearance settings object');
    } on FormatException {
      if (requireValid) rethrow;
      // Use defaults for display while preserving the original file.
    }
    return {};
  }

  Future<void> _write(Map<String, dynamic> value) async {
    final temporary = File('${file.path}.dart.tmp');
    await temporary.writeAsString(
      const JsonEncoder.withIndent('  ').convert(value),
      flush: true,
    );
    await temporary.rename(file.path);
  }
}
