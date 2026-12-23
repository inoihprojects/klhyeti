import 'package:flutter/material.dart';

/// Design tokens: raw hex values live here and nowhere else.
///
/// Since 1.2 the look is machined silver: one grey scale of a single,
/// barely cool hue, used the other way round for dark ("graphite"). Light
/// is lit from above, so [bgHi] at the top of the calendar shades down to
/// [bg]; text contrast is worked out against the worse end of that, so the
/// sheen can never make text harder to read.
@immutable
class KlhyetiColors extends ThemeExtension<KlhyetiColors> {
  /// The page. On the calendar the bottom of the sheen; elsewhere flat.
  final Color bg;

  /// The top of the calendar's sheen.
  final Color bgHi;

  /// A plate set on the page: the event sheet, dialogs, settings rows.
  final Color surface;

  /// Recessed: text-field fill, pressed rows, the conflict bar.
  final Color surfaceAlt;

  /// Grid rules and dividers. Structure only: never the only sign of a
  /// state, since it is deliberately faint.
  final Color line;

  /// Laid over the grid's days of other months: they sit in shadow, so
  /// where the month in focus begins and ends shows at a glance, and not
  /// only in the grey of their numbers. Those keep 3:1 or more on it.
  final Color outside;

  final Color ink;

  /// Secondary text: times, labels, subtitles. At least 4.5:1 everywhere.
  final Color ink2;

  /// Outlines of fields and switches, days of other months, disabled
  /// things. At least 3:1, which is enough for a shape but not for text
  /// that has to be read.
  final Color ink3;

  /// Sundays and holidays (enamel red).
  final Color vermilion;

  /// Saturdays (blued steel).
  final Color indigo;

  /// A problem to fix before saving: a calm red, softer and pinker than
  /// [vermilion], and always with words and a bar beside it, never alone.
  final Color error;

  /// The lit and the shadowed edge of a raised plate: drawn as a pair of
  /// lines where a plate meets the page, instead of a drop shadow.
  final Color bevelHi;
  final Color bevelLo;

  const KlhyetiColors({
    required this.bg,
    required this.bgHi,
    required this.surface,
    required this.surfaceAlt,
    required this.line,
    required this.outside,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.vermilion,
    required this.indigo,
    required this.error,
    required this.bevelHi,
    required this.bevelLo,
  });

  static const KlhyetiColors light = KlhyetiColors(
    bg: Color(0xFFD5D8DA),
    bgHi: Color(0xFFE3E5E7),
    surface: Color(0xFFEEF0F3),
    surfaceAlt: Color(0xFFC7C9CB),
    line: Color(0xFFAAACAF),
    outside: Color(0x1A000000),
    ink: Color(0xFF0E1011),
    ink2: Color(0xFF515355),
    ink3: Color(0xFF616365),
    vermilion: Color(0xFF983221),
    indigo: Color(0xFF2B568B),
    error: Color(0xFF843C3B),
    bevelHi: Color(0xFFF6F7F8),
    bevelLo: Color(0xFFA3A6A9),
  );

  static const KlhyetiColors dark = KlhyetiColors(
    bg: Color(0xFF181A1B),
    bgHi: Color(0xFF212325),
    surface: Color(0xFF2B2D2E),
    surfaceAlt: Color(0xFF0E1011),
    line: Color(0xFF3E4042),
    outside: Color(0x73000000),
    ink: Color(0xFFE7EAEC),
    ink2: Color(0xFFACAEB0),
    ink3: Color(0xFF8A8C8E),
    vermilion: Color(0xFFE87A65),
    indigo: Color(0xFF81AFDF),
    error: Color(0xFFDE9491),
    bevelHi: Color(0xFF45484B),
    bevelLo: Color(0xFF0B0C0D),
  );

  @override
  KlhyetiColors copyWith({
    Color? bg,
    Color? bgHi,
    Color? surface,
    Color? surfaceAlt,
    Color? line,
    Color? outside,
    Color? ink,
    Color? ink2,
    Color? ink3,
    Color? vermilion,
    Color? indigo,
    Color? error,
    Color? bevelHi,
    Color? bevelLo,
  }) {
    return KlhyetiColors(
      bg: bg ?? this.bg,
      bgHi: bgHi ?? this.bgHi,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      line: line ?? this.line,
      outside: outside ?? this.outside,
      ink: ink ?? this.ink,
      ink2: ink2 ?? this.ink2,
      ink3: ink3 ?? this.ink3,
      vermilion: vermilion ?? this.vermilion,
      indigo: indigo ?? this.indigo,
      error: error ?? this.error,
      bevelHi: bevelHi ?? this.bevelHi,
      bevelLo: bevelLo ?? this.bevelLo,
    );
  }

  @override
  KlhyetiColors lerp(ThemeExtension<KlhyetiColors>? other, double t) {
    if (other is! KlhyetiColors) return this;
    return KlhyetiColors(
      bg: Color.lerp(bg, other.bg, t)!,
      bgHi: Color.lerp(bgHi, other.bgHi, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      line: Color.lerp(line, other.line, t)!,
      outside: Color.lerp(outside, other.outside, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      ink2: Color.lerp(ink2, other.ink2, t)!,
      ink3: Color.lerp(ink3, other.ink3, t)!,
      vermilion: Color.lerp(vermilion, other.vermilion, t)!,
      indigo: Color.lerp(indigo, other.indigo, t)!,
      error: Color.lerp(error, other.error, t)!,
      bevelHi: Color.lerp(bevelHi, other.bevelHi, t)!,
      bevelLo: Color.lerp(bevelLo, other.bevelLo, t)!,
    );
  }
}

extension KlhyetiThemeX on BuildContext {
  KlhyetiColors get c => Theme.of(this).extension<KlhyetiColors>()!;
}

/// 4dp base unit.
abstract final class Insets {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

abstract final class Motion {
  static const Duration press = Duration(milliseconds: 90);
  static const Duration month = Duration(milliseconds: 160);

  /// Arrows, Today and the year view scrolling the continuous grid.
  static const Duration monthScroll = Duration(milliseconds: 300);

  /// One notch of the mouse wheel moving the continuous grid a week.
  static const Duration step = Duration(milliseconds: 120);

  /// The event sheet growing or shrinking to the selected day's events.
  static const Duration sheet = Duration(milliseconds: 180);
  static const Duration theme = Duration(milliseconds: 200);

  /// Moving to another screen, and back.
  static const Duration page = Duration(milliseconds: 200);
  static const Duration pageBack = Duration(milliseconds: 160);

  /// Honours the OS "reduce motion" setting: everything becomes instant.
  ///
  /// Depends on that one setting only. MediaQuery.of would make every
  /// caller (each day cell among them) rebuild whenever anything about the
  /// screen changes, which includes every frame of the keyboard sliding.
  static Duration of(BuildContext context, Duration duration) {
    return MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
  }
}

/// Digits that don't change width as the numbers change.
const List<FontFeature> tabularFigures = [FontFeature.tabularFigures()];

/// Bundled for numbers and the month heading only (assets/fonts, SIL Open
/// Font License, Basic Latin only), so dates look the same on every
/// platform. Everything else stays in the system font, which also covers
/// scripts this one doesn't.
const String numeralFamily = 'Archivo';

/// The style of a day number, a time or a month heading.
TextStyle numeralStyle({
  required double size,
  required Color color,
  FontWeight weight = FontWeight.w500,
}) {
  return TextStyle(
    fontFamily: numeralFamily,
    fontSize: size,
    fontWeight: weight,
    color: color,
    fontFeatures: tabularFigures,
  );
}
