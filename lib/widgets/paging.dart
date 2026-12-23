/// Moving through time with a swipe or the mouse wheel, shared by the
/// month view (paged or continuous) and the year view, so that each
/// gesture means the same thing on every screen.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'haptics.dart';

/// Pointers whose drag can turn a page or scroll the weeks: a finger, a
/// pen and a touchpad. Never a mouse: a click that wanders a pixel or two
/// while the button is down would count as a drag and be lost (Flutter
/// lets a mouse drag begin after a single pixel), and a mouse has its
/// wheel for moving through time. Lists already leave the mouse out by
/// default; this says the same for Klhyeti's own swipes.
const Set<PointerDeviceKind> swipeDevices = {
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
  PointerDeviceKind.trackpad,
  PointerDeviceKind.unknown,
};

/// Turns mouse-wheel scrolling into whole steps (a month, a year, a
/// week), whatever the wheel.
///
/// A wheel that clicks sends one large movement per notch: each is one
/// step, however large, since systems differ in how far a notch scrolls
/// (100 pixels on Windows by default). A free-spinning or high-resolution
/// wheel sends many small movements instead: those add up, and every
/// [smoothStep] of them is one step.
class WheelSteps {
  WheelSteps({this.smoothStep = 50});

  /// How much small-movement scrolling makes one step, in logical pixels.
  final double smoothStep;

  /// A single movement at least this large is taken to be one notch.
  static const double notch = 20;

  double _carry = 0;

  /// The step [event] makes: 1 for down (later), -1 for up (earlier), or
  /// 0 while small movements are still adding up.
  int add(PointerScrollEvent event) {
    final double dy = event.scrollDelta.dy;
    if (dy.abs() >= notch) {
      _carry = 0;
      return dy > 0 ? 1 : -1;
    }
    // Turning back starts the count again.
    if (_carry != 0 && (dy > 0) != (_carry > 0)) _carry = 0;
    _carry += dy;
    if (_carry.abs() < smoothStep) return 0;
    final int step = _carry > 0 ? 1 : -1;
    _carry -= step * smoothStep;
    return step;
  }
}

/// Turns pages one at a time: a sideways swipe of a finger, pen or
/// touchpad, or a notch of the mouse wheel, down for the next page.
/// [onTurn] gets 1 for the next page and -1 for the previous one, both
/// the other way round when [reversed].
///
/// A swipe also gives a [tick]. The wheel doesn't: it is turned on a
/// computer, which has nothing to vibrate.
///
/// The wheel goes first to a list inside that can still scroll its way
/// (the year view's months, when they don't all fit): Flutter hands a
/// wheel event to the first taker, innermost first, and a list only takes
/// one it can use. So only a wheel the list can't use turns the page.
///
/// With [holdVertical], an up-and-down drag over the pages is taken and
/// ignored; without it, a thumb swiping up that drifted sideways a little
/// would turn the page. Leave it off when the pages scroll up and down
/// themselves, or they couldn't.
class PageTurner extends StatefulWidget {
  final ValueChanged<int> onTurn;
  final bool reversed;
  final bool holdVertical;
  final Widget child;

  const PageTurner({
    super.key,
    required this.onTurn,
    this.reversed = false,
    this.holdVertical = false,
    required this.child,
  });

  @override
  State<PageTurner> createState() => _PageTurnerState();
}

class _PageTurnerState extends State<PageTurner> {
  final WheelSteps _wheel = WheelSteps();

  int get _sign => widget.reversed ? -1 : 1;

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final int step = _wheel.add(event as PointerScrollEvent);
      if (step != 0) widget.onTurn(step * _sign);
    });
  }

  void _onSwipeEnd(DragEndDetails details) {
    final double vx = details.primaryVelocity ?? 0;
    final double vy = details.velocity.pixelsPerSecond.dy;
    if (vx.abs() < 200 || vx.abs() < vy.abs()) return;
    tick();
    widget.onTurn((vx < 0 ? 1 : -1) * _sign);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: _onPointerSignal,
      child: GestureDetector(
        supportedDevices: swipeDevices,
        onHorizontalDragEnd: _onSwipeEnd,
        onVerticalDragUpdate: widget.holdVertical ? (_) {} : null,
        child: widget.child,
      ),
    );
  }
}

/// Cross-fades from one page to the next, sliding a little the way the
/// pages travel: going forward, the new page comes from the right and the
/// old one leaves to the left.
///
/// [child] must carry a key of its own page (a ValueKey of its month or
/// year, say): that is how the new page is told from the old one.
class PageSwitcher extends StatelessWidget {
  /// 1 when moving forward (later), -1 when moving back.
  final int direction;
  final Widget child;

  const PageSwitcher({super.key, required this.direction, required this.child});

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.month),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeOutCubic,
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [...previous, if (current != null) current],
      ),
      transitionBuilder: (page, animation) {
        final bool incoming = page.key == child.key;
        final double dx = (incoming ? 1 : -1) * direction * 0.03;
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(begin: Offset(dx, 0), end: Offset.zero)
                .animate(animation),
            child: page,
          ),
        );
      },
      child: child,
    );
  }
}
