import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/features/ai/navi_stage.dart';

class _FlightController extends NaviStageController {
  void paintFrame() => notifyListeners();
}

void main() {
  testWidgets('Navi flight paints a new frame without rebuilding widgets', (
    tester,
  ) async {
    final controller = _FlightController()
      ..initialized = true
      ..renderBehindComposer = true
      ..x = 60
      ..y = 55;
    addTearDown(controller.dispose);
    final stageKey = GlobalKey();
    final captureKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: captureKey,
            child: SizedBox(
              key: controller.hostKey,
              width: 200,
              height: 200,
              child: Padding(
                padding: const EdgeInsets.only(left: 20, top: 15),
                child: SizedBox.expand(
                  key: stageKey,
                  child: NaviBehindComposerLayer(
                    controller: controller,
                    stageKey: stageKey,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await precacheImage(
        const AssetImage('assets/navi_fairy.png'),
        captureKey.currentContext!,
      );
    });
    await tester.pumpAndSettle();
    final capture = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(captureKey),
    );
    expect(await _alphaAt(tester, capture, 60, 55), greaterThan(0));
    expect(await _alphaAt(tester, capture, 110, 55), 0);

    final rebuilt = <Widget>[];
    final previousCallback = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, _) => rebuilt.add(element.widget);
    try {
      controller
        ..x = 110
        ..tilt = 0.13
        ..paintFrame();
      await tester.pump();
    } finally {
      debugOnRebuildDirtyWidget = previousCallback;
    }

    expect(rebuilt, isEmpty);
    expect(await _alphaAt(tester, capture, 60, 55), 0);
    expect(await _alphaAt(tester, capture, 110, 55), greaterThan(0));

    final semantics = tester.ensureSemantics();
    try {
      await tester.pump();
      expect(find.semantics.byLabel('Navi'), findsOne);

      controller
        ..opacity = 0
        ..paintFrame();
      await tester.pump();
      expect(find.semantics.byLabel('Navi'), findsNothing);
      expect(await _alphaAt(tester, capture, 110, 55), 0);

      controller.trail.addAll(const [
        NaviTrailMote(
          x: 77,
          y: 120,
          bornAt: 0,
          size: 4,
          pink: true,
          behindComposer: true,
        ),
        NaviTrailMote(
          x: 122,
          y: 120,
          bornAt: 0,
          size: 4,
          pink: false,
          behindComposer: false,
        ),
      ]);
      controller
        ..opacity = 1
        ..renderBehindComposer = false
        ..paintFrame();
      await tester.pump();
      expect(await _alphaAt(tester, capture, 110, 55), 0);
      expect(find.semantics.byLabel('Navi'), findsNothing);
      expect(await _alphaAt(tester, capture, 77, 120), greaterThan(0));
      expect(await _alphaAt(tester, capture, 122, 120), 0);

      controller
        ..elapsed = 0.90
        ..paintFrame();
      await tester.pump();
      expect(await _alphaAt(tester, capture, 77, 129), 0);
    } finally {
      semantics.dispose();
    }
  });
}

Future<int?> _alphaAt(
  WidgetTester tester,
  RenderRepaintBoundary boundary,
  int x,
  int y,
) {
  return tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return bytes!.getUint8((y * image.width + x) * 4 + 3);
    } finally {
      image.dispose();
    }
  });
}
