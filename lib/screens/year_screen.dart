import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/event_repository.dart';
import '../data/holiday_repository.dart';
import '../data/settings_repository.dart';
import '../theme/tokens.dart';
import '../widgets/metal_background.dart';
import '../widgets/month_grid.dart';
import '../widgets/paging.dart';

/// Twelve months at a glance; tapping one returns it to the calendar
/// screen, which then shows that month.
///
/// The month the calendar was showing sits on a raised plate, framed, and
/// the other months of its year are drawn a step quieter, so coming back
/// here shows where you were at a glance (today keeps its solid square).
///
/// Another year: the arrows, a sideways swipe, the mouse wheel (once the
/// months, when they don't all fit, have scrolled as far as they go), or
/// the arrow and Page keys.
class YearScreen extends StatefulWidget {
  final EventRepository repo;
  final SettingsRepository settings;
  final HolidayRepository holidays;
  final int year;
  final DateTime focusedMonth;
  final DateTime today;

  const YearScreen({
    super.key,
    required this.repo,
    required this.settings,
    required this.holidays,
    required this.year,
    required this.focusedMonth,
    required this.today,
  });

  @override
  State<YearScreen> createState() => _YearScreenState();
}

class _YearScreenState extends State<YearScreen> {
  late int _year = widget.year;
  int _direction = 1;
  Map<DateTime, int> _counts = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final year = _year;
    final counts = await widget.repo.eventCountsInRange(
      DateTime(year, 1, 1),
      DateTime(year + 1, 1, 1),
    );
    if (!mounted || year != _year) return;
    setState(() => _counts = counts);
  }

  void _stepYear(int delta) {
    setState(() {
      _year += delta;
      _direction = delta;
    });
    _load();
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.pageUp) {
      _stepYear(-1);
    } else if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.pageDown) {
      _stepYear(1);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Four columns on wide windows, three on phones, two on the narrowest,
  /// where three would squeeze the numbers into each other.
  static int _columns(double width) {
    if (width >= 720) return 4;
    if (width >= 340) return 3;
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final int columns = _columns(MediaQuery.sizeOf(context).width);
    final DateTime shown = widget.focusedMonth;
    // Taken as values, not read from the fields in the builder below: the
    // year leaving keeps showing its own months while it fades out.
    final int year = _year;
    final Map<DateTime, int> counts = _counts;
    // Only the year holding the month the calendar showed has one month
    // set apart; another year's months are all drawn alike.
    final bool setApart = shown.year == year;

    // The same metal page as the month view, under the bar too. The bar's
    // grain stays put; the months' grain scrolls with them.
    return MetalBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          flexibleSpace: const BrushedGrain(child: SizedBox.expand()),
          title: Text(
            '$_year',
            style:
                numeralStyle(size: 24, color: c.ink, weight: FontWeight.w700),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.chevron_left),
              tooltip: 'Previous year',
              onPressed: () => _stepYear(-1),
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              tooltip: 'Next year',
              onPressed: () => _stepYear(1),
            ),
            const SizedBox(width: Insets.sm),
          ],
        ),
        body: Focus(
          autofocus: true,
          onKeyEvent: _handleKey,
          child: PageTurner(
            onTurn: _stepYear,
            reversed: widget.settings.pagingReversed,
            child: PageSwitcher(
              direction: _direction,
              child: _YearPage(
                key: ValueKey<int>(year),
                columns: columns,
                month: (context, index) {
                  final month = DateTime(year, index + 1);
                  final bool framed = setApart && month.month == shown.month;
                  return MiniMonth(
                    month: month,
                    framed: framed,
                    quiet: setApart && !framed,
                    today: widget.today,
                    eventCounts: counts,
                    weekStartsMonday: widget.settings.weekStartsMonday,
                    colourWeekends: widget.settings.colourWeekends,
                    holidays: widget.holidays.namesOn,
                    onTap: () => Navigator.of(context).pop(month),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One year's twelve months, under a grain that scrolls with them when
/// they don't all fit. A page of its own, with its own scroll position,
/// so the year leaving and the year arriving never share one while they
/// cross-fade.
class _YearPage extends StatefulWidget {
  final int columns;

  /// Builds the month at [index], 0 for January.
  final IndexedWidgetBuilder month;

  const _YearPage({super.key, required this.columns, required this.month});

  @override
  State<_YearPage> createState() => _YearPageState();
}

class _YearPageState extends State<_YearPage> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BrushedGrain(
      follow: _scroll,
      child: SafeArea(
        child: GridView.builder(
          controller: _scroll,
          // Tighter than before 1.2, to leave each day's number more room.
          padding: const EdgeInsets.all(Insets.xs),
          itemCount: 12,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: widget.columns,
            // Drawn at their real size, never shrunk to fit: shrinking is
            // what made the months too small to tell apart.
            mainAxisExtent: MiniMonth.height,
            mainAxisSpacing: Insets.sm,
            crossAxisSpacing: 6,
          ),
          itemBuilder: widget.month,
        ),
      ),
    );
  }
}
