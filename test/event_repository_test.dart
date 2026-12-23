// Which day an event belongs to must follow the device's own calendar,
// not UTC. In a UTC timezone the two agree, which is how the day list once
// got this wrong unnoticed; CI therefore also runs the tests in a timezone
// far east and one far west of UTC, where a mistake shows.

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klhyeti/data/event_repository.dart';
import 'package:klhyeti/models/dates.dart';

Future<EventRepository> newRepo() async {
  final repo = EventRepository();
  await repo.init(dbPath: inMemoryDatabasePath, singleInstance: false);
  return repo;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('a just-after-midnight event is listed on its own day', () async {
    final repo = await newRepo();
    await repo.createEvent(
      title: 'Night train',
      startAt: DateTime(2026, 10, 5, 0, 30),
      endAt: DateTime(2026, 10, 5, 1, 30),
    );

    expect(await repo.eventsForDay(DateTime(2026, 10, 5)), hasLength(1));
    expect(await repo.eventsForDay(DateTime(2026, 10, 4)), isEmpty);
  });

  test('a late-evening event is listed on its own day', () async {
    final repo = await newRepo();
    await repo.createEvent(
      title: 'Late call',
      startAt: DateTime(2026, 10, 4, 22, 30),
      endAt: DateTime(2026, 10, 4, 23, 30),
    );

    expect(await repo.eventsForDay(DateTime(2026, 10, 4)), hasLength(1));
    expect(await repo.eventsForDay(DateTime(2026, 10, 5)), isEmpty);
  });

  test('the day list and the dots agree on the day', () async {
    final repo = await newRepo();
    await repo.createEvent(
      title: 'Early start',
      startAt: DateTime(2026, 10, 5, 0, 30),
      endAt: DateTime(2026, 10, 5, 1),
    );

    final counts = await repo.eventCountsInRange(
      DateTime(2026, 10, 1),
      DateTime(2026, 11, 1),
    );
    expect(counts, {DateTime(2026, 10, 5): 1});
  });

  test('a day lists all-day events first, then by start', () async {
    final repo = await newRepo();
    Future<void> add(String title, int hour, {bool allDay = false}) =>
        repo.createEvent(
          title: title,
          startAt: DateTime(2026, 10, 5, hour),
          endAt: DateTime(2026, 10, 5, hour + 1),
          allDay: allDay,
        );
    await add('Dinner', 19);
    await add('Birthday', 12, allDay: true);
    await add('Breakfast', 8);
    await add('Bakery', 8);

    final events = await repo.eventsForDay(DateTime(2026, 10, 5));
    expect(events.map((e) => e.title),
        ['Birthday', 'Bakery', 'Breakfast', 'Dinner']);
  });

  test('an event spanning midnight is listed on both days', () async {
    final repo = await newRepo();
    await repo.createEvent(
      title: 'Overnight',
      startAt: DateTime(2026, 10, 4, 23),
      endAt: DateTime(2026, 10, 5, 1),
    );

    expect(await repo.eventsForDay(DateTime(2026, 10, 4)), hasLength(1));
    expect(await repo.eventsForDay(DateTime(2026, 10, 5)), hasLength(1));
    expect(await repo.eventsForDay(DateTime(2026, 10, 6)), isEmpty);
  });

  // Before 1.2 an event was counted only on the day it began, so the
  // middle of a week-long visit showed no dot at all.
  test('an event over several days marks every day it covers', () async {
    final repo = await newRepo();
    // Monday 5 to Friday 9 October 2026.
    await repo.createEvent(
      title: 'Visit',
      startAt: DateTime(2026, 10, 5, 9),
      endAt: DateTime(2026, 10, 9, 17),
    );
    await repo.createEvent(
      title: 'Dentist',
      startAt: DateTime(2026, 10, 7, 10),
      endAt: DateTime(2026, 10, 7, 11),
    );

    final marks = await repo.dayMarksInRange(
      DateTime(2026, 10, 1),
      DateTime(2026, 11, 1),
    );
    expect(marks.counts, {
      DateTime(2026, 10, 5): 1,
      DateTime(2026, 10, 6): 1,
      DateTime(2026, 10, 7): 2,
      DateTime(2026, 10, 8): 1,
      DateTime(2026, 10, 9): 1,
    });
    expect(marks.spans, {
      DateTime(2026, 10, 5): const DaySpan(fromBefore: false, intoAfter: true),
      DateTime(2026, 10, 6): const DaySpan(fromBefore: true, intoAfter: true),
      DateTime(2026, 10, 7): const DaySpan(fromBefore: true, intoAfter: true),
      DateTime(2026, 10, 8): const DaySpan(fromBefore: true, intoAfter: true),
      DateTime(2026, 10, 9): const DaySpan(fromBefore: true, intoAfter: false),
    });
    // The dots and the day list agree in the middle of the stretch too.
    expect(await repo.eventsForDay(DateTime(2026, 10, 7)), hasLength(2));
  });

  test('an event ending exactly at midnight stays on its own day', () async {
    final repo = await newRepo();
    await repo.createEvent(
      title: 'Late film',
      startAt: DateTime(2026, 10, 4, 22),
      endAt: DateTime(2026, 10, 5),
    );

    final marks = await repo.dayMarksInRange(
      DateTime(2026, 10, 1),
      DateTime(2026, 11, 1),
    );
    expect(marks.counts, {DateTime(2026, 10, 4): 1});
    expect(marks.spans, isEmpty);
    expect(await repo.eventsForDay(DateTime(2026, 10, 5)), isEmpty);
  });

  // 1.1 could save an all-day event whose end came before its start. Its
  // dot showed but the day's list didn't, so it could be neither opened
  // nor deleted. Both now put it on the day it begins.
  test('an event ending before it starts is listed where its dot is',
      () async {
    final repo = await newRepo();
    await repo.createEvent(
      title: 'Backwards',
      startAt: DateTime(2026, 12, 9),
      endAt: DateTime(2026, 12, 7),
      allDay: true,
    );
    await repo.createEvent(
      title: 'Backwards every year',
      startAt: DateTime(2026, 12, 9),
      endAt: DateTime(2026, 12, 7),
      allDay: true,
      rrule: 'FREQ=YEARLY',
    );

    final marks = await repo.dayMarksInRange(
      DateTime(2026, 12, 1),
      DateTime(2027, 1, 1),
    );
    expect(marks.counts, {DateTime(2026, 12, 9): 2});
    expect(marks.spans, isEmpty);
    expect(await repo.eventsForDay(DateTime(2026, 12, 9)), hasLength(2));
    expect(await repo.eventsForDay(DateTime(2026, 12, 8)), isEmpty);

    // And the next year's date of the repeating one, the same way.
    final next = await repo.dayMarksInRange(
      DateTime(2027, 12, 1),
      DateTime(2028, 1, 1),
    );
    expect(next.counts, {DateTime(2027, 12, 9): 1});
    expect(await repo.eventsForDay(DateTime(2027, 12, 9)), hasLength(1));
  });

  test('a stretch begun before the range is marked from the range start',
      () async {
    final repo = await newRepo();
    await repo.createEvent(
      title: 'Trip',
      startAt: DateTime(2026, 9, 29, 8),
      endAt: DateTime(2026, 10, 2, 20),
    );

    final marks = await repo.dayMarksInRange(
      DateTime(2026, 10, 1),
      DateTime(2026, 11, 1),
    );
    expect(marks.counts, {
      DateTime(2026, 10, 1): 1,
      DateTime(2026, 10, 2): 1,
    });
    expect(marks.spans, {
      DateTime(2026, 10, 1): const DaySpan(fromBefore: true, intoAfter: true),
      DateTime(2026, 10, 2): const DaySpan(fromBefore: true, intoAfter: false),
    });
  });
}
