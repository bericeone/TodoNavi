import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/app/app_controller.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/domain/models.dart';
import 'package:life_manager/domain/notifications.dart';
import 'package:life_manager/features/calendar/calendar_view.dart';
import 'package:life_manager/l10n/app_locale.dart';

void main() {
  late AppDatabase db;
  late LifeRepository repository;
  late AppController controller;
  final today = DateTime.now();
  final monday = DateTime(
    today.year,
    today.month,
    today.day + 8 - today.weekday,
  );
  DateTime at(int day, int hour, [int minute = 0]) =>
      DateTime(monday.year, monday.month, monday.day + day, hour, minute);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repository = LifeRepository(db);
    controller = AppController(repository);
    await controller.setLanguage(AppLanguage.en);
    await controller.setFirstWeekday(DateTime.monday);
    await controller.setLastCalendarMode('week');
  });

  tearDown(() => db.close());

  Future<void> showCalendar(
    WidgetTester tester, {
    Size size = const Size(1280, 900),
    double textScale = 1,
    Brightness brightness = Brightness.light,
    DateTime? initialDate,
    ValueChanged<LifeTask>? onTaskTap,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.binding.setSurfaceSize(null);
    });
    await controller.refresh();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appControllerProvider.overrideWith((ref) => controller)],
        child: MaterialApp(
          theme: ThemeData(brightness: brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              alwaysUse24HourFormat: true,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: CalendarView(
              initialDate: initialDate ?? monday,
              onTaskTap: onTaskTap ?? (_) {},
              onSmartReschedule: () {},
              onAddTask: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<TestGesture> dragCard(
    WidgetTester tester,
    String title,
    Offset Function(Offset) destination,
  ) async {
    final tile = find
        .ancestor(of: find.text(title), matching: find.byType(InkWell))
        .first;
    final origin = tester.getTopLeft(tile) + const Offset(15, 10);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.down(origin);
    await mouse.moveTo(origin + const Offset(0, 24));
    await tester.pump();
    await mouse.moveTo(destination(origin));
    await tester.pump();
    return mouse;
  }

  testWidgets('week aligns times across days and lays out overlapping work', (
    tester,
  ) async {
    await repository.addTask(
      TaskDraft(title: 'Date-only task', scheduledDate: localDate(monday)),
    );
    final work = await repository.addTask(const TaskDraft(title: 'Deep work'));
    await repository.addEvent(
      EventDraft(title: 'Briefing', startsAt: at(0, 9), endsAt: at(0, 10)),
    );
    await repository.addEvent(
      EventDraft(title: 'Review', startsAt: at(1, 9), endsAt: at(1, 11)),
    );
    await repository.addEvent(
      EventDraft(
        title: 'All-day travel',
        startsAt: at(0, 0),
        endsAt: at(1, 0),
        allDay: true,
      ),
    );
    await repository.addSession(
      SessionDraft(taskId: work.id, startsAt: at(0, 9, 30), endsAt: at(0, 11)),
    );
    await showCalendar(tester);

    final briefing = tester.getRect(find.text('Briefing'));
    final review = tester.getRect(find.text('Review'));
    final session = tester.getRect(find.text('Deep work'));
    expect(briefing.top, moreOrLessEquals(review.top));
    expect(session.top, greaterThan(briefing.top));
    expect(session.left, greaterThan(briefing.right));
    expect(session.right, lessThan(review.left));
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Tooltip &&
            widget.message?.startsWith('09:00 – 10:00\n') == true,
      ),
      findsOneWidget,
    );
    expect(find.text('09:00 – 11:00'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('All-day travel')).dy,
      lessThan(briefing.top),
    );
    expect(
      tester.getTopLeft(find.textContaining('Date-only task')).dy,
      lessThan(briefing.top),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('reminders have their own times and follow the content filter', (
    tester,
  ) async {
    final custom = await repository.addTask(
      TaskDraft(
        title: 'Make the call',
        notification: TaskNotification(mode: 'custom', at: at(0, 8, 30)),
      ),
    );
    final work = await repository.addTask(
      const TaskDraft(
        title: 'Prepare notes',
        notification: TaskNotification(mode: 'session', minutesBefore: 15),
      ),
    );
    await repository.addSession(
      SessionDraft(taskId: work.id, startsAt: at(0, 10), endsAt: at(0, 11)),
    );
    await repository.addSession(
      SessionDraft(taskId: work.id, startsAt: at(0, 12), endsAt: at(0, 13)),
    );
    await repository.addEvent(
      EventDraft(
        title: 'Early meeting',
        startsAt: at(1, 0, 15),
        endsAt: at(1, 1),
        reminderMinutes: 30,
      ),
    );
    LifeTask? opened;
    await showCalendar(tester, onTaskTap: (task) => opened = task);

    final taskMarker = find.byTooltip('Reminder · 08:30\nMake the call');
    final sessionMarker = find.byTooltip('Reminder · 09:45\nPrepare notes');
    final eventMarker = find.byTooltip('Reminder · 23:45\nEarly meeting');
    expect(taskMarker, findsOneWidget);
    expect(sessionMarker, findsOneWidget);
    expect(eventMarker, findsOneWidget);
    expect(find.byTooltip('Reminder · 11:45\nPrepare notes'), findsNothing);
    expect(tester.getCenter(eventMarker).dx, tester.getCenter(taskMarker).dx);
    expect(
      tester.getTopRight(sessionMarker).dx,
      lessThan(tester.getTopLeft(find.text('Prepare notes').first).dx),
    );
    expect(
      tester.getCenter(sessionMarker).dy - tester.getCenter(taskMarker).dy,
      75,
    );
    await tester.ensureVisible(taskMarker);
    await tester.pumpAndSettle();
    await tester.tap(taskMarker);
    expect(opened?.id, custom.id);

    await tester.tap(find.text('Events only'));
    await tester.pumpAndSettle();
    expect(taskMarker, findsNothing);
    expect(sessionMarker, findsNothing);
    expect(eventMarker, findsOneWidget);
  });

  testWidgets('dragging a week block moves its time and reminder', (
    tester,
  ) async {
    await repository.addEvent(
      EventDraft(
        title: 'Design review',
        startsAt: at(0, 9),
        endsAt: at(0, 10),
        reminderMinutes: 30,
      ),
    );
    await showCalendar(tester);

    final mouse = await dragCard(
      tester,
      'Design review',
      (origin) =>
          Offset(tester.getCenter(find.text('Tue')).dx, origin.dy + 157),
    );
    expect(find.text('11:30'), findsOneWidget);
    await mouse.up();
    await tester.pumpAndSettle();

    final event = (await repository.events()).single;
    expect(event.startsAt.toLocal(), at(1, 11, 30));
    expect(event.endsAt.toLocal(), at(1, 12, 30));
    expect(event.reminderMinutes, 30);
    expect(find.byTooltip('Reminder · 08:30\nDesign review'), findsNothing);
    expect(find.byTooltip('Reminder · 11:00\nDesign review'), findsOneWidget);

    final canceled = await dragCard(
      tester,
      'Design review',
      (_) => tester.getCenter(find.text('Wed')),
    );
    await canceled.up();
    await tester.pumpAndSettle();
    expect((await repository.events()).single.startsAt, event.startsAt);
  });

  testWidgets('dragging a planned session moves a relative task reminder', (
    tester,
  ) async {
    final task = await repository.addTask(
      const TaskDraft(
        title: 'Practice presentation',
        notification: TaskNotification(mode: 'session', minutesBefore: 15),
      ),
    );
    await repository.addSession(
      SessionDraft(taskId: task.id, startsAt: at(0, 9), endsAt: at(0, 10)),
    );
    await showCalendar(tester);

    final mouse = await dragCard(
      tester,
      'Practice presentation',
      (origin) => origin + const Offset(0, 75),
    );
    await mouse.up();
    await tester.pumpAndSettle();

    final session = (await repository.sessions()).single;
    expect(session.startsAt.toLocal(), at(0, 10, 15));
    expect(session.endsAt.toLocal(), at(0, 11, 15));
    expect(
      find.byTooltip('Reminder · 08:45\nPractice presentation'),
      findsNothing,
    );
    expect(
      find.byTooltip('Reminder · 10:00\nPractice presentation'),
      findsOneWidget,
    );
  });

  testWidgets('narrow week keeps the timeline and creates events at midnight', (
    tester,
  ) async {
    await repository.addEvent(
      EventDraft(
        title: 'Overnight study',
        startsAt: at(0, 23),
        endsAt: at(1, 1),
      ),
    );
    await repository.addEvent(
      EventDraft(
        title: 'Sunday workshop',
        startsAt: at(6, 8),
        endsAt: at(6, 9),
      ),
    );
    await showCalendar(
      tester,
      size: const Size(540, 900),
      textScale: 1.4,
      brightness: Brightness.dark,
    );
    expect(find.text('Overnight study'), findsNWidgets(2));
    expect(find.text('23:00 – 00:00'), findsOneWidget);
    expect(find.text('00:00 – 01:00'), findsOneWidget);
    await tester.tapAt(
      tester.getCenter(find.text('Overnight study').last),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.text('Add Event at this time'), findsNothing);
    final midnight = tester.getCenter(find.text('00:00'));
    await tester.tapAt(
      midnight + const Offset(82, 3),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Event at this time'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Title *'),
      'Midnight',
    );
    await tester.tap(find.text('Save event'));
    await tester.pumpAndSettle();
    final created = (await repository.events()).singleWhere(
      (e) => e.title == 'Midnight',
    );
    expect(created.startsAt.toLocal(), at(0, 0));

    final sunday = find.text('Sun');
    final workshop = find.text('Sunday workshop');
    final headerX = tester.getCenter(sunday).dx;
    final workshopX = tester.getCenter(workshop).dx;
    await tester.ensureVisible(workshop);
    await tester.pumpAndSettle();
    expect(workshop.hitTestable(), findsOneWidget);
    expect(tester.getCenter(sunday).dx, lessThan(headerX));
    expect(
      tester.getCenter(sunday).dx - headerX,
      moreOrLessEquals(tester.getCenter(workshop).dx - workshopX),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('nearby reminders can each be opened from the shared marker', (
    tester,
  ) async {
    final first = await repository.addTask(
      TaskDraft(
        title: 'First reminder',
        notification: TaskNotification(mode: 'custom', at: at(0, 9)),
      ),
    );
    final second = await repository.addTask(
      TaskDraft(
        title: 'Second reminder',
        notification: TaskNotification(mode: 'custom', at: at(0, 9, 5)),
      ),
    );
    final opened = <String>[];
    await showCalendar(tester, onTaskTap: (task) => opened.add(task.id));

    final marker = find.byTooltip(
      '2 reminders\n09:00 · First reminder\n09:05 · Second reminder',
    );
    for (final task in [second, first]) {
      await tester.tap(marker);
      await tester.pumpAndSettle();
      await tester.tap(find.text(task.title));
      await tester.pumpAndSettle();
    }
    expect(opened, [second.id, first.id]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the occasional gold curl stays assigned to the same reminder', (
    tester,
  ) async {
    final at = DateTime.utc(2028, 1, 12, 12);
    final rare = await repository.addTask(
      TaskDraft(
        title: 'Rare reminder',
        notification: TaskNotification(mode: 'custom', at: at),
      ),
    );
    final regular = await repository.addTask(
      TaskDraft(
        title: 'Regular reminder',
        notification: TaskNotification(
          mode: 'custom',
          at: at.add(const Duration(minutes: 45)),
        ),
      ),
    );
    // Fixed IDs exercise both outcomes regardless of the test run or time zone.
    const rareId = '00000000-0000-4000-8000-000000000020';
    const regularId = '00000000-0000-4000-8000-000000000000';
    await db.customStatement('UPDATE tasks SET id=? WHERE id=?', [
      rareId,
      rare.id,
    ]);
    await db.customStatement('UPDATE tasks SET id=? WHERE id=?', [
      regularId,
      regular.id,
    ]);

    LifeTask? opened;
    await showCalendar(
      tester,
      initialDate: at.toLocal(),
      brightness: Brightness.dark,
      onTaskTap: (task) => opened = task,
    );
    final curl = find.byKey(const ValueKey('calendar-reminder-easter-egg'));
    final seed = find.byKey(const ValueKey('calendar-reminder-seed'));
    expect(curl, findsOneWidget);
    expect(seed, findsOneWidget);
    expect(
      (tester.widget<Image>(seed).image as AssetImage).assetName,
      'assets/calendar/korok-seed.png',
    );
    expect(
      (tester.widget<Image>(curl).image as AssetImage).assetName,
      'assets/calendar/hestus-gift.png',
    );
    for (final marker in [seed, curl]) {
      final material = tester.widget<Material>(
        find.ancestor(of: marker, matching: find.byType(Material)).first,
      );
      expect(material.type, MaterialType.transparency);
      expect(material.shape, isNull);
    }
    final curlPosition = tester.getCenter(curl);
    final seedPosition = tester.getCenter(seed);
    expect(seedPosition.dy - curlPosition.dy, 45);

    await controller.refresh();
    await tester.pumpAndSettle();
    expect(tester.getCenter(curl), curlPosition);
    expect(tester.getCenter(seed), seedPosition);
    await tester.ensureVisible(curl);
    await tester.pumpAndSettle();
    await tester.tap(curl);
    expect(opened?.id, rareId);
  });
}
