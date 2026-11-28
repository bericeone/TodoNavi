import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'profile_paths.dart';

/// User preferences for TodoNavi's bundled UI & Navi sound effects.
@immutable
class SoundPreferences {
  const SoundPreferences({
    this.enabled = true,
    this.volume = 0.55,
  });

  final bool enabled;
  final double volume;

  SoundPreferences copyWith({bool? enabled, double? volume}) =>
      SoundPreferences(
        enabled: enabled ?? this.enabled,
        volume: (volume ?? this.volume).clamp(0.0, 1.0),
      );

  Map<String, Object?> toJson() => <String, Object?>{
    'version': 1,
    'enabled': enabled,
    'volume': volume,
  };

  factory SoundPreferences.fromJson(Map<String, Object?> json) {
    final enabled = json['enabled'] is bool ? json['enabled']! as bool : true;
    final rawVol = json['volume'];
    final volume = rawVol is num ? rawVol.toDouble().clamp(0.0, 1.0) : 0.55;
    return SoundPreferences(enabled: enabled, volume: volume);
  }
}

/// Profile-scoped atomic JSON store for [SoundPreferences] (kept separate from
/// SQLite Schema 22).
class SoundPreferenceStore {
  SoundPreferenceStore(this.file);

  final File file;

  static Future<SoundPreferenceStore> openDefault() async {
    final dir = ProfilePaths.activeDirectory();
    return SoundPreferenceStore(File(p.join(dir.path, 'sound-preferences.json')));
  }

  Future<SoundPreferences> load() async {
    try {
      if (!await file.exists()) return const SoundPreferences();
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map<String, Object?>) {
        return SoundPreferences.fromJson(decoded);
      }
      if (decoded is Map) {
        return SoundPreferences.fromJson(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
    } catch (_) {
      // Preserve unreadable preference files without deleting or resetting.
    }
    return const SoundPreferences();
  }

  Future<void> save(SoundPreferences prefs) async {
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(prefs.toJson()),
      flush: true,
    );
    if (await file.exists()) {
      try {
        await temp.rename(file.path);
        return;
      } catch (_) {
        await file.writeAsString(
          const JsonEncoder.withIndent('  ').convert(prefs.toJson()),
          flush: true,
        );
        if (await temp.exists()) await temp.delete();
        return;
      }
    }
    await temp.rename(file.path);
  }
}
