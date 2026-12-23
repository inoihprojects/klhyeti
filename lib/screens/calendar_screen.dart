import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/event_repository.dart';
import '../data/holiday_repository.dart';
import '../data/reminders.dart';
import '../data/settings_repository.dart';
import '../models/calendar_event.dart';
import '../models/wording.dart';
import '../sync/sync_reconciler.dart';
import '../sync/sync_service.dart';
import '../theme/tokens.dart';
import '../widgets/continuous_month_grid.dart';
import '../widgets/event_list.dart';
import '../widgets/event_sheet.dart';
import '../widgets/haptics.dart';
import '../widgets/metal_background.dart';
import '../widgets/month_grid.dart';
import '../widgets/paging.dart';
import '../widgets/settings_rows.dart' show chooseOne;
import '../widgets/tap_fade.dart';
import 'conflict_resolution_screen.dart';
import 'event_edit_screen.dart';
import 'settings_screen.dart';
import 'sync_screen.dart';
import 'year_screen.dart';

/// The event sheet may take up to this share of the space under the month
/// bar on a phone...
const double _sheetMaxShare = 0.5;

/// ...and always leaves each of the paged grid's six rows at least this
/// tall: room for a day's number and dots.
const double _minRowHeight = 44;

/// Continuous rows keep one height whatever the day: six weeks fit above a
/// sheet holding the day's bar and two events. A shorter sheet shows more
/// weeks, a taller one fewer, with the selected week kept in view.
const double _referenceSheet =
    EventSheet.headerHeight + 2 * EventRow.typicalHeight;

const double _wideLayoutBreakpoint = 900;

class CalendarScreen extends StatefulWidget {
  final EventRepository repo;
  final SettingsRepository settings;
  final HolidayRepository holidays;
  final SyncService sync;

  /// Null where nothing reminds (tests).
  final Reminders? reminders;

  const CalendarScreen({
    super.key,
    required this.repo,
    required this.settings,
    required this.holidays,
    required this.sync,
    this.reminders,
  });

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen>
    with WidgetsBindingObserver {
  late DateTime _focusedMonth;
  late DateTime _selectedDay;
  late DateTime _today;

  /// Goes off when the day is over: see [_checkToday].
  Timer? _midnight;

  Map<DateTime, int> _counts = const {};
  Map<DateTime, DaySpan> _spans = const {};

  /// The months [_counts] and [_spans] cover: from the first day of one
  /// month up to, not including, the first day of another. And the months
  /// of the load under way, if any.
  DateTime? _marksFrom;
  DateTime? _marksTo;
  DateTime? _loadingFrom;
  DateTime? _loadingTo;
  int _marksRequest = 0;

  /// The selected day's events; null while they load.
  List<CalendarEvent>? _events;

  /// The last events loaded, for whichever day: the sheet keeps their
  /// height while the next day's load, instead of dipping and rising.
  List<CalendarEvent> _lastEvents = const [];

  int _lastDirection = 1;

  /// For the continuous grid: a new object whenever a month should be
  /// brought into view (arrows, Today, the year view).
  MonthJump? _monthJump;

  final ScrollController _dayList = ScrollController();

  bool get _continuous => widget.settings.continuousMonths;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _today = dayOnly(now);
    _selectedDay = _today;
    _focusedMonth = DateTime(now.year, now.month);
    // Redraw as soon as a setting or the holiday regions change, even
    // while another screen is on top.
    widget.settings.addListener(_redraw);
    widget.holidays.addListener(_redraw);
    // Events can change under the calendar: a sync running in the
    // background, started by this device or another.
    widget.repo.addListener(_reload);
    widget.sync.addListener(_redraw);
    WidgetsBinding.instance.addObserver(this);
    _checkToday();
    _reload();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.settings.removeListener(_redraw);
    widget.holidays.removeListener(_redraw);
    widget.repo.removeListener(_reload);
    widget.sync.removeListener(_redraw);
    _dayList.dispose();
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  /// Coming back to Klhyeti: it may have been away overnight, asleep, when
  /// no timer runs.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkToday();
  }

