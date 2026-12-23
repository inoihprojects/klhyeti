import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/tokens.dart';
import 'metal_background.dart';
import 'month_grid.dart';
import 'paging.dart';

/// A request for [ContinuousMonthGrid] to bring a month into view, with
/// its first week at the top.
///
/// The grid acts whenever it is handed a different MonthJump object, not a
/// different month, so asking for the month already shown (pressing Today
/// after scrolling away a little) still scrolls. Create a new one per
/// request; never reuse or const-construct one.
class MonthJump {
  final DateTime month;
  MonthJump(this.month);
}

/// Weeks as one continuous vertical list, with no month boundaries.
///
/// The month owning most of the visible rows is reported through
/// [onFocusedMonthChanged]; the parent names it in the header and passes
/// it back as [focusedMonth], whose days are drawn at full strength and
/// the rest faded. Rows are a fixed [rowHeight] and scrolling settles on
/// a row boundary, so a week is never left cut in half at the top.
///
/// The list holds a few years at a time: two either side of where it
/// opens, and a year more whenever scrolling comes within half a year of
/// either end. So the scrollbar a computer shows spans those years, not
/// centuries, and the list still never runs out. A jump far outside it
/// starts it afresh there.
///
/// One notch of the mouse wheel moves it exactly one week.
class ContinuousMonthGrid extends StatefulWidget {
  final DateTime focusedMonth;
  final DateTime selectedDay;
  final DateTime today;
  final Map<DateTime, int> eventCounts;

  /// Days covered by an event lasting more than one day.
  final Map<DateTime, DaySpan> spans;
  final bool weekStartsMonday;
  final bool colourWeekends;
  final HolidayNames holidays;
  final double rowHeight;
  final MonthJump? jump;
  final ValueChanged<DateTime> onSelect;
  final ValueChanged<DateTime> onFocusedMonthChanged;

  const ContinuousMonthGrid({
    super.key,
    required this.focusedMonth,
    required this.selectedDay,
    required this.today,
    required this.eventCounts,
    this.spans = const {},
    required this.weekStartsMonday,
    required this.colourWeekends,
    this.holidays = noHolidays,
    required this.rowHeight,
    required this.jump,
    required this.onSelect,
    required this.onFocusedMonthChanged,
  });

  @override
  State<ContinuousMonthGrid> createState() => _ContinuousMonthGridState();
}

class _ContinuousMonthGridState extends State<ContinuousMonthGrid> {
  /// Weeks either side of the opening month when the list starts: about
  /// two years.
  static const int _openingWeeks = 104;

  /// Weeks added at a time (about a year), and how near an end, in weeks,
  /// the view may come before they are.
  static const int _growWeeks = 52;
  static const int _edgeWeeks = 26;

  /// The least time between two growths at the start, which also stops a
  /// scrollbar dragged against the top from adding a year on every move.
  static const Duration _growPause = Duration(milliseconds: 300);

  late DateTime _origin; // first day of row 0
  late int _weekCount;
  late final ScrollController _scroll;
  late DateTime _reportedMonth;
  double? _lastViewport;
  DateTime _lastGrownAtStart = DateTime.fromMillisecondsSinceEpoch(0);

  final WheelSteps _wheel = WheelSteps();

  /// Where the wheel is taking the list, while it glides there.
  double? _wheelTarget;

  /// While true, one of this list's own glides is running (a wheel notch,
  /// a month brought into view): growing then would leave it aiming at an
  /// offset that no longer means the same week, so growth waits.
  bool _gliding = false;
  int _glideId = 0;

