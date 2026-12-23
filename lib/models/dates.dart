/// Calendar-date helpers shared by the model, the data layer and the
/// grids. A "day" here is a local date at midnight.
library;

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// The first day of the week that contains [day].
DateTime weekStartOf(DateTime day, bool weekStartsMonday) {
  // DateTime.weekday runs Monday == 1 ... Sunday == 7.
  final back = weekStartsMonday ? day.weekday - 1 : day.weekday % 7;
  return DateTime(day.year, day.month, day.day - back);
}

/// Whole calendar days from [a] to [b]. Counted between UTC midnights of
/// the same dates, so a 23- or 25-hour daylight-saving day still counts
/// as exactly one.
int daysBetween(DateTime a, DateTime b) {
  return DateTime.utc(b.year, b.month, b.day)
      .difference(DateTime.utc(a.year, a.month, a.day))
      .inDays;
}

/// The first and the last local day an event from [start] to [end] is on.
///
/// An end exactly at midnight belongs to the day before: 22:00 to 00:00 is
/// one day. An end at or before the start (which 1.1 could save for an
/// all-day event) is read as no length at all, on the day it starts, so
/// the event can always be found and fixed. The dots, the span lines, the
/// day's list and the conflicts screen all go by this.
(DateTime, DateTime) daysTouched(DateTime start, DateTime end) {
  final DateTime last = end.isAfter(start)
      ? end.subtract(const Duration(milliseconds: 1))
      : start;
  return (dayOnly(start.toLocal()), dayOnly(last.toLocal()));
}

/// Where a day sits in a stretch of days covered by an event lasting more
/// than one day. The grid draws it as a line along the bottom of the day's
/// cell, running to the cell's edge on a side where the stretch carries on.
class DaySpan {
  /// The stretch began on an earlier day.
  final bool fromBefore;

  /// The stretch carries on into the next day.
  final bool intoAfter;

  const DaySpan({required this.fromBefore, required this.intoAfter});

  @override
  bool operator ==(Object other) =>
      other is DaySpan &&
      other.fromBefore == fromBefore &&
      other.intoAfter == intoAfter;

  @override
  int get hashCode => Object.hash(fromBefore, intoAfter);
}

/// A date as yyyymmdd: how holidays and a schedule's skipped dates are
/// stored.
int ymd(DateTime date) => date.year * 10000 + date.month * 100 + date.day;

/// The local date a yyyymmdd stands for.
DateTime fromYmd(int value) =>
    DateTime(value ~/ 10000, value ~/ 100 % 100, value % 100);
