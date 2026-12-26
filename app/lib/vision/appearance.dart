import 'dart:math' as math;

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
/// ("arms" comes only from phones with LensTag 0.7 or older.)
const appearanceRegions = {'shirt': 0.40, 'hair': 0.25, 'legs': 0.25, 'skin': 0.15, 'arms': 0.15};

/// 12 hue slices for coloured pixels, then 4 brightness levels for grey ones
/// (black, dark grey, light grey, white).
const appearanceBins = 16;

/// A histogram from colour samples, or null if there are too few.
///
/// Every sample is shared between the bins nearest to it, so a shirt that is
/// a little brighter, duller or yellower in other light still lands in mostly
/// the same bins, rather than jumping from one to the next.
List<double>? histogramOf(Iterable<Hsv> samples, {int minSamples = 6}) {
  final h = List<double>.filled(appearanceBins, 0);
  var n = 0;
  for (final c in samples) {
    // How much it counts as a colour rather than a grey.
    final colour = ((c.s - 0.12) / 0.22).clamp(0.0, 1.0) * ((c.v - 0.08) / 0.17).clamp(0.0, 1.0);
    if (colour > 0) {
      final pos = c.h / 30 - 0.5; // slice middles are whole numbers
      final low = pos.floor();
      final share = pos - low;
      h[(low + 12) % 12] += colour * (1 - share);
      h[(low + 13) % 12] += colour * share;
    }
    if (colour < 1) {
      // Black at 0.1, dark grey at 0.32, light grey at 0.58, white from 0.82.
      const middles = [0.10, 0.32, 0.58, 0.82];
      final grey = 1 - colour;
      var i = 0;
      while (i < 3 && c.v > middles[i + 1]) {
        i++;
      }
      final share = i == 3 ? 0.0 : ((c.v - middles[i]) / (middles[i + 1] - middles[i])).clamp(0.0, 1.0);
      h[12 + i] += grey * (1 - share);
      if (i < 3) h[13 + i] += grey * share;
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
