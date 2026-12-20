import 'dart:math' as math;

import 'aim.dart';
import 'color_math.dart';

/// How a player looks: the colours of their hair, face, shirt, arms and legs,
/// each as a small histogram. It tells apart two people in the same shirt
/// (different hair, skin or trousers), and works with white or black clothes,
/// which a single colour can't.
///
/// It is only colour counts, not a photo: no picture can be rebuilt from it.
/// It lives in memory on the game phones for one game and is never saved or
/// sent to the online server.
class Appearance {
  const Appearance(this.regions);

  /// Region name to histogram ([appearanceBins] numbers that add up to 1).
  final Map<String, List<double>> regions;

  bool get isEmpty => regions.isEmpty;

  static Appearance? fromJson(Object? j) {
    if (j is! Map) return null;
    final out = <String, List<double>>{};
    for (final e in j.entries) {
      final name = e.key;
      final v = e.value;
      if (name is! String || !appearanceRegions.containsKey(name) || v is! List || v.length != appearanceBins) {
        return null;
      }
      final h = <double>[];
      for (final x in v) {
        if (x is! num || !x.isFinite || x < 0 || x > 1) return null;
        h.add(x.toDouble());
      }
      out[name] = h;
    }
    return out.isEmpty ? null : Appearance(out);
  }

  Map<String, dynamic> toJson() => {
    for (final e in regions.entries) e.key: [for (final x in e.value) double.parse(x.toStringAsFixed(3))],
  };
}

/// Regions and how much each counts when comparing two people.
const appearanceRegions = {'shirt': 0.40, 'hair': 0.25, 'legs': 0.25, 'skin': 0.15, 'arms': 0.15};

/// 12 hue slices for coloured pixels, then 4 brightness levels for grey ones
/// (black, dark grey, light grey, white).
const appearanceBins = 16;

int appearanceBin(Hsv c) {
  if (c.s >= 0.25 && c.v >= 0.2) return (c.h / 30).floor().clamp(0, 11);
  if (c.v < 0.2) return 12;
  if (c.v < 0.45) return 13;
  if (c.v < 0.7) return 14;
  return 15;
}

/// A histogram from colour samples, or null if there are too few.
List<double>? histogramOf(Iterable<Hsv> samples, {int minSamples = 6}) {
  final h = List<double>.filled(appearanceBins, 0);
  var n = 0;
  for (final c in samples) {
    // Spread over the neighbour slice too, so a hue on a slice edge still
    // matches the same shirt seen in slightly different light.
    final b = appearanceBin(c);
    if (b < 12) {
      final pos = c.h / 30 - b; // 0..1 inside the slice
      final other = pos < 0.5 ? (b + 11) % 12 : (b + 1) % 12;
      final share = (pos - 0.5).abs(); // 0 at the middle, 0.5 at an edge
      h[b] += 1 - share;
      h[other] += share;
    } else {
      h[b] += 1;
    }
    n++;
  }
  if (n < minSamples) return null;
  return [for (final x in h) x / n];
}

/// 1 for the same histogram, 0 for nothing in common.
double histogramSimilarity(List<double> a, List<double> b) {
  var s = 0.0;
  for (var i = 0; i < appearanceBins; i++) {
    s += math.min(a[i], b[i]);
  }
  return s.clamp(0.0, 1.0);
}

/// How alike two appearances are, 0-1, over the regions both have. Null when
/// they share too little to compare (no shirt and fewer than two regions).
double? appearanceSimilarity(Appearance a, Appearance b) {
  var sum = 0.0, weight = 0.0;
  var shared = 0;
  var shirt = false;
  for (final e in appearanceRegions.entries) {
    final x = a.regions[e.key], y = b.regions[e.key];
    if (x == null || y == null) continue;
    sum += e.value * histogramSimilarity(x, y);
    weight += e.value;
    shared++;
    if (e.key == 'shirt') shirt = true;
  }
  if (shared == 0 || (!shirt && shared < 2)) return null;
  return sum / weight;
}

