import 'package:flutter/material.dart';

import '../models/dates.dart';
import '../models/wording.dart';
import '../theme/tokens.dart';
import 'tap_fade.dart';

export '../models/dates.dart'
    show DaySpan, dayOnly, daysBetween, isSameDay, weekStartOf;

/// The 42 days (6 rows x 7 columns) drawn for [month], starting with the
/// week that contains its 1st.
List<DateTime> monthGridDays(DateTime month, bool weekStartsMonday) {
  final start = weekStartOf(DateTime(month.year, month.month, 1),
      weekStartsMonday);
  return List<DateTime>.generate(
    42,
    // DateTime normalises out-of-range days, so this walks into the
    // neighbouring months correctly, including across year boundaries.
    (i) => DateTime(start.year, start.month, start.day + i),
  );
}

/// Short weekday names in display order, starting Sunday or Monday.
List<String> weekdayHeaders(bool weekStartsMonday) {
  const labels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return weekStartsMonday ? labels : [labels[6], ...labels.take(6)];
}

/// The weekday (DateTime.monday ... DateTime.sunday) shown in [column].
int weekdayOfColumn(int column, bool weekStartsMonday) {
  if (weekStartsMonday) return column + 1;
  return column == 0 ? DateTime.sunday : column;
}

/// The month calendar: full-bleed cells, six rows always, so the grid is
/// the same height every month.
class MonthGrid extends StatelessWidget {
  final DateTime month;
  final DateTime selectedDay;
  final DateTime today;
  final Map<DateTime, int> eventCounts;

  /// Days covered by an event lasting more than one day.
  final Map<DateTime, DaySpan> spans;
  final bool weekStartsMonday;
  final bool colourWeekends;
  final HolidayNames holidays;
  final ValueChanged<DateTime> onSelect;

