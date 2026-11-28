import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/features/shared/windows_window_chrome.dart';

import 'test_locale.dart';

void main() {
  useEnglishTestLocale();

  testWidgets('integrated caption controls use the Windows runner', (
    tester,
  ) async {
    const channel = MethodChannel('life_manager/window_frame');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    var maximized = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'configure':
          return maximized;
        case 'toggleMaximize':
          maximized = !maximized;
          return maximized;
        default:
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    double? inset;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => WindowsWindowChrome(
          dragStart: 238,
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            inset = WindowsWindowChrome.topInsetOf(context);
            return const SizedBox.expand();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(inset, greaterThan(0));
    expect(find.bySemanticsLabel('Minimize window'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('minimize')));
    await tester.tap(find.byKey(const ValueKey('toggleMaximize')));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Restore window'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('close')));
    expect(calls.map((call) => call.method), [
      'configure',
      'minimize',
      'toggleMaximize',
      'close',
    ]);
  });
}
