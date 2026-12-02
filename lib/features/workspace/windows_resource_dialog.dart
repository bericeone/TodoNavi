import 'dart:io';

import 'package:flutter/services.dart';

import '../../l10n/app_locale.dart';

class WindowsResourceDialog {
  const WindowsResourceDialog();
  static const _channel = MethodChannel('life_manager/file_dialog');

  Future<File?> chooseFile() async {
    if (!Platform.isWindows && !Platform.isMacOS) {
      throw UnsupportedError(
        tr('File picker requires Windows or macOS', '文件选择器支持 Windows 和 macOS'),
      );
    }
    final selected = await _channel.invokeMethod<String>('openFile');
    return selected == null ? null : File(selected);
  }

  Future<Directory?> chooseFolder() async {
    if (!Platform.isWindows && !Platform.isMacOS) {
      throw UnsupportedError(
        tr('Folder picker requires Windows or macOS', '文件夹选择器支持 Windows 和 macOS'),
      );
    }
    final selected = await _channel.invokeMethod<String>('openFolder');
    return selected == null ? null : Directory(selected);
  }

  Future<void> open(String target) async {
    if (!Platform.isWindows && !Platform.isMacOS) {
      throw UnsupportedError(
        tr('Resource opening requires Windows or macOS', '支持在 Windows 和 macOS 上打开资源'),
      );
    }
    await _channel.invokeMethod<void>('openResource', target);
  }
}
