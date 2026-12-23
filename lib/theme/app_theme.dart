import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import 'tokens.dart';

/// Builds the app theme from the tokens in [KlhyetiColors].
///
/// Deliberately plain: no elevation tints, no ripples, no rounded corners.
/// Structure comes from rules and outlines; a state (on, focused, chosen,
/// wrong) is always an outline, a thicker line or a solid block, never a
/// faint change of fill.
ThemeData buildKlhyetiTheme(Brightness brightness) {
  final KlhyetiColors c = brightness == Brightness.dark
      ? KlhyetiColors.dark
      : KlhyetiColors.light;

  final ColorScheme scheme = ColorScheme(
    brightness: brightness,
    primary: c.ink,
    onPrimary: c.bg,
    secondary: c.ink2,
    onSecondary: c.bg,
    // A calm red of its own, not Sunday's: see KlhyetiColors.error.
    error: c.error,
    onError: c.bg,
    surface: c.surface,
    onSurface: c.ink,
    outline: c.ink3,
    outlineVariant: c.line,
  );

  // The platform's own typeface: Roboto on Android, Segoe UI on Windows,
  // whatever Fontconfig picks on Linux. (Before 1.2 every platform asked
  // for Roboto.)
  final TextTheme text = Typography.material2021(
    platform: defaultTargetPlatform,
  ).black.apply(bodyColor: c.ink, displayColor: c.ink);

  const OutlinedBorder square = RoundedRectangleBorder();
  OutlineInputBorder box(Color colour, double width) => OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: colour, width: width),
      );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    extensions: <ThemeExtension<dynamic>>[c],
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.bg,
    dividerColor: c.line,
    splashFactory: NoSplash.splashFactory,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: QuickPageTransitionsBuilder(),
        TargetPlatform.linux: QuickPageTransitionsBuilder(),
        TargetPlatform.windows: QuickPageTransitionsBuilder(),
      },
    ),
    highlightColor: Colors.transparent,
    hoverColor: c.surfaceAlt.withValues(alpha: 0.6),
    textTheme: text,
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: c.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: c.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    iconTheme: IconThemeData(color: c.ink2, size: 22),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(shape: square),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.ink,
      contentTextStyle: TextStyle(color: c.bg, fontSize: 14),
      behavior: SnackBarBehavior.floating,
      shape: square,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(side: BorderSide(color: c.ink3)),
    ),
    // Off: an outlined, recessed track with a grey thumb, both at 3:1 or
    // more, so an off switch is plainly there. On: a solid ink track.
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.bg : c.ink3,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? c.ink : c.surfaceAlt,
      ),
      // No outline once on: an outline around the ink track drew a
      // bracket-like edge on Windows.
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.transparent
            : c.ink3,
      ),
      trackOutlineWidth: const WidgetStatePropertyAll<double>(2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.ink,
        foregroundColor: c.bg,
        minimumSize: const Size(0, 48),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        shape: square,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.ink,
        side: BorderSide(color: c.ink, width: 1.5),
        minimumSize: const Size(0, 48),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        shape: square,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.ink,
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        shape: square,
      ),
    ),
    // Fields are recessed boxes with a visible outline; focus thickens it,
    // and a problem turns it red.
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surfaceAlt,
      floatingLabelBehavior: FloatingLabelBehavior.never,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: Insets.md,
        vertical: 14,
      ),
      border: box(c.ink3, 1),
      enabledBorder: box(c.ink3, 1),
      focusedBorder: box(c.ink, 2),
      errorBorder: box(c.error, 2),
      focusedErrorBorder: box(c.error, 3),
      hintStyle: TextStyle(color: c.ink2),
      errorStyle: TextStyle(
        color: c.error,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
    // Flutter's own date picker, made to match: square, today framed,
    // the chosen day a solid block.
    datePickerTheme: DatePickerThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(side: BorderSide(color: c.ink3)),
      dayShape: const WidgetStatePropertyAll<OutlinedBorder>(square),
      todayBorder: BorderSide(color: c.ink, width: 2),
    ),
  );
}

/// Moving between screens, in the app's own timing ([Motion.page]) on
/// every platform; Flutter's own Android transition takes 450 ms. With
/// reduced motion, screens simply switch.
///
/// Coming in, a screen covers the one below with plain paper at once and
/// its content fades in, rising slightly, on that paper. A screen that
/// faded in whole would let the one below show through it, which reads
/// as a flash. Going back, the paper fades out too, uncovering the screen
/// below smoothly.
class QuickPageTransitionsBuilder extends PageTransitionsBuilder {
  const QuickPageTransitionsBuilder();

  @override
  Duration get transitionDuration => Motion.page;

  @override
  Duration get reverseTransitionDuration => Motion.pageBack;

  static final Animatable<double> _curve =
      CurveTween(curve: Curves.easeOutCubic);
  static final Animatable<Offset> _rise =
      Tween<Offset>(begin: const Offset(0, 0.02), end: Offset.zero)
          .chain(CurveTween(curve: Curves.easeOutCubic));

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final Color paper = Theme.of(context).scaffoldBackgroundColor;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, content) => ColoredBox(
        color: animation.status == AnimationStatus.reverse
            ? paper.withValues(alpha: animation.value)
            : paper,
        child: content,
      ),
      child: FadeTransition(
        opacity: animation.drive(_curve),
        child: SlideTransition(position: animation.drive(_rise), child: child),
      ),
    );
  }
}
