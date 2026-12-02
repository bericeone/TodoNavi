import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/app/app_controller.dart';
import 'package:life_manager/app/privacy_manager.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/data/privacy_store.dart';
import 'package:life_manager/data/widget_configuration_store.dart';
import 'package:life_manager/domain/models.dart';
import 'package:life_manager/features/widget/macos_widget_bridge.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const codec = StandardMethodCodec();
  late Directory directory;
  late AppDatabase database;
  late AppController controller;
  late PrivacyManager privacy;
  late MacOSWidgetBridge bridge;
  late List<Map<Object?, Object?>> snapshots;
  late List<String> nativeCalls;

  Future<Object?> action(Map<String, Object?> args) {
    final result = Completer<Object?>();
    binding.defaultBinaryMessenger.handlePlatformMessage(
      MacOSWidgetBridge.channel.name,
      codec.encodeMethodCall(MethodCall('action', args)),
      (data) {
        try {
          result.complete(codec.decodeEnvelope(data!));
        } catch (error) {
          result.completeError(error);
        }
      },
    );
    return result.future;
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('todonavi-mac-bridge-');
    database = AppDatabase(NativeDatabase.memory());
    controller = AppController(LifeRepository(database));
    privacy = PrivacyManager(
      PrivacyStore(File('${directory.path}/privacy.json')),
      const PrivacySettings(),
    );
    await controller.refresh();
    snapshots = [];
    nativeCalls = [];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      MacOSWidgetBridge.channel,
      (call) async {
        nativeCalls.add(call.method);
        if (call.method == 'snapshot') {
          snapshots.add(Map<Object?, Object?>.from(call.arguments as Map));
        }
        return null;
      },
    );
    bridge = MacOSWidgetBridge(
      controller,
      privacy,
      WidgetConfigurationStore(directory),
    );
    await bridge.start();
  });
  tearDown(() async {
    bridge.dispose();
    controller.dispose();
    await privacy.shutdown();
    privacy.dispose();
    await database.close();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      MacOSWidgetBridge.channel,
      null,
    );
    await directory.delete(recursive: true);
  });

  test('panel edits preserve task fields and reject stale actions', () async {
    final task = await controller.repository.addTask(
      const TaskDraft(
        title: 'Original',
        notes: 'Keep these notes',
        priority: 2,
        scheduledDate: '2026-12-02',
        deadlineDate: '2026-12-10',
        plannedDurationMinutes: 50,
        remainingWorkMinutes: 30,
      ),
    );
    await controller.refresh();
    await bridge.publish();
    final version = controller.tasks.single.updatedAt.toUtc().toIso8601String();
    await action({
      'action': 'rename',
      'id': task.id,
      'updatedAt': version,
      'title': 'Renamed',
    });
    expect(controller.tasks.single.title, 'Renamed');
    expect(controller.tasks.single.notes, 'Keep these notes');
    expect(controller.tasks.single.deadlineDate, '2026-12-10');
    expect(controller.tasks.single.remainingWorkMinutes, 30);
    await expectLater(
      action({'action': 'complete', 'id': task.id, 'updatedAt': version}),
      throwsA(isA<PlatformException>()),
    );
    expect(controller.tasks.single.isOpen, isTrue);
    await action({
      'action': 'complete',
      'id': task.id,
      'updatedAt': controller.tasks.single.updatedAt.toUtc().toIso8601String(),
    });
    expect(controller.tasks.single.isOpen, isFalse);
  });

  test('quick add and focus control use the main repository timer', () async {
    await action({
      'action': 'add',
      'title': 'Focus task',
      'date': '2026-12-02',
    });
    final task = controller.tasks.single;
    await action({
      'action': 'focus',
      'id': task.id,
      'updatedAt': task.updatedAt.toUtc().toIso8601String(),
    });
    final id = controller.activeTimer!.id;
    expect(snapshots.last['timer'], isA<Map>());
    await action({'action': 'pause', 'runId': id});
    expect(controller.activeTimer!.state.name, 'paused');
    await action({'action': 'resume', 'runId': id});
    expect(controller.activeTimer!.state.name, 'running');
    await expectLater(
      action({'action': 'stop', 'runId': 'stale'}),
      throwsA(isA<PlatformException>()),
    );
    await action({'action': 'stop', 'runId': id});
    expect(controller.activeTimer, isNull);
  });

  test('locked panels redact data and refuse writes', () async {
    await action({'action': 'add', 'title': 'Private task'});
    privacy.settings = const PrivacySettings(enabled: true);
    await privacy.lock();
    await bridge.publish();
    expect(nativeCalls, contains('lock'));
    expect(snapshots.last['locked'], isTrue);
    expect(snapshots.last['tasks'], isEmpty);
    expect(snapshots.last['events'], isEmpty);
    expect(snapshots.last['timer'], isNull);
    await expectLater(
      action({'action': 'add', 'title': 'Must not write'}),
      throwsA(isA<PlatformException>()),
    );
    expect(controller.tasks.single.title, 'Private task');
  });
}
