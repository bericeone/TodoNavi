import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/ai/providers/fake_model_provider.dart';
import 'package:life_manager/ai/providers/model_provider.dart';
import 'package:life_manager/ai/storage/ai_secret_store.dart';
import 'package:life_manager/ai/storage/ai_settings_store.dart';
import 'package:life_manager/app/app_controller.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/features/ai/ai_settings_page.dart';
import 'package:life_manager/features/settings/settings_transfer.dart';

import '../test_locale.dart';

void main() {
  useEnglishTestLocale();

  test(
    'AiSettingsStore defaults, round-trip, and malformed file safety',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'todorbit-ai-settings-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/ai-settings.json');
      final store = AiSettingsStore(file);

      final initial = await store.load();
      expect(initial.enabled, isFalse);
      expect(initial.sendNotes, isFalse);
      expect(initial.baseUrl, 'https://api.deepseek.com/v1');
      expect(initial.model, 'deepseek-chat');

      final now = DateTime.utc(2026, 11, 26, 12, 0);
      final saved = initial.copyWith(
        enabled: true,
        model: 'deepseek-reasoner',
        proxy: 'http://127.0.0.1:7890',
        dailyTokenBudget: 50000,
        sendNotes: true,
        disclosureAcceptedAt: now,
      );
      await store.save(saved);
      final reloaded = await store.load();
      expect(reloaded.enabled, isTrue);
      expect(reloaded.model, 'deepseek-reasoner');
      expect(reloaded.proxy, 'http://127.0.0.1:7890');
      expect(reloaded.dailyTokenBudget, 50000);
      expect(reloaded.sendNotes, isTrue);
      expect(reloaded.disclosureAcceptedAt, now);

      // Malformed / future version must not overwrite the file on disk.
      const futureRaw = '{"version":99,"enabled":true}';
      await file.writeAsString(futureRaw);
      final fallback = await store.load();
      expect(fallback.enabled, isFalse);
      expect(await file.readAsString(), futureRaw);
    },
  );

  test('SettingsTransfer export never contains AI API key', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final controller = AppController(LifeRepository(db));
    await controller.refresh();
    const secret = 'sk-never-export-this-key';
    final secrets = InMemoryAiSecretStore(secret);
    expect(await secrets.readApiKey(), secret);

    final exported = SettingsTransfer.fromController(controller)
        .encode(SettingsCategory.values.toSet());
    expect(exported.contains(secret), isFalse);
    expect(exported.contains('api_key'), isFalse);
  });

  testWidgets(
    'AiSettingsPage enforces disclosure, saves key, and tests connection',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('todorbit-ai-ui-');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final store = AiSettingsStore(File('${dir.path}/ai-settings.json'));
      final secrets = InMemoryAiSecretStore();
      final fake = FakeModelProvider(
        script: const [
          ModelResponse(
            message: ChatMessage.assistant(content: 'OK'),
            finishReason: 'stop',
            usage: ModelUsage(
              promptTokens: 5,
              completionTokens: 2,
              totalTokens: 7,
            ),
          ),
          ModelError(
            type: ModelErrorType.auth,
            message: 'bad key',
            retryable: false,
            statusCode: 401,
          ),
        ],
      );

      await tester.binding.setSurfaceSize(const Size(900, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: AiSettingsPage(
                settingsStore: store,
                secretStore: secrets,
                providerFactory: (_, _) => fake,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // First-time toggle requires disclosure dialog confirmation.
      await tester.tap(find.text('Enable AI Assistant'));
      await tester.pumpAndSettle();
      expect(find.text('Enable AI Assistant?'), findsOneWidget);
      await tester.tap(
        find.text('I understand the data egress and API billing terms.'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enable AI'));
      await tester.pumpAndSettle();
      expect((await store.load()).enabled, isTrue);
      expect((await store.load()).disclosureAcceptedAt, isNotNull);

      // Enter API key, save, and verify it went to secret store (not JSON file).
      const testKey = 'sk-deepseek-test-999';
      await tester.enterText(
        find.byKey(const ValueKey('ai-api-key-field')),
        testKey,
      );
      final saveButton = find.byKey(const ValueKey('ai-save-settings-button'));
      await tester.ensureVisible(saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(await secrets.readApiKey(), testKey);
      expect(store.file.readAsStringSync().contains(testKey), isFalse);

      // Test connection success then 401 auth failure.
      final testButton = find.byKey(
        const ValueKey('ai-test-connection-button'),
      );
      await tester.ensureVisible(testButton);
      await tester.tap(testButton);
      await tester.pumpAndSettle();
      expect(find.textContaining('Connection succeeded'), findsOneWidget);

      await tester.ensureVisible(testButton);
      await tester.tap(testButton);
      await tester.pumpAndSettle();
      expect(find.textContaining('Authentication failed'), findsOneWidget);

      // Clear saved key.
      final clearButton = find.byKey(const ValueKey('ai-clear-key-button'));
      await tester.ensureVisible(clearButton);
      await tester.tap(clearButton);
      await tester.pumpAndSettle();
      expect(await secrets.readApiKey(), isNull);
    },
  );
}
