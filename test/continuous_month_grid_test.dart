// The continuous grid's positions are arithmetic over a very long list,
// and the month it names comes from what is on screen. Both are easy to
// get subtly wrong and only show on a phone, so they are pinned down here.

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klhyeti/theme/app_theme.dart';
import 'package:klhyeti/widgets/continuous_month_grid.dart';
import 'package:klhyeti/widgets/month_grid.dart';

const double rowHeight = 60;

ContinuousMonthGrid grid({
  MonthJump? jump,
  ValueChanged<DateTime>? onMonth,
  double rows = rowHeight,
}) {
  return ContinuousMonthGrid(
    focusedMonth: DateTime(2026, 9),
    selectedDay: DateTime(2026, 9, 15),
    today: DateTime(2026, 9, 15),
    eventCounts: const {},
    weekStartsMonday: false,
    colourWeekends: true,
    rowHeight: rows,
    jump: jump,
    onSelect: (_) {},
    onFocusedMonthChanged: onMonth ?? (_) {},
  );
}

/// Exactly six rows tall, at the top of the test screen.
Widget host(ContinuousMonthGrid child) {
  return MaterialApp(
    theme: buildKlhyetiTheme(Brightness.light),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 420,
          height: WeekdayHeader.height + 6 * child.rowHeight,
          child: child,
        ),
      ),
    ),
  );
}

Finder cell(DateTime day) => find.byWidgetPredicate(
      (widget) => widget is DayCell && widget.day == day,
    );

/// The list's scroll position, as the user's fingers and the wheel move it.
ScrollPosition position(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable)).position;

/// The first week shown at the top: the top of [day]'s row is the top of
/// the list.
void expectAtTop(WidgetTester tester, DateTime day) {
  expect(tester.getTopLeft(cell(day)).dy, closeTo(WeekdayHeader.height, 0.5));
}

void main() {
  testWidgets('opens with the focused month\'s first week at the top',
      (tester) async {
    await tester.pumpWidget(host(grid()));
    // September 2026 begins on a Tuesday; with Sunday first, its first
    // week starts on Sunday 30 August.
    expect(tester.getTopLeft(cell(DateTime(2026, 8, 30))).dy,
        closeTo(WeekdayHeader.height, 0.5));
  });

  testWidgets('scrolling names the month that fills most of the screen',
      (tester) async {
    DateTime? reported;
    await tester.pumpWidget(host(grid(onMonth: (m) => reported = m)));
    expect(reported, isNull, reason: 'nothing to report before scrolling');

    // About five weeks up, slowly, so the fling adds little.
    await tester.timedDrag(find.byType(ListView), const Offset(0, -300),
        const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(reported, DateTime(2026, 10));
    // And it came to rest on a row boundary.
    final double top = tester.getTopLeft(find.byType(ListView)).dy;
    final double firstRow = tester.getTopLeft(cell(DateTime(2026, 10, 4))).dy;
    final double offRow = (firstRow - top) % rowHeight;
    expect(math.min(offRow, rowHeight - offRow), closeTo(0, 0.5));
  });

  testWidgets('a jump brings the month\'s first week to the top',
      (tester) async {
    await tester.pumpWidget(host(grid()));
    await tester.pumpWidget(host(grid(jump: MonthJump(DateTime(2027, 1)))));
    await tester.pumpAndSettle();
    // Friday 1 January 2027: its week starts on Sunday 27 December.
    expect(tester.getTopLeft(cell(DateTime(2026, 12, 27))).dy,
        closeTo(WeekdayHeader.height, 0.5));
  });

  testWidgets('a far jump makes the list afresh around the month',
      (tester) async {
    await tester.pumpWidget(host(grid()));
    await tester.pumpWidget(host(grid(jump: MonthJump(DateTime(2040, 1)))));
    await tester.pumpAndSettle();
    // 1 January 2040 is a Sunday: its week starts that day.
    expectAtTop(tester, DateTime(2040, 1, 1));
  });

  testWidgets('near the start, a year is added without moving the weeks',
      (tester) async {
    await tester.pumpWidget(host(grid()));
    // The list opens 104 weeks before 30 August 2026. Row 10 is near
    // enough to its start to make it grow.
    final DateTime row10 = DateTime(2026, 8, 30 - 7 * 94);
    position(tester).jumpTo(10 * rowHeight);
    await tester.pump();
    expectAtTop(tester, row10);
    expect(position(tester).pixels, (10 + 52) * rowHeight,
        reason: 'the offset moved down with the rows added above');
  });

  testWidgets('near the end, a year is added', (tester) async {
    await tester.pumpWidget(host(grid()));
    final double before = position(tester).maxScrollExtent;
    position(tester).jumpTo(before - 10 * rowHeight);
    await tester.pump();
    expect(position(tester).maxScrollExtent, before + 52 * rowHeight);
  });

  testWidgets('one wheel notch moves exactly one week', (tester) async {
    await tester.pumpWidget(host(grid()));
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer
        .addPointer(location: tester.getCenter(find.byType(ListView))));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
    await tester.pumpAndSettle();
    expectAtTop(tester, DateTime(2026, 9, 6));

    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
    await tester.pumpAndSettle();
    expectAtTop(tester, DateTime(2026, 8, 30));
  });

  testWidgets('rows resized keep the same week at the top', (tester) async {
    await tester.pumpWidget(host(grid()));
    await tester.pumpWidget(host(grid(rows: 80)));
    expectAtTop(tester, DateTime(2026, 8, 30));
    await tester.pumpAndSettle();
    expectAtTop(tester, DateTime(2026, 8, 30));
  });
}
