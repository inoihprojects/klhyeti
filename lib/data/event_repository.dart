import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../models/calendar_event.dart';
import '../models/dates.dart';
import '../models/revision.dart';
import 'app_database.dart';

/// Owns the local SQLite database and is the single place the rest of the
/// app (UI + sync) reads and writes events through.
///
/// Notifies its listeners whenever events change, by an edit here or by a
/// sync, so the calendar can redraw even while a sync runs in the
/// background. [edits] counts only the edits made on this device: that
/// is what automatic sync waits for, and a sync's own writes must not set
/// off another sync.
class EventRepository extends ChangeNotifier {
  final ValueNotifier<int> edits = ValueNotifier<int>(0);

  Database? _db;
  String? _deviceId;

  /// This device's own stable id, generated once on first run and reused
  /// forever after. Call [init] before reading this.
  String get deviceId {
    final id = _deviceId;
    if (id == null) {
      throw StateError('EventRepository.init() has not completed yet.');
    }
    return id;
  }

  /// [dbPath] and [singleInstance] are for tests — see
  /// [openAppDatabase]'s doc comment. The real app just calls `init()`.
  Future<void> init({String? dbPath, bool singleInstance = true}) async {
    final db = await openAppDatabase(
      path: dbPath,
      singleInstance: singleInstance,
    );
    _db = db;
    _deviceId = await _loadOrCreateDeviceId(db);
  }

  /// The open database, so other repositories (settings) can share it.
  Database get database => _database;

  Database get _database {
    final db = _db;
    if (db == null) {
      throw StateError('EventRepository.init() has not completed yet.');
    }
    return db;
  }

  Future<String> _loadOrCreateDeviceId(Database db) async {
    final rows = await db.query('device_identity', limit: 1);
    if (rows.isNotEmpty) {
      return rows.first['id']! as String;
    }
    final id = newUuid();
    await db.insert('device_identity', {'id': id});
    return id;
  }

  // --- Reads used by the calendar UI ---------------------------------

  /// Events overlapping the local calendar day of [day]; its time of day is
  /// ignored. The bounds are this device's own midnights: UTC midnights
  /// would shift the day by the timezone offset, putting early-morning
  /// events on the previous day's list (east of UTC) or late-evening ones
  /// on the next (west of it), while their dots stayed on the right day.
  Future<List<CalendarEvent>> eventsForDay(DateTime day) async {
    final DateTime start = DateTime(day.year, day.month, day.day);
    // Component arithmetic, not Duration: a daylight-saving day can be 23
    // or 25 hours long.
    final DateTime end = DateTime(day.year, day.month, day.day + 1);
    final rows = await _database.query(
      'events',
      where: 'deleted = 0 AND rrule IS NULL AND $_overlaps',
      whereArgs: _overlapArgs(start, end),
    );
    final events = rows.map(CalendarEvent.fromDbMap).toList();
    for (final series in await _repeatingStartedBefore(end)) {
      events.addAll(series.occurrencesOverlapping(start, end));
    }
    events.sort(_inDayOrder);
    return events;
  }

  /// All-day events first, then by start. Titles and ids settle a tie, so
  /// a day reads the same every time and on every device.
  static int _inDayOrder(CalendarEvent a, CalendarEvent b) {
    if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
    for (final int order in [
      a.startAt.compareTo(b.startAt),
      a.title.compareTo(b.title),
    ]) {
      if (order != 0) return order;
    }
    return a.id.compareTo(b.id);
  }

  /// One-off events touching [start, end): those that begin before its end
  /// and finish after its start, or, with no length, begin inside it. The
  /// same rule as [daysTouched], in SQL.
  static const String _overlaps = 'start_at < ? AND '
      '(end_at > ? OR (end_at <= start_at AND start_at >= ?))';

  static List<int> _overlapArgs(DateTime start, DateTime end) {
    final int from = start.toUtc().millisecondsSinceEpoch;
    return [end.toUtc().millisecondsSinceEpoch, from, from];
  }

  /// Repeating events whose first date starts before [end]: the only ones
  /// that can have a date before it.
  Future<List<CalendarEvent>> _repeatingStartedBefore(DateTime end) async {
    final rows = await _database.query(
      'events',
      where: 'deleted = 0 AND rrule IS NOT NULL AND start_at < ?',
      whereArgs: [end.toUtc().millisecondsSinceEpoch],
    );
    return rows.map(CalendarEvent.fromDbMap).toList();
  }

  /// How many events touch each local day in [rangeStart, rangeEnd), by
  /// the same rule as [eventsForDay], so a day's dots always match the
  /// list shown when it is tapped. Keys are local midnight, so they can be
  /// compared to a calendar cell.
  Future<Map<DateTime, int>> eventCountsInRange(
      DateTime rangeStart, DateTime rangeEnd) async {
    return (await dayMarksInRange(rangeStart, rangeEnd)).counts;
  }

