import 'dart:io';

import 'package:flutter/services.dart';

import '../../l10n/app_locale.dart';

class WindowsDatabaseFileDialog {
  const WindowsDatabaseFileDialog();

  static const _channel = MethodChannel('life_manager/file_dialog');

  Future<File?> chooseImport() => _choose('openDatabase');
  Future<File?> chooseExport() => _choose('saveDatabase');

  Future<File?> _choose(String method) async {
    if (!Platform.isWindows) {
      throw UnsupportedError(
        tr(
          'Database file dialogs are Windows only.',
          '数据库文件对话框仅支持 Windows 系统。',
        ),
      );
    }
    final selected = await _channel.invokeMethod<String>(method);
    return selected == null ? null : File(selected);
  }
}
