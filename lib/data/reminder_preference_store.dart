import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../domain/reminders.dart';
import 'profile_paths.dart';

/// Profile-scoped atomic JSON store for [ReminderPreferences] (`reminder-preferences.json`).
class ReminderPreferenceStore {
  ReminderPreferenceStore(this.file);

  final File file;

  static Future<ReminderPreferenceStore> openDefault() async {
    final dir = ProfilePaths.activeDirectory();
    return ReminderPreferenceStore(
      File(p.join(dir.path, 'reminder-preferences.json')),
    );
  }

  Future<ReminderPreferences> load() async {
    try {
      if (!await file.exists()) return const ReminderPreferences();
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map<String, Object?>) {
        return ReminderPreferences.fromJson(decoded);
      }
      if (decoded is Map) {
        return ReminderPreferences.fromJson(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
    } catch (_) {
      // Preserve unreadable preference files without deleting or resetting.
    }
    return const ReminderPreferences();
  }

  Future<void> save(ReminderPreferences prefs) =>
      _writeJsonAtomically(file, prefs.toJson());
}

/// Profile-scoped atomic JSON store for [ReminderRuntimeState] (`reminder-state.json`):
/// habit reminder slot claims + active snoozed reminders.
class ReminderStateStore {
  ReminderStateStore(this.file);

  final File file;

  static Future<ReminderStateStore> openDefault() async {
    final dir = ProfilePaths.activeDirectory();
    return ReminderStateStore(
      File(p.join(dir.path, 'reminder-state.json')),
    );
  }

  Future<ReminderRuntimeState> load() async {
    try {
      if (!await file.exists()) return const ReminderRuntimeState();
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map<String, Object?>) {
        return ReminderRuntimeState.fromJson(decoded);
      }
      if (decoded is Map) {
        return ReminderRuntimeState.fromJson(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
    } catch (_) {
      // Preserve unreadable state files without deleting or resetting.
    }
    return const ReminderRuntimeState();
  }

  Future<void> save(ReminderRuntimeState state) =>
      _writeJsonAtomically(file, state.toJson());
}

Future<void> _writeJsonAtomically(File file, Map<String, Object?> payload) async {
  await file.parent.create(recursive: true);
  final encoded = const JsonEncoder.withIndent('  ').convert(payload);
  final temp = File('${file.path}.tmp');
  await temp.writeAsString(encoded, flush: true);
  if (await file.exists()) {
    try {
      await temp.rename(file.path);
      return;
    } catch (_) {
      await file.writeAsString(encoded, flush: true);
      if (await temp.exists()) await temp.delete();
      return;
    }
  }
  await temp.rename(file.path);
}