  /// [eventCountsInRange], plus where events lasting more than one day
  /// run: each day they cover, and whether the stretch carries on from the
  /// day before and into the day after. [rangeStart] and [rangeEnd] are
  /// local midnights.
  Future<({Map<DateTime, int> counts, Map<DateTime, DaySpan> spans})>
      dayMarksInRange(DateTime rangeStart, DateTime rangeEnd) async {
    final rows = await _database.query(
      'events',
      columns: ['start_at', 'end_at'],
      where: 'deleted = 0 AND rrule IS NULL AND $_overlaps',
      whereArgs: _overlapArgs(rangeStart, rangeEnd),
    );
    final times = <(DateTime, DateTime)>[
      for (final row in rows)
        (
          DateTime.fromMillisecondsSinceEpoch(row['start_at']! as int,
              isUtc: true),
          DateTime.fromMillisecondsSinceEpoch(row['end_at']! as int,
              isUtc: true),
        ),
      for (final series in await _repeatingStartedBefore(rangeEnd))
        for (final date in series.occurrencesOverlapping(rangeStart, rangeEnd))
          (date.startAt, date.endAt),
    ];

    final DateTime firstDay = dayOnly(rangeStart);
    final counts = <DateTime, int>{};
    final spans = <DateTime, DaySpan>{};
    for (final (start, end) in times) {
      final (DateTime first, DateTime last) = daysTouched(start, end);
      // Component arithmetic, not Duration: a daylight-saving day can be
      // 23 or 25 hours long.
      for (DateTime day = first.isBefore(firstDay) ? firstDay : first;
          !day.isAfter(last) && day.isBefore(rangeEnd);
          day = DateTime(day.year, day.month, day.day + 1)) {
        counts[day] = (counts[day] ?? 0) + 1;
        if (!last.isAfter(first)) continue;
        final DaySpan? before = spans[day];
        spans[day] = DaySpan(
          fromBefore: (before?.fromBefore ?? false) || day.isAfter(first),
          intoAfter: (before?.intoAfter ?? false) || day.isBefore(last),
        );
      }
    }
    return (counts: counts, spans: spans);
  }

  Future<CalendarEvent?> getById(String id) => _find(_database, id);

  // --- Reading and writing one event ------------------------------------
  //
  // Each takes the database or a transaction on it. Inside a transaction
  // only the transaction may be used: the database itself waits for it.