  const MonthGrid({
    super.key,
    required this.month,
    required this.selectedDay,
    required this.today,
    required this.eventCounts,
    this.spans = const {},
    required this.weekStartsMonday,
    required this.colourWeekends,
    this.holidays = noHolidays,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final days = monthGridDays(month, weekStartsMonday);

    return Column(
      children: [
        WeekdayHeader(
          weekStartsMonday: weekStartsMonday,
          colourWeekends: colourWeekends,
        ),
        Expanded(
          // Measured once for all 42 days: six equal rows.
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bool roomForName =
                  constraints.maxHeight / 6 >= DayCell.nameMinHeight;
              return Column(
                children: [
                  for (int row = 0; row < 6; row++)
                    Expanded(
                      child: Row(
                        children: [
                          for (int col = 0; col < 7; col++)
                            Expanded(
                              child: _cell(
                                days[row * 7 + col],
                                lastInRow: col == 6,
                                roomForName: roomForName,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _cell(
    DateTime day, {
    required bool lastInRow,
    required bool roomForName,
  }) {
    return DayCell(
      day: day,
      inMonth: day.month == month.month,
      selected: isSameDay(day, selectedDay),
      isToday: isSameDay(day, today),
      eventCount: eventCounts[dayOnly(day)] ?? 0,
      span: spans[dayOnly(day)],
      lastInRow: lastInRow,
      colourWeekends: colourWeekends,
      holidays: holidays(day),
      roomForName: roomForName,
      onTap: () => onSelect(day),
    );
  }
}

/// The Sun…Sat row above the grid, plus the rule under it. Its height is
/// [WeekdayHeader.height], which layouts subtract when sizing rows.
class WeekdayHeader extends StatelessWidget {
  final bool weekStartsMonday;
  final bool colourWeekends;

  const WeekdayHeader({
    super.key,
    required this.weekStartsMonday,
    required this.colourWeekends,
  });

  /// 28 for the labels and 1 for the hairline.
  static const double height = 29;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final labels = weekdayHeaders(weekStartsMonday);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 28,
          child: Row(
            children: [
              for (int col = 0; col < 7; col++)
                Expanded(
                  child: Center(
                    child: Text(
                      labels[col],
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: switch (
                            weekdayOfColumn(col, weekStartsMonday)) {
                          DateTime.sunday when colourWeekends => c.vermilion,
                          DateTime.saturday when colourWeekends => c.indigo,
                          _ => c.ink2,
                        },
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: c.line),
      ],
    );
  }
}

/// The holidays on a day, empty when there are none.
typedef HolidayNames = List<String> Function(DateTime day);

List<String> noHolidays(DateTime day) => const [];

/// One day in the month grid. [inMonth] false draws it in shadow, with a
/// grey number, as a day belonging to a neighbouring month. A holiday's
/// number is vermilion, and its name is shown under it when the cell is
/// tall enough.
///
/// The selected day is framed in ink, the whole cell, as a chosen cell is
/// in a spreadsheet. Today is a smaller frame around the number, like a
/// watch's date window. Nothing is ever drawn inverted, so both frames,
/// the weekend colours and the span line read the same on the selected
/// day as on any other.
///
/// Square dots below the number say how many events touch the day: one,
/// two or three, and three with a plus for four or more. A line along the
/// bottom marks a stretch of days covered by an event lasting more than
/// one day.
class DayCell extends StatelessWidget {
  final DateTime day;
  final bool inMonth;
  final bool selected;
  final bool isToday;
  final int eventCount;
  final DaySpan? span;

  /// The last cell of a row draws no rule on its right: the edge of the
  /// screen or panel is the edge.
  final bool lastInRow;
  final bool colourWeekends;
  final List<String> holidays;

  /// Whether the cell is tall enough ([nameMinHeight]) to show a holiday's
  /// name. The grid knows its row height, so it says; a cell measuring
  /// itself cost a layout pass per day, every time weeks scrolled in.
  final bool roomForName;
  final VoidCallback onTap;

  const DayCell({
    super.key,
    required this.day,
    required this.inMonth,
    required this.selected,
    required this.isToday,
    required this.eventCount,
    this.span,
    this.lastInRow = false,
    required this.colourWeekends,
    this.holidays = const [],
    this.roomForName = false,
    required this.onTap,
  });

  /// Below this height there's no room for a holiday's name under the
  /// number and dots, clear of the span line; the vermilion number alone
  /// marks it.
  static const double nameMinHeight = 68;

  /// How far a span line stops short of the cell's edge where the stretch
  /// begins or ends, so two stretches back to back read as two.
  static const double _spanInset = 6;

  /// The span line's distance from the bottom of the cell: clear of the
  /// selection frame, so on the selected day it still runs straight
  /// through.
  static const double _spanBottom = 6;

  Color _numberColour(KlhyetiColors c) {
    if (!inMonth) return c.ink3;
    if (holidays.isNotEmpty) return c.vermilion;
    if (colourWeekends && day.weekday == DateTime.sunday) return c.vermilion;
    if (colourWeekends && day.weekday == DateTime.saturday) return c.indigo;
    return c.ink;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final DaySpan? span = this.span;
    final String events = switch (eventCount) {
      0 => '',
      1 => ', 1 event',
      _ => ', $eventCount events',
    };

    return TapFade(
      onTap: onTap,
      selected: selected,
      // The arrow keys move the selection; 42 cells in the Tab order
      // would only be in the way.
      focusable: false,
      semanticLabel: '${weekdayNames[day.weekday - 1]} ${day.day} '
          '${monthNames[day.month - 1]}'
          '$events'
          '${isToday ? ', today' : ''}'
          '${holidays.isEmpty ? '' : ', holiday: ${holidays.join(', ')}'}',
      // The whole cell is the tap target; only the marker inside is small.
      child: DecoratedBox(
        decoration: BoxDecoration(
          // Other months' days in shadow: where this month ends shows at
          // a glance (30 November beside 1 December, say).
          color: inMonth ? null : c.outside,
          border: Border(
            right: lastInRow ? BorderSide.none : BorderSide(color: c.line),
            bottom: BorderSide(color: c.line),
          ),
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: selected
              ? BoxDecoration(border: Border.all(color: c.ink, width: 3))
              : const BoxDecoration(),
          child: Stack(
            children: [
              Positioned.fill(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      height: 26,
                      constraints: const BoxConstraints(minWidth: 30),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: isToday
                          ? BoxDecoration(
                              border: Border.all(color: c.ink, width: 2),
                            )
                          : null,
                      child: Text(
                        '${day.day}',
                        maxLines: 1,
                        softWrap: false,
                        style: numeralStyle(
                          size: 16,
                          color: _numberColour(c),
                          weight: (isToday || selected)
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    SizedBox(
                      height: 6,
                      child: eventCount == 0 ? null : _dots(c),
                    ),
                    if (holidays.isNotEmpty && roomForName)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(2, 2, 2, 0),
                        child: Text(
                          holidays.first,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 9,
                            height: 1.2,
                            color: inMonth ? c.vermilion : c.ink3,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (span != null)
                Positioned(
                  left: span.fromBefore ? 0 : _spanInset,
                  right: span.intoAfter ? 0 : _spanInset,
                  bottom: _spanBottom,
                  height: 3,
                  // The dots' grey: it marks events, like them, and full
                  // ink was louder than anything else in the grid.
                  child: ColoredBox(color: c.ink2),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// One square per event up to three, then a plus for more: the exact
  /// number is one tap away, in the day's list. The plus is drawn, not
  /// typed, so it sits centred on the dots instead of on a text baseline.
  Widget _dots(KlhyetiColors c) {
    final int shown = eventCount > 3 ? 3 : eventCount;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (int i = 0; i < shown; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1.5),
            child: SizedBox(
              width: 4,
              height: 4,
              child: ColoredBox(color: c.ink2),
            ),
          ),
        if (eventCount > 3)
          Padding(
            padding: const EdgeInsets.only(left: 1.5),
            child: SizedBox(
              width: 6,
              height: 6,
              child: Stack(
                children: [
                  Center(
                    child: SizedBox(
                      width: 6,
                      height: 2,
                      child: ColoredBox(color: c.ink2),
                    ),
                  ),
                  Center(
                    child: SizedBox(
                      width: 2,
                      height: 6,
                      child: ColoredBox(color: c.ink2),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// The small month used twelve times over in the year view.
///
/// Sized to be read at a glance: a 15 pt month name and 10 pt days. The
/// month the calendar was showing ([framed]) is a raised plate with an
/// ink frame, and the other months of its year are [quiet]: their name
/// and plain days in the secondary grey (still 4.5:1 or more), weekend
/// and holiday colours kept. Today is a solid ink square.
class MiniMonth extends StatelessWidget {
  final DateTime month;
  final bool framed;
  final bool quiet;
  final DateTime today;
  final Map<DateTime, int> eventCounts;
  final bool weekStartsMonday;
  final bool colourWeekends;
  final HolidayNames holidays;
  final VoidCallback onTap;

  const MiniMonth({
    super.key,
    required this.month,
    this.framed = false,
    this.quiet = false,
    required this.today,
    required this.eventCounts,
    required this.weekStartsMonday,
    required this.colourWeekends,
    this.holidays = noHolidays,
    required this.onTap,
  });

  /// The height a MiniMonth needs; the year view lays its grid out by it.
  static const double height = 156;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final days = monthGridDays(month, weekStartsMonday);
    final isCurrentMonth =
        month.year == today.year && month.month == today.month;

    return TapFade(
      onTap: onTap,
      semanticLabel: '${monthNames[month.month - 1]} ${month.year}'
          '${isCurrentMonth ? ', this month' : ''}'
          '${framed ? ', shown in the calendar' : ''}',
      child: Container(
        // With the 2 dp frame, 6 above and 4 below as before 1.2, so
        // [height] still holds the contents exactly. Narrow at the sides,
        // to give each day's number as much room as there is.
        padding: const EdgeInsets.fromLTRB(2, 4, 2, 2),
        // The frame is drawn for every month, transparent but for one, so
        // that month's contents sit exactly where the others' do.
        decoration: BoxDecoration(
          color: framed ? c.surface : null,
          border: Border.all(
            color: framed ? c.ink : Colors.transparent,
            width: 2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                monthNames[month.month - 1],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: quiet ? c.ink2 : c.ink,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                for (final label in weekdayHeaders(weekStartsMonday))
                  Expanded(
                    child: Center(
                      child: Text(
                        label.substring(0, 1),
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.2,
                          color: c.ink2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            for (int row = 0; row < 6; row++)
              Row(
                children: [
                  for (int col = 0; col < 7; col++)
                    Expanded(
                      child: _MiniDay(
                        day: days[row * 7 + col],
                        inMonth: days[row * 7 + col].month == month.month,
                        isToday: isSameDay(days[row * 7 + col], today),
                        hasEvents:
                            (eventCounts[dayOnly(days[row * 7 + col])] ?? 0) >
                                0,
                        isHoliday: holidays(days[row * 7 + col]).isNotEmpty,
                        colourWeekends: colourWeekends,
                        quiet: quiet,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _MiniDay extends StatelessWidget {
  final DateTime day;
  final bool inMonth;
  final bool isToday;
  final bool hasEvents;
  final bool isHoliday;
  final bool colourWeekends;
  final bool quiet;

  const _MiniDay({
    required this.day,
    required this.inMonth,
    required this.isToday,
    required this.hasEvents,
    required this.isHoliday,
    required this.colourWeekends,
    required this.quiet,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // Days of the neighbouring months are left blank: at this size they
    // only blur where one month ends.
    if (!inMonth) return const SizedBox(height: 18);

    Color colour = quiet ? c.ink2 : c.ink;
    if (isToday) {
      colour = c.bg;
    } else if (isHoliday) {
      colour = c.vermilion;
    } else if (colourWeekends && day.weekday == DateTime.sunday) {
      colour = c.vermilion;
    } else if (colourWeekends && day.weekday == DateTime.saturday) {
      colour = c.indigo;
    }

    return SizedBox(
      height: 18,
      child: Column(
        children: [
          Container(
            width: 18,
            height: 15,
            alignment: Alignment.center,
            color: isToday ? c.ink : Colors.transparent,
            child: Text(
              '${day.day}',
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
              // 10, not 11: in three columns on a phone a day is about
              // 15 dp wide, and two digits at 11 left barely a hair
              // between one number and the next.
              style: numeralStyle(
                size: 10,
                color: colour,
                weight: isToday ? FontWeight.w700 : FontWeight.w500,
              ).copyWith(height: 1.2),
            ),
          ),
          SizedBox(
            height: 3,
            child: hasEvents
                ? Center(
                    child: SizedBox(
                      width: 3,
                      height: 3,
                      child: ColoredBox(color: c.ink2),
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}
