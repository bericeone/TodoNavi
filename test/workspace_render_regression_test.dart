import 'test_privacy.dart';

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/app/app_controller.dart';
import 'package:life_manager/l10n/app_locale.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/features/shared/liquid_glass.dart';
import 'package:life_manager/features/shared/liquid_glass_nav.dart';
import 'package:life_manager/main.dart';

import 'test_locale.dart';

void main() {
  useEnglishTestLocale();
  testWidgets(
    'workspace keeps one visible indicator during sidebar navigation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 710));
      final database = AppDatabase(NativeDatabase.memory());
      final controller = AppController(LifeRepository(database));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer();
      try {
        await controller.refresh();
        await controller.setLanguage(AppLanguage.en);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appControllerProvider.overrideWith((ref) => controller),
              privacyOverride,
            ],
            child: const LifeManagerApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Contributors', skipOffstage: false), findsNothing);
        expect(find.text('Reports', skipOffstage: false), findsOneWidget);

        final indicator = find.descendant(
          of: find.byType(LiquidGlassNavTrack),
          matching: find.byType(LiquidGlassSurface),
        );
        final calendar = find.widgetWithText(ListTile, 'Calendar');
        final origin = tester.getCenter(indicator).dy;
        final destination = tester.getCenter(calendar).dy;
        expect(destination - origin, greaterThan(100));

        final target = tester.getCenter(calendar);
        await mouse.moveTo(target);
        await tester.pumpAndSettle();
        await mouse.down(target);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 110));
        await mouse.up();
        final positions = <double>[];
        for (var frame = 0; frame < 24; frame++) {
          if (frame < 7) await mouse.moveTo(target + Offset(frame * 8.0, 0));
          await tester.pump(const Duration(milliseconds: 16));
          expect(indicator, findsOneWidget, reason: 'frame $frame');
          positions.add(tester.getCenter(indicator).dy);
        }
        expect(positions.first, closeTo(origin, 3));
        expect(
          positions
              .where((y) => y > origin + 10 && y < destination - 10)
              .length,
          greaterThanOrEqualTo(6),
          reason: 'indicator coordinates: $positions',
        );
        expect(positions.last, closeTo(destination, 3));
      } finally {
        await mouse.removePointer();
        await tester.pumpWidget(const SizedBox.shrink());
        await database.close();
        await tester.binding.setSurfaceSize(null);
      }
    },
  );

  testWidgets('one task stays one row and checkbox through repeated hover', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    final database = AppDatabase(NativeDatabase.memory());
    final repository = LifeRepository(database);
    final controller = AppController(repository);
    await controller.refresh();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    try {
      await controller.setLanguage(AppLanguage.en);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appControllerProvider.overrideWith((ref) => controller),
            privacyOverride,
          ],
          child: const LifeManagerApp(),
        ),
      );
      await tester.tap(find.text('All tasks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New task'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Title *'),
        'Hover target',
      );
      await tester.tap(find.text('Create task'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close details'));
      await tester.pumpAndSettle();
      final checkbox = find.byType(Checkbox);
      expect(checkbox, findsOneWidget);
      for (var i = 0; i < 6; i++) {
        await mouse.moveTo(tester.getCenter(checkbox));
        await tester.pump(const Duration(milliseconds: 600));
        expect(checkbox, findsOneWidget);
        expect(find.text('Hover target'), findsOneWidget);
        await mouse.moveTo(tester.getCenter(find.text('Hover target').first));
        await tester.pump(const Duration(milliseconds: 100));
        await mouse.moveTo(tester.getCenter(find.byTooltip('Task actions')));
        await tester.pump(const Duration(milliseconds: 600));
        expect(checkbox, findsOneWidget);
        await mouse.moveTo(const Offset(1000, 600));
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(tester.takeException(), isNull);
    } finally {
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox.shrink());
      await database.close();
      await tester.binding.setSurfaceSize(null);
    }
  });

  testWidgets('category creation remains stable while add control is hovered', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    final database = AppDatabase(NativeDatabase.memory());
    final repository = LifeRepository(database);
    final controller = AppController(repository);
    await controller.refresh();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    try {
      await controller.setLanguage(AppLanguage.en);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appControllerProvider.overrideWith((ref) => controller),
            privacyOverride,
          ],
          child: const LifeManagerApp(),
        ),
      );
      final add = find.byTooltip('Add category');
      await tester.scrollUntilVisible(
        add,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await mouse.moveTo(tester.getCenter(add));
        await tester.pump(const Duration(milliseconds: 600));
        await mouse.moveTo(const Offset(1000, 600));
        await tester.pump(const Duration(milliseconds: 150));
      }
      await mouse.moveTo(tester.getCenter(add));
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Name'),
        'University',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('University'), findsOneWidget);
      expect((await repository.categories()).single.name, 'University');
      expect(tester.takeException(), isNull);
    } finally {
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox.shrink());
      await database.close();
      await tester.binding.setSurfaceSize(null);
    }
  });
}