  static Future<CalendarEvent?> _find(DatabaseExecutor db, String id) async {
    final rows = await db.query('events', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : CalendarEvent.fromDbMap(rows.first);
  }

  static Future<void> _write(DatabaseExecutor db, CalendarEvent event) async {
    await db.insert('events', _row(event),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// A device running an older version may still send deleted events with
  /// their old content attached; that is never stored.
  static Map<String, Object?> _row(CalendarEvent event) =>
      (event.deleted ? event.asTombstone() : event).toDbMap();

  // --- Writes from the UI ---------------------------------------------

  void _edited() {
    edits.value++;
    notifyListeners();
  }

  CalendarEvent _newEvent({
    required String title,
    String? description,
    String? location,
    required DateTime startAt,
    required DateTime endAt,
    required bool allDay,
    String? rrule,
  }) {
    return CalendarEvent(
      id: newUuid(),
      title: title,
      description: description,
      location: location,
      startAt: startAt,
      endAt: endAt,
      allDay: allDay,
      updatedAt: DateTime.now().toUtc(),
      originDeviceId: deviceId,
      rev: newRevision(),
      rrule: rrule,
    );
  }

  /// Returns the new event's id.
  Future<String> createEvent({
    required String title,
    String? description,
    String? location,
    required DateTime startAt,
    required DateTime endAt,
    bool allDay = false,
    String? rrule,
  }) async {
    final event = _newEvent(
      title: title,
      description: description,
      location: location,
      startAt: startAt,
      endAt: endAt,
      allDay: allDay,
      rrule: rrule,
    );
    await _write(_database, event);
    _edited();
    return event.id;
  }

  /// Rebuilds the row from scratch rather than using [CalendarEvent.copyWith]
  /// so that clearing a field (e.g. deleting the description) actually
  /// clears it instead of being ignored as "no change" — copyWith can't
  /// tell "leave this alone" apart from "set this to null".
  Future<void> updateEvent(
    CalendarEvent existing, {
    required String title,
    String? description,
    String? location,
    required DateTime startAt,
    required DateTime endAt,
    required bool allDay,
    String? rrule,
  }) async {
    await _write(
      _database,
      CalendarEvent(
        id: existing.id,
        title: title,
        description: description,
        location: location,
        startAt: startAt,
        endAt: endAt,
        allDay: allDay,
        updatedAt: DateTime.now().toUtc(),
        originDeviceId: deviceId,
        rev: newRevision(),
        history: existing.historyForNextEdit(),
        rrule: rrule,
        // Skipped dates belong to a schedule; a one-off has none.
        exdates: rrule == null ? const [] : existing.exdates,
      ),
    );
    _edited();
  }

  /// Leaves the date [day] (yyyymmdd) out of the repeating event [id]:
  /// deleting that one date. An edit of the schedule, so it syncs.
  Future<void> skipDate(String id, int day) async {
    await _database.transaction((txn) => _skip(txn, id, day));
    _edited();
  }

  Future<void> _skip(DatabaseExecutor db, String id, int day) async {
    final series = await _find(db, id);
    if (series == null || series.deleted || series.exdates.contains(day)) {
      return;
    }
    await _write(
      db,
      series.copyWith(
        exdates: [...series.exdates, day]..sort(),
        updatedAt: DateTime.now().toUtc(),
        originDeviceId: deviceId,
        rev: newRevision(),
        history: series.historyForNextEdit(),
      ),
    );
  }

  /// Changes one date of a repeating event: that date is left out of the
  /// schedule and becomes an event of its own, with the values given. Both
  /// or neither: cut off between the two, the date would be lost.
  /// Returns that event's id.
  Future<String> detachDate(
    String id,
    int day, {
    required String title,
    String? description,
    String? location,
    required DateTime startAt,
    required DateTime endAt,
    required bool allDay,
  }) async {
    final event = _newEvent(
      title: title,
      description: description,
      location: location,
      startAt: startAt,
      endAt: endAt,
      allDay: allDay,
    );
    await _database.transaction((txn) async {
      await _skip(txn, id, day);
      await _write(txn, event);
    });
    _edited();
    return event.id;
  }

  /// Soft-delete: keeps the row as a tombstone so the deletion can be
  /// synced to the other device instead of silently reappearing there.
  Future<void> softDelete(String id) async {
    final existing = await getById(id);
    if (existing == null) return;
    await _write(
      _database,
      existing.asTombstone(
        updatedAt: DateTime.now().toUtc(),
        originDeviceId: deviceId,
        rev: newRevision(),
        history: existing.historyForNextEdit(),
      ),
    );
    _edited();
  }

  // --- Used by the sync layer -------------------------------------------

  /// Everything, tombstones included — see ARCHITECTURE.md for why a sync
  /// sends the full dataset instead of an incremental delta.
  Future<List<CalendarEvent>> allEventsForExport() async {
    final rows = await _database.query('events');
    return rows.map(CalendarEvent.fromDbMap).toList();
  }

  /// Writes an event exactly as given, revision and all.
  Future<void> applyIncoming(CalendarEvent event) => _write(_database, event);

  /// What a sync does to the events here. [decide] is given every event
  /// held here, by id, and returns the versions to store.
  ///
  /// All in one transaction: a sync that is cut off leaves nothing half
  /// done, and an edit saved here at the same moment falls either before
  /// it, and is judged like the rest, or after it, never in between, where
  /// it would be overwritten unseen. It is also far quicker than an event
  /// at a time when a device syncs for the first time.
  ///
  /// Listeners are told once, at the end, and only if something was
  /// stored. It doesn't count as an edit (see [edits]).
  Future<void> applySync(
      List<CalendarEvent> Function(Map<String, CalendarEvent> held)
          decide) async {
    final int stored = await _database.transaction((txn) async {
      final held = <String, CalendarEvent>{
        for (final row in await txn.query('events'))
          row['id']! as String: CalendarEvent.fromDbMap(row),
      };
      final List<CalendarEvent> versions = decide(held);
      final batch = txn.batch();
      for (final event in versions) {
        batch.insert('events', _row(event),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
      return versions.length;
    });
    if (stored > 0) notifyListeners();
  }

  /// Settles a conflict: [keep]'s content, as a new revision made on top
  /// of both [keep] and [other], so that whichever of the two a device
  /// holds, it takes this one as newer and doesn't ask again.
  ///
  /// If the event here is no longer either of the two (it changed while
  /// the person was choosing), nothing is written: the choice was made
  /// without seeing that change. The next sync finds the conflict again.
  Future<void> resolveConflict({
    required CalendarEvent keep,
    required CalendarEvent other,
  }) async {
    await _database.transaction((txn) async {
      final String? rev = (await _find(txn, keep.id))?.rev;
      if (rev != keep.rev && rev != other.rev) return;
      await _write(
        txn,
        keep.copyWith(
          updatedAt: DateTime.now().toUtc(),
          originDeviceId: deviceId,
          rev: newRevision(),
          history: mergeHistories([
            [keep.rev, other.rev],
            keep.history,
            other.history,
          ]),
        ),
      );
    });
    _edited();
  }
}
