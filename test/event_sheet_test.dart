// The event sheet is as tall as the selected day's events and no taller,
// and past its limit the events scroll inside it. Getting the height wrong
// is what this sheet replaced (one event shown in the room of two, a third
// out of sight with nothing to say so), so the heights are pinned here.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klhyeti/models/calendar_event.dart';
import 'package:klhyeti/theme/app_theme.dart';
import 'package:klhyeti/theme/tokens.dart';
import 'package:klhyeti/widgets/event_list.dart';
import 'package:klhyeti/widgets/event_sheet.dart';

final DateTime day = DateTime(2026, 12, 21);

List<CalendarEvent> events(int count) => [
      for (int i = 0; i < count; i++)
        CalendarEvent(
          id: 'e$i',
          title: 'Event $i',
          startAt: DateTime(2026, 12, 21, 8 + i % 12),
          endAt: DateTime(2026, 12, 21, 9 + i % 12),
          updatedAt: DateTime.utc(2026, 12, 1),
          originDeviceId: 'test',
        ),
    ];

Widget host(
  ScrollController controller, {
  required List<CalendarEvent>? shown,
  List<CalendarEvent> previous = const [],
  double maxHeight = 400,
}) {
  return MaterialApp(
    theme: buildKlhyetiTheme(Brightness.light),
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: EventSheet(
          header: const Text('Monday 21 December'),
          day: day,
          events: shown,
          previous: previous,
          use24HourTime: true,
          maxHeight: maxHeight,
          scrollController: controller,
          onOpen: (_) {},
        ),
      ),
    ),
  );
}

double sheetHeight(WidgetTester tester) =>
    tester.getSize(find.byType(EventSheet)).height;

void main() {
  late ScrollController controller;

  setUp(() => controller = ScrollController());
  tearDown(() => controller.dispose());

  testWidgets('as tall as the day\'s events: none, one, two',
      (tester) async {
    await tester.pumpWidget(host(controller, shown: const []));
    await tester.pumpAndSettle();
    final double empty = sheetHeight(tester);
    expect(empty, EventSheet.headerHeight + 1,
        reason: 'the day\'s bar and its lit edge, nothing more');

    await tester.pumpWidget(host(controller, shown: events(1)));
    await tester.pumpAndSettle();
    final double row = tester.getSize(find.byType(EventRow)).height;
    expect(sheetHeight(tester), closeTo(empty + row + Insets.sm, 0.01),
        reason: 'one row, and a little air under it');

    await tester.pumpWidget(host(controller, shown: events(2)));
    await tester.pumpAndSettle();
    expect(sheetHeight(tester), closeTo(empty + 2 * row + 1 + Insets.sm, 0.01),
        reason: 'two rows and the rule between them');
  });

  testWidgets('past its limit, the events scroll inside it', (tester) async {
    await tester.pumpWidget(
        host(controller, shown: events(20), maxHeight: 300));
    await tester.pumpAndSettle();
    expect(sheetHeight(tester), closeTo(300, 0.01));
    expect(controller.position.maxScrollExtent, greaterThan(0));

    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(controller.offset, controller.position.maxScrollExtent,
        reason: 'the last event can be scrolled to');
  });

  testWidgets('while a day\'s events load, the height stays and the old '
      'rows can be neither seen nor tapped', (tester) async {
    await tester.pumpWidget(host(controller, shown: events(3)));
    await tester.pumpAndSettle();
    final double three = sheetHeight(tester);

    await tester.pumpWidget(
        host(controller, shown: null, previous: events(3)));
    await tester.pump();
    expect(sheetHeight(tester), three);
    final Visibility rows = tester.widget<Visibility>(find
        .descendant(
          of: find.byType(EventSheet),
          matching: find.byType(Visibility),
        )
        .first);
    expect(rows.visible, isFalse);

    // The day turned out empty: down to the bar alone.
    await tester.pumpWidget(host(controller, shown: const []));
    await tester.pumpAndSettle();
    expect(sheetHeight(tester), EventSheet.headerHeight + 1);
  });
}
