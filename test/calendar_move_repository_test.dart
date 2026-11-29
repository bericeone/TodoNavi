import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/domain/models.dart';
import 'package:life_manager/domain/notifications.dart';
import 'package:life_manager/domain/scheduling_models.dart';

void main() {
  late AppDatabase database;
  late LifeRepository repository;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    repository = LifeRepository(database);
  });
  tearDown(() => database.close());

  Future<FixedEvent> addSeries() => repository.addEvent(
    EventDraft(
      title: 'Lab',
      startsAt: DateTime(2027, 1, 8, 9),
      endsAt: DateTime(2027, 1, 8, 10),
      repeat: const EventRepeat(kind: EventRepeatKind.weekly),
      reminderMinutes: 20,
    ),
  );

  test('moves a standalone event without rewriting its metadata', () async {
    final event = await repository.addEvent(
      EventDraft(
        title: 'Call',
        notes: 'Discuss milestones',
        location: 'Office',
        startsAt: DateTime.utc(2027, 1, 8, 9, 23, 13, 14),
        endsAt: DateTime.utc(2027, 1, 8, 10, 43, 31, 19),
        reminderMinutes: 5,
        colorValue: 0xff976ecd,
        iconName: 'event',
        details: const [
          EventDetail(typeId: 'location', label: 'Location', value: 'Office'),
        ],
      ),
    );
    final target = DateTime.utc(2027, 1, 9, 23, 30);
    await repository.moveCalendarEvent(event, target);

    final moved = (await repository.events()).single;
    expect(moved.id, event.id);
    expect(moved.startsAt, target);
    expect(moved.endsAt, DateTime.utc(2027, 1, 10, 0, 50, 18, 5));
    expect(moved.createdAt, event.createdAt);
    expect(moved.notes, 'Discuss milestones');
    expect(moved.location, 'Office');
    expect(moved.reminderMinutes, 5);
    expect(moved.colorValue, 0xff976ecd);
    expect(moved.iconName, 'event');
    expect(moved.details.single.value, 'Office');
  });

  test('moves an overridden date with its own reminder and duration', () async {
    final template = await addSeries();
    final original = (await repository.eventOccurrences(
      '2027-01-08',
      '2027-01-08',
    )).single;
    await repository.updateEventOccurrence(
      original,
      EventDraft(
        title: 'Guest lab',
        notes: 'Bring a laptop',
        startsAt: DateTime(2027, 1, 8, 11, 10),
        endsAt: DateTime(2027, 1, 8, 12, 45),
        reminderMinutes: 12,
      ),
    );
    final occurrence = (await repository.eventOccurrences(
      '2027-01-08',
      '2027-01-08',
    )).single;
    final target = DateTime(2027, 1, 16, 22, 30);
    await repository.moveCalendarEvent(occurrence, target);

    expect(
      await repository.eventOccurrences('2027-01-08', '2027-01-08'),
      isEmpty,
    );
    final moved = (await repository.eventOccurrences(
      '2027-01-16',
      '2027-01-16',
    )).single;
    expect(moved.id, template.id);
    expect(moved.nominalDate, '2027-01-08');
    expect(moved.startsAt, target.toUtc());
    expect(moved.endsAt, DateTime(2027, 1, 17, 0, 5).toUtc());
    expect(moved.reminderMinutes, 12);
    expect(moved.title, 'Guest lab');
    expect(moved.notes, 'Bring a laptop');
    final other = (await repository.eventOccurrences(
      '2027-01-15',
      '2027-01-15',
    )).single;
    expect(other.reminderMinutes, 20);
    expect(other.startsAt, DateTime(2027, 1, 15, 9).toUtc());
    expect((await repository.events()).single.updatedAt, template.updatedAt);
  });

  test('a stale drag cannot undo cancellation or a metadata edit', () async {
    await addSeries();
    final dates = await repository.eventOccurrences('2027-01-08', '2027-01-15');
    final cancelled = dates.first;
    final changed = dates.last;
    await repository.setEventOccurrenceCancelled(cancelled, true);
    await repository.updateEventOccurrence(
      changed,
      EventDraft(
        title: 'New title',
        startsAt: changed.startsAt,
        endsAt: changed.endsAt,
      ),
    );
    final dropTarget = DateTime(2027, 1, 16, 20);
    await expectLater(
      repository.moveCalendarEvent(cancelled, dropTarget),
      throwsStateError,
    );
    await expectLater(
      repository.moveCalendarEvent(changed, dropTarget),
      throwsStateError,
    );

    final preserved = await repository.eventOccurrences(
      '2027-01-08',
      '2027-01-16',
    );
    expect(preserved, hasLength(2));
    expect(preserved.first.cancelled, isTrue);
    expect(preserved.last.title, 'New title');
    expect(preserved.last.startsAt, changed.startsAt);
  });

  test(
    'moves an overdue unstarted session and records schedule history',
    () async {
      final task = await repository.addTask(
        TaskDraft(
          title: 'Practice',
          scheduledDate: '2020-01-08',
          deadlineDate: '2020-01-31',
          notification: TaskNotification(
            mode: 'custom',
            at: DateTime.utc(2030, 1, 6, 12),
          ),
        ),
      );
      final session = await repository.addSession(
        SessionDraft(
          taskId: task.id,
          startsAt: DateTime.utc(2020, 1, 8, 17),
          endsAt: DateTime.utc(2020, 1, 8, 18, 45),
        ),
      );
      final target = DateTime.utc(2030, 1, 9, 20, 15);
      await repository.moveCalendarSession(session, target);

      final moved = (await repository.sessions()).single;
      expect(moved.startsAt, target);
      expect(moved.endsAt, DateTime.utc(2030, 1, 9, 22));
      expect(moved.outcome, SessionOutcome.upcoming);
      expect(moved.actualStartedAt, isNull);
      expect(moved.taskId, task.id);
      final persistedTask = (await repository.tasks()).single;
      expect(persistedTask.scheduledDate, '2020-01-08');
      expect(persistedTask.deadlineDate, '2020-01-31');
      expect(persistedTask.notification.at, DateTime.utc(2030, 1, 6, 12));
      final history = (await repository.schedulingHistory()).single;
      expect(history.type, ScheduleOperationType.move);
      expect(history.source, ScheduleChangeSource.manual);
      expect(history.changes.single.beforeStartsAt, session.startsAt);
      expect(history.changes.single.afterStartsAt, target);
    },
  );

  test('rejects a stale drop after the session starts', () async {
    final task = await repository.addTask(const TaskDraft(title: 'Practice'));
    final original = await repository.addSession(
      SessionDraft(
        taskId: task.id,
        startsAt: DateTime.utc(2027, 1, 8, 17),
        endsAt: DateTime.utc(2027, 1, 8, 18),
      ),
    );
    await repository.updateSession(
      original,
      SessionDraft(
        taskId: task.id,
        startsAt: original.startsAt,
        endsAt: original.endsAt,
        outcome: SessionOutcome.inProgress,
      ),
    );
    final started = (await repository.sessions()).single;
    final target = DateTime.utc(2027, 1, 9, 20);
    await expectLater(
      repository.moveCalendarSession(original, target),
      throwsStateError,
    );
    await expectLater(
      repository.moveCalendarSession(started, target),
      throwsStateError,
    );
    final preserved = (await repository.sessions()).single;
    expect(preserved.startsAt, original.startsAt);
    expect(preserved.outcome, SessionOutcome.inProgress);
    expect(preserved.actualStartedAt, started.actualStartedAt);
    expect(await repository.schedulingHistory(), isEmpty);
  });
}
