import 'dart:io';

import 'package:flutter/services.dart';

import '../../l10n/app_locale.dart';

class WindowsResourceDialog {
  const WindowsResourceDialog();
  static const _channel = MethodChannel('life_manager/file_dialog');

  Future<File?> chooseFile() async {
    if (!Platform.isWindows) {
      throw UnsupportedError(
        tr('Windows file picker only', '仅支持 Windows 文件选择器'),
      );
    }
    final selected = await _channel.invokeMethod<String>('openFile');
    return selected == null ? null : File(selected);
  }

  Future<Directory?> chooseFolder() async {
    if (!Platform.isWindows) {
      throw UnsupportedError(
        tr('Windows folder picker only', '仅支持 Windows 文件夹选择器'),
      );
    }
    final selected = await _channel.invokeMethod<String>('openFolder');
    return selected == null ? null : Directory(selected);
  }

  Future<void> open(String target) async {
    if (!Platform.isWindows) {
      throw UnsupportedError(
        tr('Windows resource opening only', '仅支持在 Windows 上打开资源'),
      );
    }
    await _channel.invokeMethod<void>('openResource', target);
  }
}
