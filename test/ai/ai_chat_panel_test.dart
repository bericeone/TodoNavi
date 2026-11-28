import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/ai/providers/fake_model_provider.dart';
import 'package:life_manager/ai/providers/model_provider.dart';
import 'package:life_manager/ai/storage/ai_operation_log.dart';
import 'package:life_manager/ai/storage/ai_secret_store.dart';
import 'package:life_manager/ai/storage/ai_settings_store.dart';
import 'package:life_manager/app/app_controller.dart';
import 'package:life_manager/app/privacy_manager.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/data/privacy_store.dart';
import 'package:life_manager/domain/models.dart';
import 'package:life_manager/features/ai/ai_chat_controller.dart';
import 'package:life_manager/features/ai/ai_chat_panel.dart';

import '../test_locale.dart';

class _TestPrivacyManager extends PrivacyManager {
  _TestPrivacyManager(File file)
    : super(PrivacyStore(file), const PrivacySettings());

  @override
  Future<void> lock() async {
    locked = true;
    notifyListeners();
  }
}

void main() {
  useEnglishTestLocale();

  testWidgets('AiChatPanel shows setup guide when AI is disabled', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('todorbit-ai-chat-off-');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final appController = AppController(LifeRepository(db));
    await tester.runAsync(() => appController.refresh());

    final chat = AiChatController(
      appController: appController,
      settingsStore: AiSettingsStore(File('${dir.path}/ai-settings.json')),
      secretStore: InMemoryAiSecretStore(),
    );
    var openedSettings = false;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [aiChatControllerProvider.overrideWith((_) => chat)],
        child: MaterialApp(
          theme: ThemeData.light(),
          home: Scaffold(
            body: AiChatPanel(
              onOpenSettings: () async => openedSettings = true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Enable your optional AI Assistant'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-open-settings-button')));
    await tester.pumpAndSettle();
    expect(openedSettings, isTrue);
  });

  testWidgets(
    'AiChatPanel streams tool-backed answer, inspects payload, and clears on lock',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('todorbit-ai-chat-on-');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final appController = AppController(LifeRepository(db));
      await tester.runAsync(() async {
        await appController.refresh();
        await appController.addTask(
          const TaskDraft(
            title: 'Prepare DeepSeek demo',
            priority: 3,
            scheduledDate: '2026-11-26',
          ),
        );
      });

      final settingsStore = AiSettingsStore(
        File('${dir.path}/ai-settings.json'),
      );
      await settingsStore.save(
        AiSettings(
          enabled: true,
          baseUrl: 'https://api.deepseek.com/v1',
          model: 'deepseek-reasoner',
          disclosureAcceptedAt: DateTime.utc(2026, 11, 26),
        ),
      );
      const secretKey = 'sk-secret-never-shown';
      final secrets = InMemoryAiSecretStore(secretKey);

      final privacy = _TestPrivacyManager(File('${dir.path}/privacy.json'));
      addTearDown(privacy.dispose);

      final fake = FakeModelProvider(
        script: const [
          ModelResponse(
            message: ChatMessage.assistant(
              toolCalls: [
                ToolCall(
                  id: 'tc_1',
                  name: 'list_tasks',
                  argumentsJson: '{"scheduled_from":"2026-11-26","scheduled_through":"2026-11-26"}',
                ),
              ],
            ),
            finishReason: 'tool_calls',
            usage: ModelUsage(
              promptTokens: 80,
              completionTokens: 20,
              totalTokens: 100,
            ),
          ),
          ModelResponse(
            message: ChatMessage.assistant(
              reasoningContent: 'Highest priority task scheduled today.',
              content: 'Focus first on **Prepare DeepSeek demo** scheduled for 2026-11-26.',
            ),
            finishReason: 'stop',
            usage: ModelUsage(
              promptTokens: 140,
              completionTokens: 35,
              totalTokens: 175,
              promptCacheHitTokens: 60,
            ),
          ),
        ],
      );

      final chat = AiChatController(
        appController: appController,
        privacyManager: privacy,
        settingsStore: settingsStore,
        secretStore: secrets,
        providerFactory: (_, _) => fake,
        clock: () => DateTime(2026, 11, 26, 20, 30),
      );

      await tester.binding.setSurfaceSize(const Size(960, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [aiChatControllerProvider.overrideWith((_) => chat)],
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(body: AiChatPanel(onOpenSettings: () async {})),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('ai-chat-input')),
        'What should I focus on today?',
      );
      await tester.tap(find.byKey(const ValueKey('ai-chat-send-button')));
      await tester.pumpAndSettle();

      expect(find.textContaining('list_tasks ✓'), findsOneWidget);
      expect(find.text('Thinking process'), findsOneWidget);
      expect(find.textContaining('Prepare DeepSeek demo'), findsOneWidget);
      expect(find.textContaining('275 tokens'), findsOneWidget);

      // Inspect sent payload dialog never leaks API key.
      await tester.tap(find.byKey(const ValueKey('ai-inspect-payload-button')));
      await tester.pumpAndSettle();
      expect(find.text('Last Request Payload (Local)'), findsOneWidget);
      expect(find.textContaining(secretKey), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Locking the app immediately clears chat history and hides content.
      await privacy.lock();
      await tester.pumpAndSettle();
      expect(chat.messages, isEmpty);
      expect(
        find.text('AI Assistant is hidden while the app is locked.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'AiChatPanel applies a mixed draft with one explicit confirmation and supports undo',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('todorbit-ai-draft-ui-');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final appController = AppController(LifeRepository(db));
      await tester.runAsync(() async {
        await appController.refresh();
        await appController.addTask(
          const TaskDraft(
            title: 'Modify UI',
            scheduledDate: '2026-11-27',
            deadlineDate: '2026-11-28',
          ),
        );
        await appController.addTask(
          const TaskDraft(
            title: 'Modify UI',
            scheduledDate: '2026-11-27',
            deadlineDate: '2026-11-28',
          ),
        );
      });

      final keepId = appController.tasks[0].id;
      final deleteId = appController.tasks[1].id;

      final settingsStore = AiSettingsStore(
        File('${dir.path}/ai-settings.json'),
      );
      await settingsStore.save(
        AiSettings(
          enabled: true,
          baseUrl: 'https://api.deepseek.com/v1',
          model: 'deepseek-chat',
          disclosureAcceptedAt: DateTime.utc(2026, 11, 26),
        ),
      );
      final secrets = InMemoryAiSecretStore('sk-test');
      final opLog = AiOperationLog(File('${dir.path}/ai-operation-log.json'));

      final fake = FakeModelProvider(
        script: [
          ModelResponse(
            message: ChatMessage.assistant(
              toolCalls: [
                ToolCall(
                  id: 'd_upd',
                  name: 'draft_update_task',
                  argumentsJson: jsonEncode({
                    'task_id': keepId,
                    'scheduled_date': '2026-11-28',
                    'deadline_date': '2026-11-29',
                  }),
                ),
                ToolCall(
                  id: 'd_del',
                  name: 'draft_move_to_trash',
                  argumentsJson: jsonEncode({
                    'target_type': 'task',
                    'target_id': deleteId,
                  }),
                ),
              ],
            ),
            finishReason: 'tool_calls',
          ),
          const ModelResponse(
            message: ChatMessage.assistant(
              content: 'I prepared the changes below—please confirm.',
            ),
            finishReason: 'stop',
          ),
        ],
      );

      final chat = AiChatController(
        appController: appController,
        settingsStore: settingsStore,
        secretStore: secrets,
        operationLog: opLog,
        providerFactory: (_, _) => fake,
        clock: () => DateTime(2026, 11, 26, 21, 30),
      );

      await tester.binding.setSurfaceSize(const Size(960, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [aiChatControllerProvider.overrideWith((_) => chat)],
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(body: AiChatPanel(onOpenSettings: () async {})),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Backspace deletes text cleanly in ai-chat-input.
      final inputFinder = find.byKey(const ValueKey('ai-chat-input'));
      await tester.tap(inputFinder);
      await tester.pump();
      await tester.enterText(inputFinder, 'Clean upx');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      final field = tester.widget<TextField>(inputFinder);
      expect(field.controller!.text, 'Clean up');

      // Send prompt -> model creates draft preview (DB still has 2 tasks before confirm!).
      await tester.tap(find.byKey(const ValueKey('ai-chat-send-button')));
      await tester.pumpAndSettle();
      expect(appController.tasks.length, 2);
      expect(find.text('Pending Change Draft (2)'), findsOneWidget);
      expect(find.text('High risk'), findsOneWidget);

      final confirmBtn = find.byKey(const ValueKey('ai-draft-confirm-button'));
      expect(find.text('Apply & Move to Trash (2)'), findsOneWidget);
      await tester.ensureVisible(confirmBtn);
      final confirmRight = tester.getTopRight(confirmBtn).dx;
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);

      expect(appController.tasks.length, 1);
      expect(appController.tasks.first.scheduledDate, '2026-11-28');
      expect(appController.tasks.first.deadlineDate, '2026-11-29');
      final success = find.byKey(const ValueKey('ai-draft-success-badge'));
      expect(find.text('Execution successful'), findsOneWidget);
      expect(tester.getTopRight(success).dx, closeTo(confirmRight, 1));

      // Backspace STILL works after sending & confirming!
      await tester.tap(inputFinder);
      await tester.pump();
      await tester.enterText(inputFinder, 'abc');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(field.controller!.text, 'ab');

      // Undo button reverts both the edit and the trash deletion.
      final undoBtn = find.byKey(const ValueKey('ai-draft-undo-button'));
      await tester.ensureVisible(undoBtn);
      await tester.tap(undoBtn);
      await tester.pumpAndSettle();
      expect(appController.tasks.length, 2);
    },
  );
}
