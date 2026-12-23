import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/calendar_event.dart';
import '../theme/tokens.dart';
import 'event_list.dart';

/// The selected day's bar (its date, holidays and add button) and its
/// events, under the calendar on a phone.
///
/// As tall as the day needs, up to [maxHeight]: no events, the bar alone;
/// one event, the bar and one row; two, two rows; and so on. Past
/// [maxHeight] the events scroll inside it, with the scrollbar showing so
/// it is plain that there are more. There is nothing to drag.
///
/// A new height glides into place ([Motion.sheet]). While [events] is null
/// (a new day's events still loading, for a moment) it keeps the height
/// of [previous], drawn invisibly, so a tap on another day doesn't make it
/// dip and rise again.
///
/// [bottomInset] is the system's strip at the bottom of the screen: the
/// plate runs down behind it, and its contents stop above it.
class EventSheet extends StatelessWidget {
  final Widget header;
  final DateTime day;
  final List<CalendarEvent>? events;
  final List<CalendarEvent> previous;
  final bool? use24HourTime;
  final double maxHeight;
  final double bottomInset;
  final ScrollController scrollController;
  final ValueChanged<CalendarEvent> onOpen;

  const EventSheet({
    super.key,
    required this.header,
    required this.day,
    required this.events,
    this.previous = const [],
    required this.use24HourTime,
    required this.maxHeight,
    this.bottomInset = 0,
    required this.scrollController,
    required this.onOpen,
  });

  /// The day's bar: date and holidays on the left, the add button right.
  static const double headerHeight = 56;

  /// The lit edge along the top of the plate.
  static const double _edge = 1;

  /// The least room [maxHeight] should allow: the bar and about one event.
  static const double leastMaxHeight =
      _edge + headerHeight + EventRow.typicalHeight;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final List<CalendarEvent>? events = this.events;
    final List<CalendarEvent> shown = events ?? previous;

    return DecoratedBox(
      // A flat plate on the metal: a shadowed edge where it meets the page
      // and a lit one just inside it. No drop shadow. The plate is outside
      // the gliding size, so while the sheet shrinks it is still filled.
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.bevelLo)),
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: AnimatedSize(
          duration: Motion.of(context, Motion.sheet),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(height: _edge, color: c.bevelHi),
              SizedBox(height: headerHeight, child: header),
              if (shown.isNotEmpty)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.max(0.0, maxHeight - _edge - headerHeight),
                  ),
                  child: Visibility(
                    visible: events != null,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: DayEventScroll(
                      controller: scrollController,
                      child: DayEvents(
                        day: day,
                        events: shown,
                        use24HourTime: use24HourTime,
                        onOpen: onOpen,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The selected day's bar and events filling the side panel of a wide
/// window, the events scrolling under the bar when they don't fit. Shares
/// its parts, and its way of waiting for a day's events, with
/// [EventSheet].
class EventPanel extends StatelessWidget {
  final Widget header;
  final DateTime day;
  final List<CalendarEvent>? events;
  final List<CalendarEvent> previous;
  final bool? use24HourTime;
  final ScrollController scrollController;
  final ValueChanged<CalendarEvent> onOpen;

  const EventPanel({
    super.key,
    required this.header,
    required this.day,
    required this.events,
    this.previous = const [],
    required this.use24HourTime,
    required this.scrollController,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final List<CalendarEvent>? events = this.events;
    return ColoredBox(
      color: c.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: EventSheet.headerHeight, child: header),
          Expanded(
            child: Visibility(
              visible: events != null,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: DayEventScroll(
                controller: scrollController,
                child: DayEvents(
                  day: day,
                  events: events ?? previous,
                  use24HourTime: use24HourTime,
                  onOpen: onOpen,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The events scrolling, when there are more than the room for them, with
/// a scrollbar that shows whenever there is more to see, on every platform.
/// (Left to itself a phone would show it only while scrolling, and a
/// computer would add a second one.)
class DayEventScroll extends StatelessWidget {
  final ScrollController controller;
  final Widget child;

  const DayEventScroll({
    super.key,
    required this.controller,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      controller: controller,
      thumbVisibility: true,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: SingleChildScrollView(
          controller: controller,
          // A little air under the last event.
          padding: const EdgeInsets.only(bottom: Insets.sm),
          child: child,
        ),
      ),
    );
  }
}
