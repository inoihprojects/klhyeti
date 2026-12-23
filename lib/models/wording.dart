/// How Klhyeti writes dates, times and repeats: every screen takes its
/// wording from here, so a date reads the same wherever it appears.
///
/// Plain functions with no Flutter in them, so the data layer (reminders)
/// can use them too. Writing a time in the system's own 12- or 24-hour
/// form needs the screen's settings: that is formatTimeOfDay, in
/// widgets/event_list.dart, which comes back here for the words.
library;

import 'recurrence.dart'; // also gives fromYmd, from dates.dart

const List<String> monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// Indexed by DateTime.weekday - 1 (Monday == 1).
const List<String> weekdayNames = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
];

/// "09:05", or "9:05am" when [twentyFour] is false.
String clockText(DateTime local, bool twentyFour) {
  String two(int n) => n.toString().padLeft(2, '0');
  if (twentyFour) return '${two(local.hour)}:${two(local.minute)}';
  final int h12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final String suffix = local.hour < 12 ? 'am' : 'pm';
  return '$h12:${two(local.minute)}$suffix';
}

/// "Wednesday 23 September": how a day is named above its events.
String dayHeading(DateTime day) =>
    '${weekdayNames[day.weekday - 1]} ${day.day} ${monthNames[day.month - 1]}';

/// "8 November 2026".
String longDate(DateTime day) =>
    '${day.day} ${monthNames[day.month - 1]} ${day.year}';

/// "5–9 October", "29 September – 2 October", or with years when they
/// differ: the days an event lasting more than one day covers.
String dateRange(DateTime first, DateTime last) {
  final String lastMonth = monthNames[last.month - 1];
  if (first.year != last.year) return '${longDate(first)} – ${longDate(last)}';
  if (first.month != last.month) {
    return '${first.day} ${monthNames[first.month - 1]} – '
        '${last.day} $lastMonth';
  }
  return '${first.day}–${last.day} $lastMonth';
}

/// "1st", "2nd", "23rd".
String ordinal(int n) {
  if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
  return switch (n % 10) { 1 => '${n}st', 2 => '${n}nd', 3 => '${n}rd', _ => '${n}th' };
}

/// "Every Sunday", "Every 2 weeks on Mon, Thu", "Every month on the 14th",
/// "Every year on 3 March, until 31 December 2030". [start] is the first
/// of the event's dates, or any of them: they share what is named.
String describeRepeat(Recurrence rule, DateTime start) {
  final n = rule.interval;
  final String text;
  switch (rule.unit) {
    case RepeatUnit.day:
      text = n == 1 ? 'Every day' : 'Every $n days';
    case RepeatUnit.week:
      final first = rule.weekStartsMonday ? DateTime.monday : DateTime.sunday;
      final days = rule.weekdays.toList()
        ..sort((a, b) => ((a - first + 7) % 7).compareTo((b - first + 7) % 7));
      final names = days.length == 1
          ? weekdayNames[days.single - 1]
          : days.map((d) => weekdayNames[d - 1].substring(0, 3)).join(', ');
      text = n == 1 ? 'Every $names' : 'Every $n weeks on $names';
    case RepeatUnit.month:
      final on = 'on the ${ordinal(start.day)}';
      text = n == 1 ? 'Every month $on' : 'Every $n months $on';
    case RepeatUnit.year:
      final on = 'on ${start.day} ${monthNames[start.month - 1]}';
      text = n == 1 ? 'Every year $on' : 'Every $n years $on';
  }
  final until = rule.until;
  if (until == null) return text;
  return '$text, until ${longDate(fromYmd(until))}';
}