  /// Moves today's frame on when the day has changed, and sets the timer
  /// for the next midnight. A selection still on the old today goes along;
  /// one the user has moved elsewhere stays.
  void _checkToday() {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _midnight?.cancel();
    _midnight = Timer(
        tomorrow.difference(now) + const Duration(seconds: 1), _checkToday);
    final today = dayOnly(now);
    if (today == _today) return;
    final bool along = _selectedDay == _today;
    setState(() => _today = today);
    if (along) _selectDay(today);
  }

  Future<void> _reload() async {
    await Future.wait([_loadCounts(again: true), _loadEvents()]);
  }

  /// Loads the dots and span lines for four months either side of the one
  /// shown, unless those around it (a month before, two after, for the
  /// days of neighbouring months the grid shows) are loaded already.
  /// [again] reloads them anyway, after events changed.
  ///
  /// So a hard fling past a dozen months costs a few loads, and as many
  /// redraws of the weeks on screen, instead of a dozen.
  Future<void> _loadCounts({bool again = false}) async {
    final month = _focusedMonth;
    final needFrom = DateTime(month.year, month.month - 1, 1);
    final needTo = DateTime(month.year, month.month + 2, 1);
    bool covers(DateTime? from, DateTime? to) =>
        from != null &&
        to != null &&
        !needFrom.isBefore(from) &&
        !needTo.isAfter(to);
    if (!again &&
        (covers(_marksFrom, _marksTo) || covers(_loadingFrom, _loadingTo))) {
      return;
    }
    final start = DateTime(month.year, month.month - 4, 1);
    final end = DateTime(month.year, month.month + 5, 1);
    // While scrolling, loads can overlap; only the newest counts.
    final int request = ++_marksRequest;
    _loadingFrom = start;
    _loadingTo = end;
    final marks = await widget.repo.dayMarksInRange(start, end);
    if (!mounted || request != _marksRequest) return;
    _loadingFrom = null;
    _loadingTo = null;
    setState(() {
      _counts = marks.counts;
      _spans = marks.spans;
      _marksFrom = start;
      _marksTo = end;
    });
  }

  Future<void> _loadEvents() async {
    final day = _selectedDay;
    final events = await widget.repo.eventsForDay(day);
    if (!mounted || day != _selectedDay) return;
    setState(() {
      _events = events;
      _lastEvents = events;
    });
  }

  void _goToMonth(DateTime month, {int? direction}) {
    final target = DateTime(month.year, month.month);
    // The continuous grid scrolls even to the month already named, so
    // Today or an arrow press re-aligns a list scrolled partway.
    if (target == _focusedMonth && !_continuous) return;
    final bool changed = target != _focusedMonth;
    setState(() {
      _lastDirection = direction ?? (target.isAfter(_focusedMonth) ? 1 : -1);
      _focusedMonth = target;
      if (_continuous) _monthJump = MonthJump(target);
    });
    if (changed) _loadCounts();
  }

  void _stepMonth(int delta) {
    _goToMonth(
      DateTime(_focusedMonth.year, _focusedMonth.month + delta),
      direction: delta,
    );
  }

  /// The continuous grid names the month that fills most of the screen.
  /// A tick marks crossing into another month.
  void _onVisibleMonthChanged(DateTime month) {
    if (month == _focusedMonth) return;
    tick();
    setState(() => _focusedMonth = month);
    _loadCounts();
  }

  void _selectDay(DateTime day) {
    final normalised = dayOnly(day);
    // Paged, a day from a neighbouring month turns the page to it.
    // Continuous, it is already on screen; the grid scrolls by itself if
    // the selection walks off the edge.
    if (!_continuous &&
        (normalised.year != _focusedMonth.year ||
            normalised.month != _focusedMonth.month)) {
      _goToMonth(DateTime(normalised.year, normalised.month));
    }
    setState(() {
      _selectedDay = normalised;
      _events = null;
    });
    if (_dayList.hasClients) _dayList.jumpTo(0);
    _loadEvents();
  }

