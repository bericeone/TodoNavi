import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/data/profile_paths.dart';
import 'package:life_manager/domain/hotkeys.dart';
import 'package:life_manager/features/settings/windows_database_file_dialog.dart';
import 'package:life_manager/features/settings/windows_settings_file_dialog.dart';
import 'package:life_manager/features/shared/settings_history_scope.dart';
import 'package:life_manager/features/workspace/windows_resource_dialog.dart';
import 'package:path/path.dart' as path;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Mac shortcuts use Command and retain portable stored bindings', (
    tester,
  ) async {
    final binding = HotkeyBinding.parse('Ctrl+Shift+T')!;
    expect(binding.display, 'Cmd+Shift+T');
    expect(binding.encoded, 'Ctrl+Shift+T');
    expect(binding.activator.meta, isTrue);
    expect(binding.activator.control, isFalse);
    for (final key in ['Q', 'W', 'H', 'M']) {
      expect(HotkeyBinding.parse('Ctrl+$key'), isNull);
    }
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    expect(
      HotkeyBinding.fromKeyEvent(
        KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.keyT,
          logicalKey: LogicalKeyboardKey.keyT,
          timeStamp: Duration.zero,
        ),
      ),
      binding,
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets(
    'Mac settings history responds to Command Z and Shift Command Z',
    (tester) async {
      var undos = 0;
      var redos = 0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SettingsHistoryScope(
            undo: () => undos++,
            redo: () => redos++,
            child: const SizedBox(),
          ),
        ),
      );
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      expect(undos, 1);
      expect(redos, 1);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  test(
    'macOS profile uses Application Support and preserves profile identity',
    () {
      final override = Platform.environment['TODONAVI_DATA_HOME'];
      expect(
        ProfilePaths.dataRoot(),
        override ??
            path.join(
              Platform.environment['HOME']!,
              'Library',
              'Application Support',
            ),
      );
      expect(
        ProfilePaths.activeDirectory().path,
        path.join(ProfilePaths.dataRoot(), 'TodoPilot'),
      );
    },
    skip: !Platform.isMacOS,
  );

  test(
    'Mac file operations use the native desktop channel and handle cancel',
    () async {
      const channel = MethodChannel('life_manager/file_dialog');
      final methods = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            methods.add(call.method);
            return call.method == 'openDatabase'
                ? null
                : '/tmp/todonavi-test.json';
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      expect(await const WindowsDatabaseFileDialog().chooseImport(), isNull);
      expect(
        (await const WindowsDatabaseFileDialog().chooseExport())!.path,
        '/tmp/todonavi-test.json',
      );
      await const WindowsSettingsFileDialog().chooseImport();
      await const WindowsSettingsFileDialog().chooseExport();
      await const WindowsResourceDialog().chooseFile();
      await const WindowsResourceDialog().chooseFolder();
      await const WindowsResourceDialog().open('/tmp/todonavi-test.json');
      expect(methods, [
        'openDatabase',
        'saveDatabase',
        'openSettings',
        'saveSettings',
        'openFile',
        'openFolder',
        'openResource',
      ]);
    },
    skip: !Platform.isMacOS,
  );
}
