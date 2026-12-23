import 'package:flutter/material.dart';

import '../models/calendar_event.dart';
import '../models/dates.dart';
import '../models/wording.dart';
import '../theme/tokens.dart';
import 'tap_fade.dart';

/// A time in the user's choice of 12 or 24 hours, or, with [use24h] null,
/// in the system's.
String formatTimeOfDay(BuildContext context, DateTime local, bool? use24h) =>
    clockText(local, use24h ?? MediaQuery.alwaysUse24HourFormatOf(context));

/// One day's events: time in a fixed column, a thin rule, then title and a
/// second line with location and description.
///
/// An event lasting more than one day shows, on [day], only what happens
/// that day: its start time on the first day, "Until" and its end time on
/// the last, and "All day" in between; its second line gives the dates.
class EventRow extends StatelessWidget {
  final CalendarEvent event;

  /// The day the list is for.
  final DateTime day;
  final bool? use24HourTime;
  final VoidCallback onTap;

  const EventRow({
    super.key,
    required this.event,
    required this.day,
    required this.use24HourTime,
    required this.onTap,
  });

  /// About how tall a row with a title and one line under it is. Layouts
  /// that save room for a few events use it; nothing is cut to fit it.
  static const double typicalHeight = 60;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final start = event.startAt.toLocal();
    final end = event.endAt.toLocal();
    final (DateTime firstDay, DateTime lastDay) =
        daysTouched(event.startAt, event.endAt);
    final bool multiDay = lastDay.isAfter(firstDay);
    final bool startsHere = isSameDay(day, firstDay);
    final bool endsHere = isSameDay(day, lastDay);

    final rule = event.recurrence;
    final meta = <String>[
      if (multiDay) dateRange(firstDay, lastDay),
      if (rule != null) describeRepeat(rule, start),
      if ((event.location ?? '').trim().isNotEmpty) event.location!.trim(),
      if ((event.description ?? '').trim().isNotEmpty)
        event.description!.trim().replaceAll('\n', ' '),
    ].join(' · ');

    return TapFade(
      onTap: onTap,
      child: Container(
        color: Colors.transparent,
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 56,
              child: event.allDay || (!startsHere && !endsHere)
                  ? Text(
                      'All day',
                      style: TextStyle(fontSize: 12, color: c.ink2),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (startsHere)
                          Text(
                            formatTimeOfDay(context, start, use24HourTime),
                            style: numeralStyle(size: 13, color: c.ink),
                          )
                        else
                          Text(
                            'Until',
                            style: TextStyle(fontSize: 12, color: c.ink2),
                          ),
                        if (endsHere)
                          Text(
                            formatTimeOfDay(context, end, use24HourTime),
                            style: numeralStyle(
                              size: startsHere ? 12 : 13,
                              color: startsHere ? c.ink2 : c.ink,
                            ),
                          ),
                      ],
                    ),
            ),
            Container(
              width: 2,
              height: 32,
              margin: const EdgeInsets.only(right: Insets.md, top: 2),
              color: c.ink,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: c.ink,
                    ),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: c.ink2),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A day's events, one [EventRow] each with a rule between them, for the
/// event sheet on a phone and the side panel on a wide window.
///
/// Nothing at all for a day with none. The day's bar above it names the
/// day and holds the add button, so an empty day needs no words.
class DayEvents extends StatelessWidget {
  final DateTime day;
  final List<CalendarEvent> events;
  final bool? use24HourTime;
  final ValueChanged<CalendarEvent> onOpen;

  const DayEvents({
    super.key,
    required this.day,
    required this.events,
    required this.use24HourTime,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < events.length; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: c.line),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Insets.md),
            child: EventRow(
              event: events[i],
              day: day,
              use24HourTime: use24HourTime,
              onTap: () => onOpen(events[i]),
            ),
          ),
        ],
      ],
    );
  }
}
