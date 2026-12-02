import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/sound_preference_store.dart';

/// Named bundled WAV sound effects from `assets/sounds/`.
enum AppSound {
  chestAppear('chest_appear', defaultGain: 0.65, minGapMs: 600),
  chestOpen('chest_open', defaultGain: 0.85, minGapMs: 300),
  fairyHeal('fairy_heal', defaultGain: 0.72, minGapMs: 600),
  getHeart('get_heart', defaultGain: 0.85, minGapMs: 200),
  getRupee('get_rupee', defaultGain: 0.82, minGapMs: 180),
  getSmallItem('get_small_item', defaultGain: 0.78, minGapMs: 250),
  itemFanfare('item_fanfare', defaultGain: 0.80, minGapMs: 1200),
  menuCancel('menu_cancel', defaultGain: 0.68, minGapMs: 140),
  menuCursor('menu_cursor', defaultGain: 0.42, minGapMs: 85),
  menuSelect('menu_select', defaultGain: 0.76, minGapMs: 110),
  naviBonk('navi_bonk', defaultGain: 0.78, minGapMs: 300),
  naviFlyIn('navi_fly_in', defaultGain: 0.82, minGapMs: 350),
  naviFlyOut('navi_fly_out', defaultGain: 0.76, minGapMs: 350),
  naviHello('navi_hello', defaultGain: 0.82, minGapMs: 800),
  naviHey('navi_hey', defaultGain: 0.82, minGapMs: 800),
  naviListen('navi_listen', defaultGain: 0.80, minGapMs: 900),
  naviLook('navi_look', defaultGain: 0.80, minGapMs: 800),
  naviWatchOut('navi_watch_out', defaultGain: 0.78, minGapMs: 800),
  ocarinaNoteD('ocarina_note_d', defaultGain: 0.68, minGapMs: 250),
  puzzleError('puzzle_error', defaultGain: 0.75, minGapMs: 300),
  puzzleSolved('puzzle_solved', defaultGain: 0.82, minGapMs: 600);

  const AppSound(
    this.assetName, {
    this.defaultGain = 0.8,
    this.minGapMs = 120,
  });

  /// File stem under `assets/sounds/<assetName>.wav`.
  final String assetName;

  /// Per-sound relative loudness multiplier combined with master volume.
  final double defaultGain;

  /// Cooldown between repeated plays of the same sound to prevent audio spam.
  final int minGapMs;
}

/// Low-level playback sink (defaults to the desktop native MethodChannel;
/// replaceable in unit tests).
abstract interface class SoundBackend {
  Future<void> play(String assetName, double volume);
  Future<void> stopAll();
}

class _MethodChannelSoundBackend implements SoundBackend {
  const _MethodChannelSoundBackend();

  static const MethodChannel _channel = MethodChannel('life_manager/sound');

  @override
  Future<void> play(String assetName, double volume) async {
    if (!Platform.isWindows && !Platform.isMacOS) return;
    try {
      await _channel.invokeMethod<bool>('play', <String, Object>{
        'name': assetName,
        'volume': volume,
      });
    } catch (_) {
      // Never let audio failures disrupt UI interactions.
    }
  }

  @override
  Future<void> stopAll() async {
    if (!Platform.isWindows && !Platform.isMacOS) return;
    try {
      await _channel.invokeMethod<bool>('stopAll');
    } catch (_) {
      // Ignore shutdown/channel teardown errors.
    }
  }
}

/// Application-wide sound effects coordinator with throttling, user-configurable
/// enable/volume preferences, and automatic silence under `FLUTTER_TEST`.
class SoundService extends ChangeNotifier {
  SoundService({
    SoundBackend? backend,
    DateTime Function()? clock,
    bool? testSilenceOverride,
  }) : _backend = backend ?? const _MethodChannelSoundBackend(),
       _clock = clock ?? DateTime.now,
       _testSilenceOverride = testSilenceOverride;

  static final SoundService instance = SoundService();

  final SoundBackend _backend;
  final DateTime Function() _clock;
  final bool? _testSilenceOverride;

  SoundPreferenceStore? _store;
  SoundPreferences _preferences = const SoundPreferences();
  final Map<AppSound, DateTime> _lastPlayed = <AppSound, DateTime>{};
  int _naviPokeCursor = 0;
  DateTime? _lastNaviPoke;
  int _rapidPokeCount = 0;

  SoundPreferences get preferences => _preferences;
  bool get enabled => _preferences.enabled;
  double get volume => _preferences.volume;

  bool get _silencedInTests =>
      _testSilenceOverride ?? Platform.environment.containsKey('FLUTTER_TEST');

  Future<void> initialize([SoundPreferenceStore? store]) async {
    try {
      _store = store ?? await SoundPreferenceStore.openDefault();
      _preferences = await _store!.load();
      notifyListeners();
    } catch (_) {
      // Fall back to default preferences safely.
    }
  }

  Future<void> setEnabled(bool enabled) async {
    if (_preferences.enabled == enabled) return;
    _preferences = _preferences.copyWith(enabled: enabled);
    notifyListeners();
    if (!enabled) {
      unawaited(_backend.stopAll());
    }
    try {
      await _store?.save(_preferences);
    } catch (_) {}
  }

  Future<void> setVolume(double volume) async {
    final next = volume.clamp(0.0, 1.0);
    if ((_preferences.volume - next).abs() < 0.005) return;
    _preferences = _preferences.copyWith(volume: next);
    notifyListeners();
    try {
      await _store?.save(_preferences);
    } catch (_) {}
  }

  /// Plays [sound] scaled by master volume and optional [gain], respecting
  /// cooldown throttling and user mute preference.
  void play(AppSound sound, {double gain = 1.0, bool force = false}) {
    if (_silencedInTests) return;
    if (!_preferences.enabled || _preferences.volume <= 0.005) return;

    final now = _clock();
    if (!force) {
      final previous = _lastPlayed[sound];
      if (previous != null &&
          now.difference(previous).inMilliseconds < sound.minGapMs) {
        return;
      }
    }
    _lastPlayed[sound] = now;

    final effectiveVolume =
        (_preferences.volume * sound.defaultGain * gain).clamp(0.0, 1.0);
    if (effectiveVolume <= 0.005) return;
    unawaited(_backend.play(sound.assetName, effectiveVolume));
  }

  /// Playful rotating Navi greeting when poking the fairy perch; rapid poking
  /// triggers the classic `navi_bonk` easter egg!
  void playNaviPoke() {
    final now = _clock();
    if (_lastNaviPoke != null &&
        now.difference(_lastNaviPoke!).inMilliseconds < 650) {
      _rapidPokeCount++;
    } else {
      _rapidPokeCount = 0;
    }
    _lastNaviPoke = now;

    if (_rapidPokeCount >= 2) {
      _rapidPokeCount = 0;
      play(AppSound.naviBonk, force: true);
      return;
    }

    const greetings = <AppSound>[
      AppSound.naviHey,
      AppSound.naviHello,
      AppSound.naviLook,
      AppSound.naviListen,
    ];
    final next = greetings[_naviPokeCursor % greetings.length];
    _naviPokeCursor++;
    play(next, force: true);
  }

  void stopAll() {
    if (_silencedInTests) return;
    unawaited(_backend.stopAll());
  }
}
