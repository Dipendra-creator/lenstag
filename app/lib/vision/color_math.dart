import 'dart:math' as math;

/// A colour in HSV: [h] 0-360, [s] and [v] 0-1. Same shape the server uses.
class Hsv {
  const Hsv(this.h, this.s, this.v);

  final double h;
  final double s;
  final double v;

  factory Hsv.fromRgb(int r, int g, int b) {
    final rf = r / 255, gf = g / 255, bf = b / 255;
    final maxC = math.max(rf, math.max(gf, bf));
    final minC = math.min(rf, math.min(gf, bf));
    final delta = maxC - minC;
    double h;
    if (delta == 0) {
      h = 0;
    } else if (maxC == rf) {
      h = 60 * (((gf - bf) / delta) % 6);
    } else if (maxC == gf) {
      h = 60 * (((bf - rf) / delta) + 2);
    } else {
      h = 60 * (((rf - gf) / delta) + 4);
    }
    if (h < 0) h += 360;
    final s = maxC == 0 ? 0.0 : delta / maxC;
    return Hsv(h % 360, s, maxC);
  }

  factory Hsv.fromJson(Map<String, dynamic> j) =>
      Hsv((j['h'] as num).toDouble(), (j['s'] as num).toDouble(), (j['v'] as num).toDouble());

  Map<String, dynamic> toJson() => {'h': h, 's': s, 'v': v};

  /// RGB for showing a swatch on screen.
  (int, int, int) toRgb() {
    final c = v * s;
    final x = c * (1 - (((h / 60) % 2) - 1).abs());
    final m = v - c;
    final (r, g, b) = switch (h ~/ 60) {
      0 => (c, x, 0.0),
      1 => (x, c, 0.0),
      2 => (0.0, c, x),
      3 => (0.0, x, c),
      4 => (x, 0.0, c),
      _ => (c, 0.0, x),
    };
    int to255(double f) => ((f + m) * 255).round().clamp(0, 255);
    return (to255(r), to255(g), to255(b));
  }

  @override
  String toString() => 'Hsv(${h.toStringAsFixed(0)}, ${s.toStringAsFixed(2)}, ${v.toStringAsFixed(2)})';
}

/// Shortest distance between two hues on the colour wheel, 0-180.
double hueDistance(double a, double b) {
  final d = (a - b).abs() % 360;
  return d > 180 ? 360 - d : d;
}

/// Averages colours properly for hue, which wraps around at 360.
Hsv averageHsv(Iterable<Hsv> samples) {
  var x = 0.0, y = 0.0, s = 0.0, v = 0.0;
  var n = 0;
  for (final c in samples) {
    final rad = c.h * math.pi / 180;
    // Weight by saturation so washed-out pixels count less towards the hue.
    x += math.cos(rad) * c.s;
    y += math.sin(rad) * c.s;
    s += c.s;
    v += c.v;
    n++;
  }
  if (n == 0) return const Hsv(0, 0, 0);
  var h = math.atan2(y, x) * 180 / math.pi;
  if (h < 0) h += 360;
  return Hsv(h, s / n, v / n);
}

/// A player the phone could be looking at.
class ColorCandidate {
  const ColorCandidate(this.id, this.color);
  final String id;
  final Hsv color;
}

class ColorMatch {
  const ColorMatch(this.id, this.score);
  final String id;

  /// 1 = the same colour, 0 = at the edge of what still counts.
  final double score;
}

/// Picks the candidate whose calibrated colour is closest to [sample].
/// Returns null when the sample is too grey or dark, or nothing is close enough.
ColorMatch? matchColor(
  Hsv sample,
  List<ColorCandidate> candidates, {
  double maxHueDistance = 28,
  double minSaturation = 0.2,
  double minValue = 0.15,
}) {
  if (sample.s < minSaturation || sample.v < minValue) return null;
  ColorMatch? best;
  for (final c in candidates) {
    final dh = hueDistance(sample.h, c.color.h);
    if (dh > maxHueDistance) continue;
    // Hue matters most; a big saturation gap (e.g. pink vs red) costs a bit too.
    final ds = (sample.s - c.color.s).abs();
    final score = (1 - dh / maxHueDistance) * (1 - 0.5 * ds);
    if (best == null || score > best.score) best = ColorMatch(c.id, score);
  }
  return best;
}
