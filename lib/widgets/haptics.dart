import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// The one vibration Klhyeti makes: a short tick when something moves by
/// a step under the finger (a month crossed while scrolling, a page
/// swiped, a notch of the time wheel). Taps, buttons and the mouse stay
/// silent. Computers have nothing to vibrate.
///
/// On Android the tick goes to the phone's vibrator through Klhyeti's own
/// channel (tool/MainActivity.kt). Flutter's HapticFeedback asks for
/// "feedback constants" instead, which some phones quietly map to nothing.
/// On Android 13 and later the tick is marked as touch feedback, so the
/// phone's touch-vibration setting still turns it off.
void tick() {
  if (Platform.isAndroid) unawaited(_tick());
}

const MethodChannel _channel = MethodChannel('klhyeti/tick');

Future<void> _tick() async {
  try {
    await _channel.invokeMethod<void>('tick');
  } on MissingPluginException {
    // A build whose Android side lacks the channel: Flutter's own
    // feedback is better than nothing.
    await HapticFeedback.heavyImpact();
  } on PlatformException {
    // No vibrator, or not allowed to use it: nothing to feel.
  }
}
