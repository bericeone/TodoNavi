import 'dart:io';

import 'package:flutter/services.dart';

import '../../l10n/app_locale.dart';

class WindowsSettingsFileDialog {
  const WindowsSettingsFileDialog();

  static const _channel = MethodChannel('life_manager/file_dialog');

  Future<File?> chooseImport() => _choose('openSettings');
  Future<File?> chooseExport() => _choose('saveSettings');

  Future<File?> _choose(String method) async {
    if (!Platform.isWindows && !Platform.isMacOS) {
      throw UnsupportedError(
        tr(
          'Settings file dialogs are available on Windows and macOS.',
          '设置文件对话框支持 Windows 和 macOS 系统。',
        ),
      );
    }
    final selected = await _channel.invokeMethod<String>(method);
    return selected == null ? null : File(selected);
  }
}