  @override
  void initState() {
    super.initState();
    _openAround(widget.focusedMonth);
    _reportedMonth = widget.focusedMonth;
    _scroll = ScrollController(
      initialScrollOffset: _offsetForMonth(widget.focusedMonth),
      // An offset only means something with this list's own first week,
      // which differs from one list to the next: never restore an old one.
      keepScrollOffset: false,
    );
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Makes the list afresh, with [month]'s first week [_openingWeeks]
  /// rows from the top and as many after it.
  void _openAround(DateTime month) {
    final DateTime first = weekStartOf(
        DateTime(month.year, month.month, 1), widget.weekStartsMonday);
    _origin = _addWeeks(first, -_openingWeeks);
    _weekCount = 2 * _openingWeeks + 1;
  }

  static DateTime _addWeeks(DateTime day, int weeks) =>
      DateTime(day.year, day.month, day.day + 7 * weeks);

  DateTime _weekStart(int row) => _addWeeks(_origin, row);

  /// The row of [day]'s week: below 0 or past the last row when the list
  /// doesn't hold it. Exact, since both ends are week starts.
  int _rowOf(DateTime day) =>
      daysBetween(_origin, weekStartOf(day, widget.weekStartsMonday)) ~/ 7;

  double _offsetForMonth(DateTime month) =>
      _rowOf(DateTime(month.year, month.month, 1)) * widget.rowHeight;

  /// Whether [row] is in the list with at least [_edgeWeeks] either side.
  bool _holdsWithRoom(int row) =>
      row >= _edgeWeeks && row < _weekCount - _edgeWeeks;

  @override
  void didUpdateWidget(ContinuousMonthGrid oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.weekStartsMonday != widget.weekStartsMonday) {
      // Every week now begins on another day: make the list afresh around
      // the same month. Corrected now, before this frame is laid out, so
      // no frame shows the old offset over the new rows.
      final DateTime keep = _reportedMonth;
      _openAround(keep);
      if (_scroll.hasClients) {
        _scroll.position.correctPixels(_offsetForMonth(keep));
      }
    } else if (oldWidget.rowHeight != widget.rowHeight && _scroll.hasClients) {
      // Rows grew or shrank (the window changed size): the same week stays
      // at the top. Corrected a frame later, the list would first show
      // whichever week the old offset now falls on, maybe years away.
      final position = _scroll.position;
      final int top = (position.pixels / oldWidget.rowHeight).round();
      position.correctPixels(top * widget.rowHeight);
      _wheelTarget = null;
      if (_gliding) _afterFrame(_halt);
    }

    if (!identical(oldWidget.jump, widget.jump) && widget.jump != null) {
      final target = widget.jump!.month;
      _afterFrame(() => _scrollToMonth(target));
    } else if (!isSameDay(oldWidget.selectedDay, widget.selectedDay)) {
      // Arrow keys can walk the selection off screen; follow it.
      _afterFrame(() => _ensureVisible(widget.selectedDay, animate: true));
    }
  }

