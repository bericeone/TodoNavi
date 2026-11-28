import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/app/sound_service.dart';
import 'package:life_manager/data/sound_preference_store.dart';
import 'package:path/path.dart' as p;

class _FakeSoundBackend implements SoundBackend {
  final List<(String, double)> played = [];
  int stopAllCalls = 0;

  @override
  Future<void> play(String assetName, double volume) async {
    played.add((assetName, volume));
  }

  @override
  Future<void> stopAll() async {
    stopAllCalls++;
  }
}

void main() {
  test('every AppSound maps to an existing bundled 16-bit WAV file', () {
    for (final sound in AppSound.values) {
      final file = File(p.join('assets', 'sounds', '${sound.assetName}.wav'));
      expect(
        file.existsSync(),
        isTrue,
        reason: 'Missing sound asset: ${file.path}',
      );
      expect(file.lengthSync(), greaterThan(44));
    }
  });

  test('SoundService respects enabled toggle, volume scaling, and throttling', () async {
    var now = DateTime(2026, 11, 28, 12, 0, 0);
    final backend = _FakeSoundBackend();
    final service = SoundService(
      backend: backend,
      clock: () => now,
      testSilenceOverride: false,
    );

    // Plays with scaled volume.
    service.play(AppSound.menuSelect);
    expect(backend.played.length, 1);
    expect(backend.played.first.$1, 'menu_select');
    expect(backend.played.first.$2, closeTo(0.55 * AppSound.menuSelect.defaultGain, 0.001));

    // Cooldown throttles rapid duplicate calls.
    now = now.add(const Duration(milliseconds: 30));
    service.play(AppSound.menuSelect);
    expect(backend.played.length, 1);

    // After cooldown, plays again.
    now = now.add(const Duration(milliseconds: 150));
    service.play(AppSound.menuSelect);
    expect(backend.played.length, 2);

    // Disabling mutes future plays and calls stopAll.
    await service.setEnabled(false);
    expect(backend.stopAllCalls, 1);
    now = now.add(const Duration(seconds: 2));
    service.play(AppSound.getRupee, force: true);
    expect(backend.played.length, 2);
  });

  test('playNaviPoke rotates greetings and triggers navi_bonk on rapid triple-poke', () {
    var now = DateTime(2026, 11, 28, 12, 0, 0);
    final backend = _FakeSoundBackend();
    final service = SoundService(
      backend: backend,
      clock: () => now,
      testSilenceOverride: false,
    );

    service.playNaviPoke();
    now = now.add(const Duration(seconds: 2));
    service.playNaviPoke();
    expect(backend.played.map((e) => e.$1).toList(), ['navi_hey', 'navi_hello']);

    // Rapid triple-poke within 650ms intervals triggers navi_bonk!
    now = now.add(const Duration(milliseconds: 200));
    service.playNaviPoke();
    now = now.add(const Duration(milliseconds: 200));
    service.playNaviPoke();
    expect(backend.played.last.$1, 'navi_bonk');
  });

  test('SoundPreferenceStore saves and reloads preferences atomically', () async {
    final dir = await Directory.systemTemp.createTemp('todonavi-sound-test-');
    try {
      final store = SoundPreferenceStore(
        File(p.join(dir.path, 'sound-preferences.json')),
      );
      expect((await store.load()).enabled, isTrue);
      await store.save(const SoundPreferences(enabled: false, volume: 0.75));
      final loaded = await store.load();
      expect(loaded.enabled, isFalse);
      expect(loaded.volume, closeTo(0.75, 0.001));
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
