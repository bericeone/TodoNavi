import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/ai/changes/change_draft.dart';
import 'package:life_manager/domain/appearance.dart';
import 'package:life_manager/features/ai/ai_change_preview.dart';
import 'package:life_manager/features/shared/liquid_glass.dart';
import 'package:life_manager/theme/onetake_theme.dart';

import '../test_locale.dart';

void main() {
  useEnglishTestLocale();

  final draft = ChangeDraft(
    id: 'draft',
    runId: 'run',
    createdAt: DateTime(2026, 11, 28),
    items: const [
      ChangeItem(
        id: 'appointment',
        kind: ChangeKind.createEvent,
        title: 'Project review',
        after: {
          'starts_at': '2026-11-29T09:00:00+08:00',
          'ends_at': '2026-11-29T11:00:00+08:00',
          'reminder_minutes': 30,
        },
      ),
    ],
  );

  testWidgets('draft glass keeps the selection and reject actions distinct', (
    tester,
  ) async {
    var confirmations = 0;
    var rejections = 0;

    Future<void> show(
      Brightness brightness, {
      bool highContrast = false,
      bool allowBackdropBlur = true,
      AiDraftUiStatus status = AiDraftUiStatus.pending,
    }) {
      final palette = brightness == Brightness.dark
          ? ThemePalette.dark
          : ThemePalette.light;
      return tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: brightness,
            extensions: [OnetakeTheme.fromPalette(brightness, palette)],
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: 300,
                  child: MediaQuery(
                    data: MediaQueryData(
                      highContrast: highContrast,
                      textScaler: const TextScaler.linear(1.4),
                    ),
                    child: AiChangePreview(
                      draft: draft,
                      status: status,
                      allowBackdropBlur: allowBackdropBlur,
                      onConfirm: (_, {required highRiskConfirmed}) async {
                        confirmations++;
                      },
                      onReject: () => rejections++,
                      onUndo: () async {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final confirm = find.byKey(const ValueKey('ai-draft-confirm-button'));
    final reject = find.byKey(const ValueKey('ai-draft-reject-button'));
    for (final brightness in Brightness.values) {
      await show(brightness);
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(
        tester.widget<LiquidGlassButton>(confirm).tone,
        LiquidGlassTone.clear,
      );
      expect(tester.widget(reject), isA<OutlinedButton>());
      expect(find.text('Not applied'), findsOneWidget);
      expect(find.textContaining('2026-11-29T09:00:00+08:00'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await show(brightness, status: AiDraftUiStatus.applied);
      await tester.pumpAndSettle();
      final filter = find.byType(BackdropFilter);
      expect(filter, findsOneWidget);
      final surface = tester.widget<BackdropFilter>(filter).child! as Container;
      final decoration = surface.decoration! as BoxDecoration;
      expect(decoration.color, isNull);
      expect(decoration.gradient!.colors.every((color) => color.a < 1), isTrue);
      expect(
        find.byKey(const ValueKey('ai-draft-undo-button')),
        findsOneWidget,
      );
    }

    await show(
      Brightness.dark,
      status: AiDraftUiStatus.applied,
      allowBackdropBlur: false,
    );
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);

    await show(Brightness.light, highContrast: true);
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
    await tester.tap(find.byKey(const ValueKey('ai-draft-item-appointment')));
    await tester.pumpAndSettle();
    expect(tester.widget<LiquidGlassButton>(confirm).onPressed, isNull);
    await tester.ensureVisible(reject);
    await tester.tap(reject);
    expect(rejections, 1);
    expect(confirmations, 0);
  });

  testWidgets('success check animates once after execution', (tester) async {
    Future<void> show(AiDraftUiStatus status, {bool reduceMotion = false}) {
      return tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            extensions: [
              OnetakeTheme.fromPalette(Brightness.light, ThemePalette.light),
            ],
          ),
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(disableAnimations: reduceMotion),
              child: AiChangePreview(
                draft: draft,
                status: status,
                statusMessage: status == AiDraftUiStatus.applied
                    ? 'Applied successfully.'
                    : null,
                onConfirm: (_, {required highRiskConfirmed}) async {},
                onReject: () {},
                onUndo: () async {},
              ),
            ),
          ),
        ),
      );
    }

    final check = find.byKey(const ValueKey('ai-draft-success-check'));
    final success = find.byKey(const ValueKey('ai-draft-success-badge'));
    final undo = find.byKey(const ValueKey('ai-draft-undo-button'));
    Duration duration() =>
        tester.widget<TweenAnimationBuilder<double>>(check).duration;
    CustomPainter painter() => tester
        .widget<CustomPaint>(
          find.descendant(of: check, matching: find.byType(CustomPaint)),
        )
        .painter!;

    await show(AiDraftUiStatus.applied);
    expect(success, findsOneWidget);
    expect(duration(), Duration.zero);
    await show(AiDraftUiStatus.applying);
    expect(check, findsNothing);
    await show(AiDraftUiStatus.failed);
    expect(check, findsNothing);

    await show(AiDraftUiStatus.pending);
    final confirmRight = tester
        .getTopRight(find.byKey(const ValueKey('ai-draft-confirm-button')))
        .dx;
    await show(AiDraftUiStatus.applying);
    await show(AiDraftUiStatus.applied);
    expect(tester.getTopRight(success).dx, closeTo(confirmRight, 1));
    expect(duration(), greaterThan(Duration.zero));
    expect(
      tester.getTopRight(undo).dx,
      lessThan(tester.getTopLeft(success).dx),
    );
    final firstFrame = painter();
    await tester.pump(const Duration(milliseconds: 200));
    expect(painter().shouldRepaint(firstFrame), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Execution successful'), findsOneWidget);
    final finalFrame = painter();
    await show(AiDraftUiStatus.applied);
    await tester.pump(const Duration(milliseconds: 200));
    expect(painter().shouldRepaint(finalFrame), isFalse);

    await show(AiDraftUiStatus.undone);
    expect(check, findsNothing);
    await show(AiDraftUiStatus.applying, reduceMotion: true);
    await show(AiDraftUiStatus.applied, reduceMotion: true);
    expect(duration(), Duration.zero);
    expect(painter().shouldRepaint(finalFrame), isFalse);
  });
}