/// Averages several readings of the same person, region by region.
Appearance averageAppearance(List<Appearance> readings) {
  final sums = <String, List<double>>{};
  final counts = <String, int>{};
  for (final r in readings) {
    for (final e in r.regions.entries) {
      final s = sums.putIfAbsent(e.key, () => List<double>.filled(appearanceBins, 0));
      for (var i = 0; i < appearanceBins; i++) {
        s[i] += e.value[i];
      }
      counts[e.key] = (counts[e.key] ?? 0) + 1;
    }
  }
  return Appearance({
    for (final e in sums.entries)
      // Keep a region only if it showed up in at least a third of the readings.
      if (counts[e.key]! * 3 >= readings.length) e.key: [for (final x in e.value) x / counts[e.key]!],
  });
}

/// A box in the upright picture, for sampling a region.
class RegionBox {
  const RegionBox(this.left, this.top, this.right, this.bottom);
  final double left, top, right, bottom;
  double get width => right - left;
  double get height => bottom - top;
}

/// Where each region is on a body, from the pose points (by name: nose,
/// leftEye, rightEye, leftShoulder, rightShoulder, leftElbow, rightElbow,
/// leftHip, rightHip, leftKnee, rightKnee), in upright-picture pixels.
/// Points the model isn't sure of are left out. Works for a selfie that shows
/// only the head and shoulders, and for a whole body seen from afar.
Map<String, List<RegionBox>> appearanceBoxes(Map<String, BodyPoint> pts, {double minLikelihood = 0.5}) {
  BodyPoint? p(String n) {
    final x = pts[n];
    return x != null && x.likelihood >= minLikelihood ? x : null;
  }

  final out = <String, List<RegionBox>>{};
  final ls = p('leftShoulder'), rs = p('rightShoulder');
  if (ls == null || rs == null) return out;
  final shoulderW = (ls.x - rs.x).abs();
  final shoulderY = (ls.y + rs.y) / 2;
  if (shoulderW < 8) return out;

  // Shirt: between the shoulders and hips, or, with no hips in view (a
  // selfie), a band just below the shoulders.
  final lh = p('leftHip'), rh = p('rightHip');
  final left = math.min(ls.x, rs.x), right = math.max(ls.x, rs.x);
  if (lh != null && rh != null) {
    final hipY = (lh.y + rh.y) / 2;
    final h = hipY - shoulderY;
    if (h > 0) {
      out['shirt'] = [
        RegionBox(left + shoulderW * 0.2, shoulderY + h * 0.15, right - shoulderW * 0.2, hipY - h * 0.15),
      ];
    }
  } else {
    out['shirt'] = [
      RegionBox(
        left + shoulderW * 0.2,
        shoulderY + shoulderW * 0.15,
        right - shoulderW * 0.2,
        shoulderY + shoulderW * 0.6,
      ),
    ];
  }

  // Face skin and hair, from the nose and eyes.
  final nose = p('nose'), le = p('leftEye'), re = p('rightEye');
  if (nose != null && le != null && re != null) {
    final eyeW = math.max((le.x - re.x).abs(), shoulderW * 0.12);
    final eyeY = (le.y + re.y) / 2;
    final faceX = (le.x + re.x + nose.x) / 3;
    // Cheeks and nose, between the eyes and a little below the nose.
    out['skin'] = [RegionBox(faceX - eyeW * 0.6, eyeY + eyeW * 0.25, faceX + eyeW * 0.6, nose.y + eyeW * 0.35)];
    // Hair: above the forehead.
    out['hair'] = [RegionBox(faceX - eyeW * 0.8, eyeY - eyeW * 1.9, faceX + eyeW * 0.8, eyeY - eyeW * 1.15)];
  }

  // Upper arms: around the middle of shoulder to elbow.
  final arms = <RegionBox>[];
  for (final (s, e) in [(ls, p('leftElbow')), (rs, p('rightElbow'))]) {
    if (e == null) continue;
    final cx = (s.x + e.x) / 2, cy = (s.y + e.y) / 2;
    final r = shoulderW * 0.1;
    arms.add(RegionBox(cx - r, cy - r, cx + r, cy + r));
  }
  if (arms.isNotEmpty) out['arms'] = arms;

  // Thighs: around the middle of hip to knee.
  final legs = <RegionBox>[];
  for (final (h, k) in [(lh, p('leftKnee')), (rh, p('rightKnee'))]) {
    if (h == null || k == null) continue;
    final cx = (h.x + k.x) / 2, cy = (h.y + k.y) / 2;
    final r = shoulderW * 0.12;
    legs.add(RegionBox(cx - r, cy - r, cx + r, cy + r));
  }
  if (legs.isNotEmpty) out['legs'] = legs;
  return out;
}

