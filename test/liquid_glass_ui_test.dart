import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/domain/appearance.dart';
import 'package:life_manager/features/shared/about_view_button.dart';
import 'package:life_manager/features/shared/liquid_glass.dart';
import 'package:life_manager/features/shared/liquid_glass_menu.dart';
import 'package:life_manager/features/shared/liquid_glass_nav.dart';
import 'package:life_manager/features/shared/onetake_controls.dart';
import 'package:life_manager/theme/onetake_theme.dart';

ThemeData _testTheme(Brightness brightness) {
  final palette = brightness == Brightness.dark
      ? ThemePalette.dark
      : ThemePalette.light;
  final ot = OnetakeTheme.fromPalette(brightness, palette);
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    extensions: [ot],
  );
}

void main() {
  test(
    'LiquidSpringCurve settles deterministically with Q-bounce overshoot',
    () {
      expect(LiquidSpringCurve.dropletPop.transform(0.0), 0.0);
      expect(LiquidSpringCurve.dropletPop.transform(1.0), 1.0);
      // Mid-flight overshoot exceeds 1.0 for authentic Q-bounce feel.
      final peak = [
        for (var i = 1; i < 40; i++)
          LiquidSpringCurve.dropletPop.transform(i / 40.0),
      ].reduce((a, b) => a > b ? a : b);
      expect(peak, greaterThan(1.03));
      expect(peak, lessThan(1.16));
    },
  );

  testWidgets(
    'LiquidGlassButton & LiquidGlassIconButton handle hover, press, and disabled states in light & dark themes',
    (tester) async {
      var primaryClicks = 0;
      var iconClicks = 0;

      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: _testTheme(brightness),
            home: Scaffold(
              body: Center(
                child: Wrap(
                  spacing: 12,
                  children: [
                    LiquidGlassButton(
                      tone: LiquidGlassTone.primary,
                      icon: Icons.add,
                      label: 'New task',
                      onPressed: () => primaryClicks++,
                    ),
                    const LiquidGlassButton(
                      tone: LiquidGlassTone.clear,
                      icon: Icons.auto_fix_high,
                      label: 'Disabled',
                      onPressed: null,
                    ),
                    LiquidGlassIconButton(
                      tooltip: 'Quick action',
                      onPressed: () => iconClicks++,
                      icon: const Icon(Icons.bolt_outlined),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer();
        await mouse.moveTo(tester.getCenter(find.text('New task')));
        await tester.pump(const Duration(milliseconds: 60));
        await mouse.moveTo(
          tester.getCenter(find.text('New task')) + const Offset(16, 4),
        );
        await tester.pump(const Duration(milliseconds: 60));
        await mouse.removePointer();

        await tester.tap(find.text('New task'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Disabled'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Quick action'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      }

      expect(primaryClicks, 2);
      expect(iconClicks, 2);
    },
  );

  testWidgets(
    'LiquidGlassMenuButton exudes droplet, renders mid-flight liquid bridge without overflow, selects item, and supports Escape',
    (tester) async {
      String? selected;

      await tester.pumpWidget(
        MaterialApp(
          theme: _testTheme(Brightness.light),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: LiquidGlassMenuButton<String>(
                  tooltip: 'Main menu',
                  preferRightAlign: true,
                  onSelected: (value) => selected = value,
                  itemBuilder: (_) => const [
                    LiquidGlassMenuItem(
                      value: 'edit',
                      icon: Icons.edit_outlined,
                      label: 'Edit task',
                    ),
                    LiquidGlassMenuDivider(),
                    LiquidGlassMenuItem(
                      value: 'delete',
                      icon: Icons.delete_outline,
                      label: 'Move to Trash',
                      danger: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byTooltip('Main menu'));
      // Step through early droplet nucleation, liquid necking bridge, and Q-bounce expansion.
      for (final ms in [20, 60, 120, 200, 320]) {
        await tester.pump(Duration(milliseconds: ms));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpAndSettle();
      expect(find.text('Edit task'), findsOneWidget);
      expect(find.text('Move to Trash'), findsOneWidget);

      await tester.tap(find.text('Edit task'));
      await tester.pumpAndSettle();
      expect(selected, 'edit');
      expect(find.text('Edit task'), findsNothing);

      // Reopen and dismiss with Escape.
      await tester.tap(find.byTooltip('Main menu'));
      await tester.pumpAndSettle();
      expect(find.text('Edit task'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Edit task'), findsNothing);
    },
  );

  testWidgets(
    'LiquidGlassMenuButton opens upward cleanly when anchored near bottom edge',
    (tester) async {
      String? picked;

      await tester.pumpWidget(
        MaterialApp(
          theme: _testTheme(Brightness.dark),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: LiquidGlassMenuButton<String>(
                  tooltip: 'Widget menu',
                  onSelected: (v) => picked = v,
                  itemBuilder: (_) => const [
                    LiquidGlassMenuItem(
                      value: 'show',
                      icon: Icons.visibility_outlined,
                      label: 'Show widget',
                    ),
                    LiquidGlassMenuItem(
                      value: 'hide',
                      icon: Icons.visibility_off_outlined,
                      label: 'Hide widget',
                    ),
                  ],
                  triggerBuilder: (context, open, openMenu) =>
                      LiquidGlassRowButton(
                        active: open,
                        onTap: openMenu,
                        leading: const Icon(Icons.widgets_outlined),
                        title: const Text('Windows widget'),
                      ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Windows widget'));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 140));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Show widget'), findsOneWidget);

      await tester.tap(find.text('Show widget'));
      await tester.pumpAndSettle();
      expect(picked, 'show');
    },
  );

  testWidgets(
    'AboutViewButton droplet popover toggles on repeat tap, outside tap, and Escape',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _testTheme(Brightness.light),
          home: const Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: EdgeInsets.all(24),
                child: AboutViewButton(description: 'Tasks planned for today.'),
              ),
            ),
          ),
        ),
      );

      final info = find.byKey(const ValueKey('view-info-button'));
      await tester.tap(info);
      await tester.pumpAndSettle();
      expect(find.textContaining('Tasks planned for today'), findsOneWidget);

      // Repeat tap toggles closed.
      await tester.tap(info);
      await tester.pumpAndSettle();
      expect(find.textContaining('Tasks planned for today'), findsNothing);

      // Outside tap closes.
      await tester.tap(info);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(100, 400));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tasks planned for today'), findsNothing);

      // Escape closes.
      await tester.tap(info);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.textContaining('Tasks planned for today'), findsNothing);
    },
  );

  testWidgets(
    'LiquidGlassNavTrack smoothly glides active pill across sidebar items including mid-flight retarget',
    (tester) async {
      var selected = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: _testTheme(Brightness.dark),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SizedBox(
                width: 240,
                child: ListView(
                  padding: const EdgeInsets.all(10),
                  children: [
                    LiquidGlassNavTrack(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          OnetakeSelectableTile(
                            selected: selected == 0,
                            leadingIcon: Icons.today_outlined,
                            title: 'Today',
                            onTap: () => setState(() => selected = 0),
                          ),
                          OnetakeSelectableTile(
                            selected: selected == 1,
                            leadingIcon: Icons.inbox_outlined,
                            title: 'Inbox',
                            onTap: () => setState(() => selected = 1),
                          ),
                          OnetakeSelectableTile(
                            selected: selected == 2,
                            leadingIcon: Icons.calendar_month_outlined,
                            title: 'Calendar',
                            onTap: () => setState(() => selected = 2),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pillFinder = find.descendant(
        of: find.byType(LiquidGlassNavTrack),
        matching: find.byType(LiquidGlassSurface),
      );
      expect(pillFinder, findsOneWidget);
      final initialTop = tester.getTopLeft(pillFinder).dy;
      final calendarTop = tester
          .getTopLeft(find.widgetWithText(ListTile, 'Calendar'))
          .dy;

      // Tap Calendar and inspect mid-flight glide.
      await tester.tap(find.text('Calendar'));
      await tester.pump();
      await tester.pump(); // The post-layout measurement starts the ticker.
      await tester.pump(const Duration(milliseconds: 90));
      final midTop = tester.getTopLeft(pillFinder).dy;
      expect(midTop, greaterThan(initialTop));
      expect(midTop, lessThan(calendarTop));

      // Mid-flight retarget to Inbox without throwing or snapping weirdly.
      await tester.tap(find.text('Inbox'));
      await tester.pump();
      await tester.pump();
      expect(tester.getTopLeft(pillFinder).dy, closeTo(midTop, 0.5));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final finalTop = tester.getTopLeft(pillFinder).dy;
      final inboxTop = tester.getTopLeft(find.text('Inbox')).dy;
      expect((finalTop - inboxTop).abs(), lessThan(20));
    },
  );

  testWidgets('sidebar selection follows layout changes in a compact rail', (
    tester,
  ) async {
    final precedingHeight = ValueNotifier<double>(34);
    addTearDown(precedingHeight.dispose);
    const selectedKey = ValueKey('selected-rail-row');
    await tester.pumpWidget(
      MaterialApp(
        theme: _testTheme(Brightness.light),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 190,
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
                child: LiquidGlassNavTrack(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ValueListenableBuilder<double>(
                        valueListenable: precedingHeight,
                        builder: (context, height, _) =>
                            SizedBox(height: height),
                      ),
                      const OnetakeSelectableTile(
                        key: selectedKey,
                        selected: true,
                        leadingIcon: Icons.inbox_outlined,
                        title: 'Inbox',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final pill = find.byType(LiquidGlassSurface);
    final originalPill = tester.getRect(pill);

    precedingHeight.value = 86;
    await tester.pumpAndSettle();

    final selectedRow = tester.getRect(find.byKey(selectedKey));
    final movedPill = tester.getRect(pill);
    expect(movedPill.top - originalPill.top, closeTo(52, 0.5));
    expect(movedPill.center.dy, closeTo(selectedRow.center.dy, 0.5));
    expect(movedPill.width, closeTo(selectedRow.width, 0.5));
  });
}
