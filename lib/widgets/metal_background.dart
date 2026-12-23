import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// The calendar's page: brushed metal, lit from above.
///
/// The light only: a gradient from [KlhyetiColors.bgHi] at the top to
/// [KlhyetiColors.bg] at the bottom, which stays where it is. A screen
/// puts a [BrushedGrain] around each part of itself, those that stay put
/// and the one that scrolls, so the grain moves with the dates.
///
/// Used behind the month and year views only. Places with more to read
/// (the event sheet, the editor, Settings) stay flat.
class MetalBackground extends StatelessWidget {
  final Widget child;

  const MetalBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c.bgHi, c.bg],
        ),
      ),
      child: child,
    );
  }
}

/// Fine horizontal streaks, like brushed aluminium, painted behind [child].
///
/// With [follow], the streaks scroll with that list, so they travel with
/// the weeks instead of the weeks sliding over still metal.
///
/// The grain is one tile, drawn in code once per theme ([_GrainTile]) and
/// repeated; painting it is a single rectangle however much of it shows,
/// so following a scroll costs almost nothing. One tile pixel is one
/// screen pixel, so the grain is equally fine on a phone and a monitor.
class BrushedGrain extends StatelessWidget {
  final ScrollController? follow;
  final Widget child;

  const BrushedGrain({super.key, this.follow, required this.child});

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return CustomPaint(
      painter: _GrainPainter(
        tile: _GrainTile.of(dark: dark),
        pixelRatio: MediaQuery.devicePixelRatioOf(context),
        follow: follow,
      ),
      child: child,
    );
  }
}

class _GrainPainter extends CustomPainter {
  final ui.Image tile;
  final double pixelRatio;
  final ScrollController? follow;

  _GrainPainter({required this.tile, required this.pixelRatio, this.follow})
      : super(repaint: follow);

  @override
  void paint(Canvas canvas, Size size) {
    final ScrollController? follow = this.follow;
    double scrolled = 0;
    if (follow != null && follow.hasClients) {
      scrolled = follow.positions.first.pixels;
    }
    // Only the part of the scroll within one tile matters, which keeps
    // the numbers small however far the list has gone.
    final double tileHeight = tile.height / pixelRatio;
    final double shift = -(scrolled % tileHeight);
    final Float64List matrix = Float64List.fromList(<double>[
      1 / pixelRatio, 0, 0, 0, //
      0, 1 / pixelRatio, 0, 0, //
      0, 0, 1, 0, //
      0, shift, 0, 1, //
    ]);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ImageShader(
          tile,
          TileMode.repeated,
          TileMode.repeated,
          matrix,
        ),
    );
  }

  @override
  bool shouldRepaint(_GrainPainter old) =>
      old.tile != tile ||
      old.pixelRatio != pixelRatio ||
      old.follow != follow;
}

/// The grain tile: 1024 × 1024 pixels of streaks, white and black at low
/// opacity, made from a fixed seed so it is the same on every run.
///
/// How strong each may be is set by what text on the page can afford. In
/// light mode the dark streaks are kept faint, so the darkest point of the
/// page still gives 4.5:1 to the secondary grey; the light ones are free.
/// In dark mode it is the other way round, for the red of Sundays.
abstract final class _GrainTile {
  static const int _size = 1024;
  static const int _seed = 1202;

  static final Map<bool, ui.Image> _made = <bool, ui.Image>{};

  static ui.Image of({required bool dark}) =>
      _made.putIfAbsent(dark, () => _draw(dark));

  static ui.Image _draw(bool dark) {
    final double lightMax = dark ? 0.03 : 0.26;
    final double darkMax = dark ? 0.25 : 0.045;
    final rng = math.Random(_seed);
    double gauss() {
      // Box–Muller: a normally distributed value from two uniform ones.
      final double u = 1 - rng.nextDouble();
      final double v = rng.nextDouble();
      return math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * v);
    }

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint();

    void streak(int y, double x, double length, double value) {
      final double strength = math.min(1.0, value.abs() / 2);
      if (strength == 0) return;
      paint.color = value > 0
          ? Color.fromRGBO(255, 255, 255, strength * lightMax)
          : Color.fromRGBO(0, 0, 0, strength * darkMax);
      // Wraps at the right edge, so the tile repeats without a seam.
      final double end = math.min(_size.toDouble(), x + length);
      canvas.drawRect(Rect.fromLTRB(x, y.toDouble(), end, y + 1.0), paint);
      if (x + length > _size) {
        canvas.drawRect(
          Rect.fromLTRB(0, y.toDouble(), x + length - _size, y + 1.0),
          paint,
        );
      }
    }

    final rows = List<double>.generate(_size, (_) => gauss());
    for (int y = 0; y < _size; y++) {
      // Each row one streak, a little like the next, so some have width.
      final double row =
          (rows[y] * 2 + rows[(y + 1) % _size]) / math.sqrt(5) * 0.75;
      streak(y, 0, _size.toDouble(), row);
      // A few longer runs along it, brighter or darker than the rest.
      for (int k = 0; k < 3; k++) {
        final double x = rng.nextDouble() * _size;
        final double length = 40 + rng.nextDouble() * 220;
        streak(y, x, length, gauss() * 0.45);
      }
    }

    final picture = recorder.endRecording();
    final image = picture.toImageSync(_size, _size);
    picture.dispose();
    return image;
  }
}