  void _goToToday() {
    _checkToday();
    _selectDay(_today);
    _goToMonth(DateTime(_today.year, _today.month));
  }

  Future<void> _openEditor(CalendarEvent? event) async {
    CalendarEvent? existing = event;
    bool onlyThisDate = false;
    // One date of a repeating event: that date, or all of them?
    if (event != null && event.occurrenceDay != null) {
      final which = await chooseOne<bool>(
        context,
        title: event.title,
        options: {
          true: 'Only ${dayHeading(event.startAt.toLocal())}',
          false: 'All dates',
        },
      );
      if (which == null || !mounted) return;
      if (which.$1) {
        onlyThisDate = true;
      } else {
        existing = await widget.repo.getById(event.id);
        if (existing == null || !mounted) return;
      }
    }
    // What it saves or deletes comes back through the repository, which
    // tells this screen (see [initState]).
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EventEditScreen(
          repo: widget.repo,
          settings: widget.settings,
          existing: existing,
          initialDay: _selectedDay,
          onlyThisDate: onlyThisDate,
          reminders: widget.reminders,
        ),
      ),
    );
  }

  Future<void> _openYearView() async {
    final month = await Navigator.of(context).push<DateTime>(
      MaterialPageRoute(
        builder: (_) => YearScreen(
          repo: widget.repo,
          settings: widget.settings,
          holidays: widget.holidays,
          year: _focusedMonth.year,
          focusedMonth: _focusedMonth,
          today: _today,
        ),
      ),
    );
    if (month != null) _goToMonth(month);
  }

  Future<void> _openRoute(Widget screen) => Navigator.of(context)
      .push<void>(MaterialPageRoute<void>(builder: (_) => screen));

  /// The sync button: syncs with every paired device it can reach, or,
  /// with none paired yet, opens the screen where pairing is done.
  Future<void> _syncNow() async {
    final sync = widget.sync;
    final paired = await sync.peers.all();
    if (!mounted) return;
    if (paired.isEmpty) {
      await _openRoute(SyncScreen(
        repo: widget.repo,
        settings: widget.settings,
        sync: sync,
      ));
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final report = await sync.syncAll(settle: _settle);
    if (!mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(report.describe())));
  }

  /// The user pressed Sync and is here, so conflicts are shown at once.
  Future<bool> _settle(ReconcileResult result) async {
    if (!mounted) return false;
    return ConflictResolutionScreen.show(
      context,
      repo: widget.repo,
      settings: widget.settings,
      result: result,
    );
  }

  /// Component arithmetic, not Duration: adding 24 hours across a
  /// daylight-saving change can land on the same day again.
  void _shiftSelection(int days) {
    _selectDay(DateTime(
        _selectedDay.year, _selectedDay.month, _selectedDay.day + days));
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      _shiftSelection(-1);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      _shiftSelection(1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _shiftSelection(-7);
    } else if (key == LogicalKeyboardKey.arrowDown) {
      _shiftSelection(7);
    } else if (key == LogicalKeyboardKey.pageUp) {
      _stepMonth(-1);
    } else if (key == LogicalKeyboardKey.pageDown) {
      _stepMonth(1);
    } else if (key == LogicalKeyboardKey.keyN) {
      _openEditor(null);
    } else if (key == LogicalKeyboardKey.keyT) {
      _goToToday();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final bool wide =
        MediaQuery.sizeOf(context).width >= _wideLayoutBreakpoint;

    return Scaffold(
      // This screen has no text fields. Left to resize, it would re-lay
      // out the whole calendar on every frame of a keyboard sliding in on
      // a screen above it.
      resizeToAvoidBottomInset: false,
      // The light (the gradient) stays where it is; the grain is painted
      // part by part, so that under the scrolling weeks it can scroll with
      // them while the bars above stay still.
      body: MetalBackground(
        child: Focus(
          autofocus: true,
          onKeyEvent: _handleKey,
          child: Column(
            children: [
              BrushedGrain(
                child: SafeArea(
                  bottom: false,
                  child: Column(
                    children: [
                      _header(c),
                      if (widget.sync.unsettledWith.isNotEmpty)
                        _conflictBar(c),
                      _monthBar(c),
                      Divider(height: 1, thickness: 1, color: c.line),
                    ],
                  ),
                ),
              ),
              Expanded(
                // The system's strip at the bottom is the same size whether
                // or not a keyboard is up (viewPadding, not padding): with
                // padding, a keyboard rising over a screen on top shrank
                // the calendar underneath, and closing it made the weeks
                // jolt. On a phone the sheet runs down behind the strip.
                child: wide
                    ? SafeArea(
                        top: false,
                        maintainBottomViewPadding: true,
                        child: _wideBody(c),
                      )
                    : SafeArea(
                        top: false,
                        bottom: false,
                        child: _narrowBody(c),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Shown while an automatic sync has left conflicts. A tap syncs again,
  /// with the conflict screen this time.
  Widget _conflictBar(KlhyetiColors c) {
    final names = widget.sync.unsettledWith.map((n) => '"$n"').join(', ');
    return TapFade(
      onTap: widget.sync.busy ? null : _syncNow,
      child: Container(
        width: double.infinity,
        color: c.surfaceAlt,
        padding: const EdgeInsets.symmetric(
            horizontal: Insets.md, vertical: Insets.sm),
        child: Row(
          children: [
            Icon(Icons.call_split, size: 18, color: c.ink2),
            const SizedBox(width: Insets.sm),
            Expanded(
              child: Text(
                'Conflicts with $names to settle',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: c.ink),
              ),
            ),
            Text(
              'Settle',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: c.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(KlhyetiColors c) {
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          const SizedBox(width: Insets.md),
          Text(
            'Kl̥h₁yéti',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: c.ink,
            ),
          ),
          const Spacer(),
          IconButton(
            // Two arrows chasing each other: the usual sign for sync. (A
            // chain link until 1.2, which most people read as "copy link".)
            icon: const Icon(Icons.sync),
            tooltip: widget.sync.busy ? 'Syncing…' : 'Sync now',
            onPressed: widget.sync.busy ? null : _syncNow,
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => _openRoute(
              SettingsScreen(
                repo: widget.repo,
                settings: widget.settings,
                holidays: widget.holidays,
                sync: widget.sync,
              ),
            ),
          ),
          const SizedBox(width: Insets.sm),
        ],
      ),
    );
  }

  Widget _monthBar(KlhyetiColors c) {
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          const SizedBox(width: Insets.md),
          TapFade(
            onTap: _openYearView,
            semanticLabel: 'Show the whole year',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Insets.sm),
              child: Text(
                '${monthNames[_focusedMonth.month - 1]} '
                '${_focusedMonth.year}',
                style: numeralStyle(
                  size: 20,
                  color: c.ink,
                  weight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.chevron_left),
            tooltip: 'Previous month',
            onPressed: () => _stepMonth(-1),
          ),
          // A word, not a dot: the control a calendar is used for most
          // shouldn't have to be learnt.
          OutlinedButton(
            onPressed: _goToToday,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 34),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: const Text('Today'),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            tooltip: 'Next month',
            onPressed: () => _stepMonth(1),
          ),
          const SizedBox(width: Insets.sm),
        ],
      ),
    );
  }

  /// [rowHeight] is used by the continuous grid only; the paged grid
  /// divides whatever height it is given into six rows.
  Widget _grid(double rowHeight) {
    if (_continuous) {
      return ContinuousMonthGrid(
        focusedMonth: _focusedMonth,
        selectedDay: _selectedDay,
        today: _today,
        eventCounts: _counts,
        spans: _spans,
        weekStartsMonday: widget.settings.weekStartsMonday,
        colourWeekends: widget.settings.colourWeekends,
        holidays: widget.holidays.namesOn,
        rowHeight: rowHeight,
        jump: _monthJump,
        onSelect: _selectDay,
        onFocusedMonthChanged: _onVisibleMonthChanged,
      );
    }

    return BrushedGrain(
      child: PageTurner(
        onTurn: _stepMonth,
        reversed: widget.settings.pagingReversed,
        // The month doesn't scroll, so an up-and-down swipe is taken here
        // and does nothing, instead of turning the page by its drift.
        holdVertical: true,
        child: PageSwitcher(
          direction: _lastDirection,
          child: MonthGrid(
            // The key is what tells the switcher a different month arrived.
            key: ValueKey<DateTime>(_focusedMonth),
            month: _focusedMonth,
            selectedDay: _selectedDay,
            today: _today,
            eventCounts: _counts,
            spans: _spans,
            weekStartsMonday: widget.settings.weekStartsMonday,
            colourWeekends: widget.settings.colourWeekends,
            holidays: widget.holidays.namesOn,
            onSelect: _selectDay,
          ),
        ),
      ),
    );
  }

  Widget _wideBody(KlhyetiColors c) {
    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => _grid(math.max(
              24.0,
              (constraints.maxHeight - WeekdayHeader.height) / 6,
            )),
          ),
        ),
        VerticalDivider(width: 1, thickness: 1, color: c.line),
        SizedBox(
          width: 360,
          child: EventPanel(
            header: _dayBar(c),
            day: _selectedDay,
            events: _events,
            previous: _lastEvents,
            use24HourTime: widget.settings.use24HourTime,
            scrollController: _dayList,
            onOpen: _openEditor,
          ),
        ),
      ],
    );
  }

  /// Phones and narrow windows: the grid on top, the event sheet below it,
  /// as tall as the selected day's events need (see [EventSheet]). The
  /// grid takes the rest: the paged month's rows grow and shrink with it,
  /// while the continuous weeks keep their height and show more or fewer.
  Widget _narrowBody(KlhyetiColors c) {
    final double bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    return LayoutBuilder(
      builder: (context, constraints) {
        final double room = constraints.maxHeight - bottomInset;
        final double sheetMax = math.max(
          EventSheet.leastMaxHeight,
          math.min(
            room * _sheetMaxShare,
            room - WeekdayHeader.height - 6 * _minRowHeight,
          ),
        );
        final double rowHeight = math.max(
          24.0,
          (room - math.min(_referenceSheet, room * 0.4) -
                  WeekdayHeader.height) /
              6,
        );

        return Column(
          children: [
            Expanded(child: _grid(rowHeight)),
            EventSheet(
              header: _dayBar(c),
              day: _selectedDay,
              events: _events,
              previous: _lastEvents,
              use24HourTime: widget.settings.use24HourTime,
              maxHeight: sheetMax,
              bottomInset: bottomInset,
              scrollController: _dayList,
              onOpen: _openEditor,
            ),
          ],
        );
      },
    );
  }

  /// The selected day's bar, on the sheet and on the side panel: its date
  /// and holidays, and the button that adds an event to it.
  Widget _dayBar(KlhyetiColors c) {
    return Row(
      children: [
        const SizedBox(width: Insets.md),
        Expanded(child: _dayTitle(c)),
        _addButton(c),
        const SizedBox(width: Insets.sm),
      ],
    );
  }

  /// The selected day's date, and its holidays in vermilion under it.
  Widget _dayTitle(KlhyetiColors c) {
    final holidays = widget.holidays.namesOn(_selectedDay);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          dayHeading(_selectedDay),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: c.ink,
          ),
        ),
        if (holidays.isNotEmpty)
          Text(
            holidays.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: c.vermilion),
          ),
      ],
    );
  }

  /// Adds an event on the selected day. It sits in the day's own bar, next
  /// to the date it adds to. (Until 1.2 it floated over the calendar and
  /// covered the last day of the grid.)
  Widget _addButton(KlhyetiColors c) {
    return IconButton(
      onPressed: () => _openEditor(null),
      tooltip: 'Add event',
      style: IconButton.styleFrom(
        backgroundColor: c.ink,
        foregroundColor: c.bg,
        fixedSize: const Size(44, 44),
        shape: const RoundedRectangleBorder(),
      ),
      icon: const Icon(Icons.add),
    );
  }
}