  void _afterFrame(VoidCallback action) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) action();
    });
  }

  double _clamp(double offset) {
    final position = _scroll.position;
    return math.max(
        position.minScrollExtent, math.min(position.maxScrollExtent, offset));
  }

  bool get _animate => Motion.of(context, Motion.month) != Duration.zero;

  /// Stops whatever is moving the list (a fling, a glide) where it is.
  void _halt() {
    _glideId++;
    _gliding = false;
    _wheelTarget = null;
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position is ScrollPositionWithSingleContext) position.goIdle();
  }

  /// Moves the list to [target] over [duration], or at once with reduced
  /// motion, then lets it grow if it came near an end.
  Future<void> _glide(double target, Duration duration) async {
    if (!_scroll.hasClients) return;
    if (!_animate) {
      _scroll.jumpTo(target);
      return;
    }
    final int id = ++_glideId;
    _gliding = true;
    await _scroll.animateTo(target,
        duration: duration, curve: Curves.easeOutCubic);
    if (!mounted || id != _glideId) return; // a newer move took over
    _gliding = false;
    _wheelTarget = null;
    _growNearEnds();
  }

  void _scrollToMonth(DateTime month) {
    if (!_scroll.hasClients) return;
    final int row = _rowOf(DateTime(month.year, month.month, 1));
    if (!_holdsWithRoom(row)) {
      // Not in the list, or near its end (the year view, Today after a
      // long scroll): make the list afresh around the month, already
      // there. A cut, as any far jump is.
      _halt();
      setState(() => _openAround(month));
      _scroll.position.correctPixels(_offsetForMonth(month));
      _reportedMonth = DateTime(month.year, month.month);
      return;
    }
    final double target = _clamp(row * widget.rowHeight);
    // A long way off is a cut, not a ride through dozens of weeks.
    if ((target - _scroll.offset).abs() > widget.rowHeight * 12) {
      _halt();
      _scroll.jumpTo(target);
    } else {
      _glide(target, Motion.monthScroll);
    }
  }

  /// Scrolls the least distance that shows [day]'s whole week. Targets are
  /// row boundaries, because the snapping physics would otherwise round a
  /// part-row target and could push the week half out again.
  void _ensureVisible(DateTime day, {required bool animate}) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final double h = widget.rowHeight;
    final int row = math.max(0, math.min(_weekCount - 1, _rowOf(day)));
    final double top = row * h;
    final double bottom = top + h;

    double? target;
    if (top < position.pixels) {
      target = top;
    } else if (bottom > position.pixels + position.viewportDimension) {
      target = ((bottom - position.viewportDimension) / h).ceilToDouble() * h;
    }
    if (target == null) return;
    target = _clamp(target);

    if (animate) {
      _glide(target, Motion.month);
    } else {
      _scroll.jumpTo(target);
    }
  }

  /// The grid's height changes with the event sheet's, which follows the
  /// selected day. Keep that day's week in view.
  bool _onMetrics(ScrollMetricsNotification notification) {
    final double viewport = notification.metrics.viewportDimension;
    final double? last = _lastViewport;
    _lastViewport = viewport;
    if (last != null && viewport != last) {
      _ensureVisible(widget.selectedDay, animate: false);
    }
    return false;
  }

  /// One wheel notch, one week: the list glides to the next row. Moved by
  /// the notch's own pixels, it would be pulled back to the nearest row,
  /// often the one it started from. Notches in quick succession add up to
  /// where the last one was heading.
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final int step = _wheel.add(event as PointerScrollEvent);
      if (step == 0 || !_scroll.hasClients) return;
      final double h = widget.rowHeight;
      final double from =
          _wheelTarget ?? (_scroll.offset / h).roundToDouble() * h;
      final double target = _clamp(from + step * h);
      _wheelTarget = target;
      _glide(target, Motion.step);
    });
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    // The listener can fire while a frame is being laid out (a jump that
    // clamps); the parent can't rebuild then, nor this list grow, so both
    // wait for after the frame.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      _afterFrame(_reportMonth);
      return;
    }
    _growNearEnds();
    _reportMonth();
  }

  /// Adds a year of weeks at whichever end the view has come near. Weeks
  /// added before the first push every row down, so the offset moves down
  /// with them in the same frame and nothing on screen shifts; a drag or
  /// a fling under way carries on from there.
  void _growNearEnds() {
    if (_gliding || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.hasContentDimensions) return;
    final double h = widget.rowHeight;
    final int top = (position.pixels / h).floor();
    final int bottom =
        ((position.pixels + position.viewportDimension) / h).ceil();
    final DateTime now = DateTime.now();
    if (top < _edgeWeeks &&
        now.difference(_lastGrownAtStart) >= _growPause) {
      _lastGrownAtStart = now;
      setState(() {
        _origin = _addWeeks(_origin, -_growWeeks);
        _weekCount += _growWeeks;
      });
      position.correctPixels(position.pixels + _growWeeks * h);
    } else if (bottom > _weekCount - _edgeWeeks) {
      setState(() => _weekCount += _growWeeks);
    }
  }

  void _reportMonth() {
    if (!_scroll.hasClients) return;
    final month = _majorityMonth(_scroll.position);
    if (month == _reportedMonth) return;
    _reportedMonth = month;
    widget.onFocusedMonthChanged(month);
  }

  /// The month with the most visible days, each row weighted by how much
  /// of it is on screen. On a tie the month already shown stays, so the
  /// header doesn't flicker at the exact midpoint.
  DateTime _majorityMonth(ScrollPosition position) {
    final double h = widget.rowHeight;
    final double top = position.pixels;
    final double bottom = top + position.viewportDimension;
    final int first = math.max(0, (top / h).floor());
    final int last = math.min(_weekCount - 1, ((bottom - 0.5) / h).floor());

    final weight = <DateTime, double>{};
    for (int i = first; i <= last; i++) {
      final double shown =
          (math.min(bottom, (i + 1) * h) - math.max(top, i * h)) / h;
      if (shown <= 0) continue;
      final start = _weekStart(i);
      for (int d = 0; d < 7; d++) {
        final day = DateTime(start.year, start.month, start.day + d);
        final month = DateTime(day.year, day.month);
        weight[month] = (weight[month] ?? 0) + shown;
      }
    }

    DateTime best = _reportedMonth;
    double bestWeight = weight[_reportedMonth] ?? -1;
    weight.forEach((month, w) {
      if (w > bestWeight) {
        best = month;
        bestWeight = w;
      }
    });
    return best;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        BrushedGrain(
          child: WeekdayHeader(
            weekStartsMonday: widget.weekStartsMonday,
            colourWeekends: widget.colourWeekends,
          ),
        ),
        Expanded(
          // The grain scrolls with the weeks, like a sheet of metal moving
          // under a fixed light.
          child: BrushedGrain(
            follow: _scroll,
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: _onMetrics,
              child: ListView.builder(
                controller: _scroll,
                padding: EdgeInsets.zero,
                physics: WeekSnapPhysics(rowHeight: () => widget.rowHeight),
                itemExtent: widget.rowHeight,
                itemCount: _weekCount,
                // Weeks hold nothing worth keeping once scrolled away, so
                // each skips the keep-alive wrapper a list adds by default.
                addAutomaticKeepAlives: false,
                itemBuilder: (context, index) => _week(index),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// One week. Each row listens for the wheel itself: a list hands a wheel
  /// event to whoever inside it asks first, and only so can a notch move
  /// one week instead of the list's own pixel scrolling.
  Widget _week(int index) {
    final start = _weekStart(index);
    final bool roomForName = widget.rowHeight >= DayCell.nameMinHeight;
    return Listener(
      onPointerSignal: _onPointerSignal,
      child: Row(
        children: [
          for (int d = 0; d < 7; d++)
            Expanded(
              child: _day(
                DateTime(start.year, start.month, start.day + d),
                lastInRow: d == 6,
                roomForName: roomForName,
              ),
            ),
        ],
      ),
    );
  }

  Widget _day(
    DateTime day, {
    required bool lastInRow,
    required bool roomForName,
  }) {
    return DayCell(
      day: day,
      inMonth: day.year == widget.focusedMonth.year &&
          day.month == widget.focusedMonth.month,
      selected: isSameDay(day, widget.selectedDay),
      isToday: isSameDay(day, widget.today),
      eventCount: widget.eventCounts[day] ?? 0,
      span: widget.spans[day],
      lastInRow: lastInRow,
      colourWeekends: widget.colourWeekends,
      holidays: widget.holidays(day),
      roomForName: roomForName,
      onTap: () => widget.onSelect(day),
    );
  }
}

/// Lets a fling run its natural distance, then settles on the nearest
/// row boundary, so the list always rests with a whole week at the top.
///
/// [rowHeight] is read when needed rather than copied: a list keeps its
/// first physics object until the physics *type* changes, so a copied
/// height would go stale when the rows are resized.
class WeekSnapPhysics extends ScrollPhysics {
  final ValueGetter<double> rowHeight;

  const WeekSnapPhysics({required this.rowHeight, super.parent});

  @override
  WeekSnapPhysics applyTo(ScrollPhysics? ancestor) {
    return WeekSnapPhysics(rowHeight: rowHeight, parent: buildParent(ancestor));
  }

  @override
  Simulation? createBallisticSimulation(
      ScrollMetrics position, double velocity) {
    // Past either end, the platform's own overscroll behaviour applies.
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }

    // Where the platform's fling would stop, rounded to a row.
    final Simulation? natural =
        super.createBallisticSimulation(position, velocity);
    final double projected = natural?.x(10.0) ?? position.pixels;
    final double h = rowHeight();
    final double target = math.max(
      position.minScrollExtent,
      math.min(position.maxScrollExtent, (projected / h).roundToDouble() * h),
    );

    final Tolerance tolerance = toleranceFor(position);
    if ((target - position.pixels).abs() < tolerance.distance &&
        velocity.abs() < tolerance.velocity) {
      return null;
    }
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }
}
