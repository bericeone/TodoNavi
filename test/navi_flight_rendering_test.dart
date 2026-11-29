import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/features/ai/navi_flight_particles.dart';
import 'package:life_manager/features/ai/navi_stage.dart';

class _FlightController extends NaviStageController {
  void paintFrame() => notifyListeners();
}

void main() {
  test(
    'flight sheds varied sparks along the path and clears them after landing',
    () {
      final trail = NaviFlightTrail();
      void frame(
        double x,
        double time, {
        bool moving = true,
        bool behind = false,
      }) {
        trail.update(
          position: Offset(x, 30),
          size: 40,
          now: time,
          emitting: moving,
          behindComposer: behind,
        );
      }

      frame(0, 0);
      frame(0, 0.03);
      expect(trail.particles, isEmpty);
      frame(22, 0.10);
      frame(44, 0.18);
      expect(trail.particles.length, greaterThan(5));
      expect(trail.particles.any((particle) => particle.glint), isTrue);
      expect(trail.particles.any((particle) => !particle.glint), isTrue);
      expect(
        trail.particles.map((particle) => particle.radius).toSet().length,
        greaterThan(2),
      );
      expect(
        trail.particles.map((particle) => particle.origin.dy).toSet().length,
        greaterThan(2),
      );
      expect(
        trail.particles.every((particle) => particle.origin.dx < 44),
        isTrue,
      );
      expect(
        trail.particles.every((particle) => particle.drift.dx < 0),
        isTrue,
      );

      final beforeTurn = trail.particles.length;
      frame(70, 0.22, behind: true);
      expect(trail.particles, hasLength(beforeTurn));
      frame(90, 0.27, behind: true);
      expect(
        trail.particles.any((particle) => particle.behindComposer),
        isTrue,
      );

      frame(90, 1.1, moving: false);
      expect(trail.particles, isEmpty);
    },
  );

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

      controller.trail.particles.addAll(const [
        NaviFlightParticle(
          origin: Offset(77, 120),
          bornAt: 0,
          radius: 2,
          lifetime: 0.7,
          drift: Offset(-8, -10),
          glint: true,
          rotation: 0,
          behindComposer: true,
        ),
        NaviFlightParticle(
          origin: Offset(122, 120),
          bornAt: 0,
          radius: 2,
          lifetime: 0.7,
          drift: Offset(-8, -10),
          glint: false,
          rotation: 0,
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
        ..elapsed = 0.35
        ..paintFrame();
      await tester.pump();
      expect(await _alphaAt(tester, capture, 74, 116), greaterThan(0));

      controller
        ..elapsed = 0.90
        ..paintFrame();
      await tester.pump();
      expect(await _alphaAt(tester, capture, 74, 116), 0);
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