/// Reads an appearance: for each region box, samples a grid of points with
/// [sample] (which returns the colour at an upright-picture point, or null
/// off the picture) and builds the region's histogram.
Appearance readAppearance(
  Map<String, List<RegionBox>> boxes,
  Hsv? Function(double x, double y) sample, {
  int grid = 5,
}) {
  final out = <String, List<double>>{};
  for (final e in boxes.entries) {
    final samples = <Hsv>[];
    for (final b in e.value) {
      if (b.width <= 0 || b.height <= 0) continue;
      for (var i = 0; i < grid; i++) {
        for (var j = 0; j < grid; j++) {
          final c = sample(b.left + b.width * (i + 0.5) / grid, b.top + b.height * (j + 0.5) / grid);
          if (c != null) samples.add(c);
        }
      }
    }
    final h = histogramOf(samples, minSamples: grid * grid ~/ 2);
    if (h != null) out[e.key] = h;
  }
  return Appearance(out);
}

/// A player to compare against when deciding who was hit.
class IdentityCandidate {
  const IdentityCandidate(this.id, {this.color, this.appearance});
  final String id;
  final Hsv? color;
  final Appearance? appearance;
}

class IdentityMatch {
  const IdentityMatch(this.id, this.score, {this.byAppearance = false});
  final String id;

  /// True when the appearance, not only the colour, decided it.
  final bool byAppearance;

  /// 0-1, how sure we are it is this player.
  final double score;
}

/// Who the person under the ring is. Uses their appearance where both sides
/// have one, and the chest colour on top of that where the colour is bright
/// enough to mean something. Returns null when nobody fits well enough, or
/// when two players fit almost equally well (better no hit than the wrong
/// person hit). With colours alone (online games) it keeps the old rule: the
/// closest colour within range wins.
IdentityMatch? identify({
  Hsv? chestColor,
  Appearance? seen,
  required List<IdentityCandidate> candidates,
  double minScore = 0.55,
  double minMargin = 0.06,
}) {
  final scored = <IdentityMatch>[];
  for (final c in candidates) {
    double? colour;
    if (chestColor != null && c.color != null && c.color!.s >= 0.25 && c.color!.v >= 0.2) {
      final m = matchColor(chestColor, [ColorCandidate(c.id, c.color!)]);
      colour = m?.score ?? 0;
    }
    final looks = seen != null && c.appearance != null ? appearanceSimilarity(seen, c.appearance!) : null;
    if (looks != null && colour != null) {
      scored.add(IdentityMatch(c.id, 0.65 * looks + 0.35 * colour, byAppearance: true));
    } else if (looks != null) {
      scored.add(IdentityMatch(c.id, looks, byAppearance: true));
    } else if (colour != null && colour > 0) {
      scored.add(IdentityMatch(c.id, colour));
    }
  }
  if (scored.isEmpty) return null;
  scored.sort((a, b) => b.score.compareTo(a.score));
  final best = scored.first;
  if (!best.byAppearance) return best;
  if (best.score < minScore) return null;
  if (scored.length > 1 && best.score - scored[1].score < minMargin) return null;
  return best;
}
