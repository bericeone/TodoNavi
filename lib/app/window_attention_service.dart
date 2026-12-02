import 'dart:io';

import 'package:flutter/services.dart';

/// Snapshot of the host desktop window's focus and visibility state.
class HostWindowState {
  const HostWindowState({
    this.focused = true,
    this.minimized = false,
    this.visible = true,
  });

  final bool focused;
  final bool minimized;
  final bool visible;

  bool get needsAttention => !focused || minimized || !visible;
}

/// Platform sink for taskbar flashing and optional window wake on Windows.
abstract interface class WindowAttentionBackend {
  Future<HostWindowState> getWindowState();
  Future<bool> flashTaskbar();
  Future<bool> bringToFront();
}

class _MethodChannelWindowAttentionBackend implements WindowAttentionBackend {
  const _MethodChannelWindowAttentionBackend();

  static const MethodChannel _channel = MethodChannel(
    'life_manager/window_attention',
  );

  @override
  Future<HostWindowState> getWindowState() async {
    if (!Platform.isWindows) return const HostWindowState();
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getWindowState',
      );
      if (raw == null) return const HostWindowState();
      return HostWindowState(
        focused: raw['focused'] == true,
        minimized: raw['minimized'] == true,
        visible: raw['visible'] != false,
      );
    } catch (_) {
      return const HostWindowState();
    }
  }

  @override
  Future<bool> flashTaskbar() async {
    if (!Platform.isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('flashTaskbar') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> bringToFront() async {
    if (!Platform.isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('bringToFront') ?? false;
    } catch (_) {
      return false;
    }
  }
}

/// Coordinates non-intrusive Windows taskbar alerts and opt-in window wake
/// when a reminder fires while TodoNavi is minimized or in the background.
class WindowAttentionService {
  WindowAttentionService({
    WindowAttentionBackend? backend,
    bool? testSilenceOverride,
  }) : _backend = backend ?? const _MethodChannelWindowAttentionBackend() {
    _testSilenceOverride = testSilenceOverride;
  }

  static final WindowAttentionService instance = WindowAttentionService();

  final WindowAttentionBackend _backend;
  late final bool? _testSilenceOverride;

  bool get _silencedInTests =>
      _testSilenceOverride ?? Platform.environment.containsKey('FLUTTER_TEST');

  Future<HostWindowState> getWindowState() async {
    if (_silencedInTests) return const HostWindowState();
    return _backend.getWindowState();
  }

  /// Alerts the user when the main window is unfocused or minimized.
  /// Returns `true` if a background attention action was triggered.
  Future<bool> notifyIfBackground({required bool wakeWindow}) async {
    if (_silencedInTests) return false;
    final state = await _backend.getWindowState();
    if (!state.needsAttention) return false;
    if (wakeWindow) {
      return _backend.bringToFront();
    }
    return _backend.flashTaskbar();
  }
}
