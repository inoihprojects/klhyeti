// One set of gestures moves through time on every screen: a swipe of a
// finger or touchpad turns a page, the wheel turns one page per notch,
// and a mouse click that wanders a pixel or two is still a click. (On
// Windows a date once couldn't be picked unless the mouse kept perfectly
// still.)

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klhyeti/widgets/paging.dart';

const Key page = Key('page');

PointerScrollEvent scroll(double dy) =>
    PointerScrollEvent(scrollDelta: Offset(0, dy));

Widget turner(List<int> turns, {List<int>? taps, bool reversed = false}) {
  return MaterialApp(
    home: PageTurner(
      onTurn: turns.add,
      reversed: reversed,
      holdVertical: true,
      child: GestureDetector(
        key: page,
        behavior: HitTestBehavior.opaque,
        onTap: () => taps?.add(1),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

void main() {
  test('a wheel notch is one step, however far the system scrolls it', () {
    final steps = WheelSteps();
    expect(steps.add(scroll(100)), 1);
    expect(steps.add(scroll(300)), 1);
    expect(steps.add(scroll(-100)), -1);
    expect(steps.add(scroll(-53)), -1);
  });

  test('small movements add up to a step, and turning back starts again',
      () {
    final steps = WheelSteps(smoothStep: 50);
    expect([for (int i = 0; i < 4; i++) steps.add(scroll(10))], [0, 0, 0, 0]);
    expect(steps.add(scroll(10)), 1);
    expect(steps.add(scroll(10)), 0);
    expect(steps.add(scroll(-10)), 0);
    expect([for (int i = 0; i < 3; i++) steps.add(scroll(-10))], [0, 0, 0]);
    expect(steps.add(scroll(-10)), -1);
  });

  testWidgets('a swipe turns the page; a mouse never does, and its click '
      'counts even when it moves a little', (tester) async {
    final turns = <int>[];
    final taps = <int>[];
    await tester.pumpWidget(turner(turns, taps: taps));
    final Offset centre = tester.getCenter(find.byKey(page));

    await tester.fling(find.byKey(page), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(turns, [1], reason: 'swiping left goes forward');

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: centre);
    addTearDown(mouse.removePointer);

    // Pressed, moved three pixels, let go: a click.
    await mouse.down(centre);
    await mouse.moveBy(const Offset(3, 0));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(taps, [1]);

    // A long mouse drag turns nothing either.
    await mouse.down(centre);
    await mouse.moveBy(const Offset(-300, 0));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(turns, [1]);
  });

  testWidgets('a wheel notch turns one page, the other way when reversed',
      (tester) async {
    final turns = <int>[];
    await tester.pumpWidget(turner(turns));
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
        pointer.addPointer(location: tester.getCenter(find.byKey(page))));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
    expect(turns, [1, -1]);

    final reversed = <int>[];
    await tester.pumpWidget(turner(reversed, reversed: true));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
    expect(reversed, [-1]);
  });
}
