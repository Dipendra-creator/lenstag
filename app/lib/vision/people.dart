import 'dart:math' as math;
import 'dart:typed_data';

import 'appearance.dart';
import 'color_math.dart';

/// Size of the tiny picture that comes with each person (see PeopleFinder.kt).
const thumbW = 48, thumbH = 96;

/// Where on a body the ring is: nowhere, the body or the head.
enum AimPart { none, body, head }

/// A box in the picture, as shares of its width and height (0 to 1).
class Box {
  const Box(this.left, this.top, this.right, this.bottom);
  final double left, top, right, bottom;

  double get width => right - left;
  double get height => bottom - top;
  double get cx => (left + right) / 2;
  double get cy => (top + bottom) / 2;

  bool contains(double x, double y) => x >= left && x <= right && y >= top && y <= bottom;

  double _shared(Box o) {
    final w = math.min(right, o.right) - math.max(left, o.left);
    final h = math.min(bottom, o.bottom) - math.max(top, o.top);
    return w <= 0 || h <= 0 ? 0 : w * h;
  }

  /// How much two boxes are the same: 0 to 1.
  double overlap(Box o) {
    final s = _shared(o);
    return s == 0 ? 0 : s / (width * height + o.width * o.height - s);
  }

  /// How much of the smaller box lies in the other: 0 to 1.
  double cover(Box o) {
    final least = math.min(width * height, o.width * o.height);
    return least <= 0 ? 0 : _shared(o) / least;
  }

  Box towards(Box o, double share) => Box(
    left + (o.left - left) * share,
    top + (o.top - top) * share,
    right + (o.right - right) * share,
    bottom + (o.bottom - bottom) * share,
  );

  Box moved(double dx, double dy) => Box(left + dx, top + dy, right + dx, bottom + dy);
}

/// One person in one camera picture: a box around them, and a tiny picture
/// ([thumbW] x [thumbH], RGBA) of the slightly larger [crop]. Its fourth
/// channel says how much each spot is body rather than wall, when [masked].
class SeenPerson {
  SeenPerson({
    required this.box,
    required this.crop,
    required this.score,
    required this.aspect,
    this.thumb,
    bool masked = false,
  }) {
    this.masked = masked && _maskFill() > 0.18;
  }

  final Box box;
  final Box crop;

  /// 0 to 1: how sure the finder is that this is a person.
  final double score;

  /// The picture's width over its height, to turn shares into real shapes.
  final double aspect;
  final Uint8List? thumb;

  /// Whether the body shape is known. A shape that covers almost nothing is
  /// a failed one, and then the box decides.
  late final bool masked;

  double _maskFill() {
    final t = thumb;
    if (t == null) return 0;
    var n = 0;
    for (var i = 3; i < t.length; i += 4) {
      if (t[i] >= 128) n++;
    }
    return n / (thumbW * thumbH);
  }

  /// The box's height over its width, as it looks on screen.
  double get _tall => box.height / math.max(1e-6, box.width * aspect);

  /// Head to toe in view, more or less. Otherwise the picture's edge or
  /// something in the way cuts them off, usually at the waist or knees.
  bool get _whole => _tall >= 1.9;

  /// The head's height as a share of the box's height: about a seventh of a
  /// whole body; more when only the upper body shows, where the shoulders'
  /// width tells how big the head is.
  double get headShare => _whole ? 0.15 : (0.5 / _tall).clamp(0.15, 0.45);

  /// Which part of this person the point ([x], [y]) of the picture is on.
  /// [slack] is how far outside the body still counts, as a share of the
  /// person's height, so a ring that touches them is a hit.
  AimPart partAt(double x, double y, {double slack = 0.04}) {
    if (!_onBody(x, y, slack)) return AimPart.none;
    final v = (y - box.top) / box.height;
    return v < headShare ? AimPart.head : AimPart.body;
  }

  bool _onBody(double x, double y, double slack) {
    final dy = box.height * slack, dx = dy / aspect;
    if (x < box.left - dx || x > box.right + dx || y < box.top - dy || y > box.bottom + dy) return false;
    if (!masked) {
      // No shape: a box narrowed where a body is narrow.
      final u = (x - box.cx).abs() / (box.width / 2);
      final v = (y - box.top) / box.height;
      return u <= (v < headShare ? 0.55 : 0.85);
    }
    final t = thumb!;
    final i0 = ((x - dx - crop.left) / crop.width * thumbW).floor(),
        i1 = ((x + dx - crop.left) / crop.width * thumbW).floor();
    final j0 = ((y - dy - crop.top) / crop.height * thumbH).floor(),
        j1 = ((y + dy - crop.top) / crop.height * thumbH).floor();
    for (var j = math.max(0, j0); j <= math.min(thumbH - 1, j1); j++) {
      for (var i = math.max(0, i0); i <= math.min(thumbW - 1, i1); i++) {
        if (t[(j * thumbW + i) * 4 + 3] >= 128) return true;
      }
    }
    return false;
  }

  Appearance? _looks;
  bool _looked = false;

  /// The colours of their hair, face, shirt and legs, read only from spots
  /// that are body. Null if too little of them shows.
  Appearance? get looks {
    if (_looked) return _looks;
    _looked = true;
    final t = thumb;
    if (t == null) return null;
    final parts = <String, List<Hsv>>{'hair': [], 'skin': [], 'shirt': [], 'legs': []};
    final head = headShare;
    for (var j = 0; j < thumbH; j++) {
      final v = (crop.top + (j + 0.5) / thumbH * crop.height - box.top) / box.height;
      final String part;
      if (v >= 0 && v < head * 0.45) {
        part = 'hair';
      } else if (v >= head * 0.45 && v < head * 0.95) {
        part = 'skin';
      } else if (v >= head * 1.35 && v < head * (_whole ? 3.1 : 2.6)) {
        part = 'shirt';
      } else if (v >= head * 3.9 && v < math.min(0.92, head * 6)) {
        part = 'legs';
      } else {
        continue;
      }
      final reach = part == 'hair' || part == 'skin' ? 0.28 : 0.6;
      for (var i = 0; i < thumbW; i++) {
        final u = (crop.left + (i + 0.5) / thumbW * crop.width - box.cx).abs() / (box.width / 2);
        final k = (j * thumbW + i) * 4;
        if (u > (masked ? reach + 0.2 : reach * 0.7) || (masked && t[k + 3] < 160)) continue;
        parts[part]!.add(Hsv.fromRgb(t[k], t[k + 1], t[k + 2]));
      }
    }
    final regions = <String, List<double>>{};
    for (final e in parts.entries) {
      final h = histogramOf(e.value, minSamples: 12);
      if (h != null) regions[e.key] = h;
    }
    if (parts['shirt']!.length >= 12) shirt = averageHsv(parts['shirt']!);
    return _looks = regions.containsKey('shirt') || regions.length >= 2 ? Appearance(regions) : null;
  }

  /// The average colour of their shirt, once [looks] has been read.
  Hsv? shirt;
}

/// Everyone found in one camera picture.
class PeopleFrame {
  const PeopleFrame({required this.takenAt, required this.people, required this.closeUp});

  /// When the camera took the picture; finding people takes a moment.
  final DateTime takenAt;
  final List<SeenPerson> people;

  /// Only the middle half of the picture was searched.
  final bool closeUp;

  factory PeopleFrame.fromNative(Map<Object?, Object?> m, {DateTime? now}) {
    final aspect = (m['w'] as int) / (m['h'] as int);
    Box box(Object? o) {
      final d = o as List;
      return Box(
        (d[0] as num).toDouble(),
        (d[1] as num).toDouble(),
        (d[2] as num).toDouble(),
        (d[3] as num).toDouble(),
      );
    }

    return PeopleFrame(
      takenAt: (now ?? DateTime.now()).subtract(Duration(milliseconds: m['ageMs'] as int? ?? 0)),
      closeUp: m['closeUp'] as bool? ?? false,
      people: [
        for (final p in (m['people'] as List).cast<Map<Object?, Object?>>())
          SeenPerson(
            box: box(p['box']),
            crop: box(p['crop']),
            score: (p['score'] as num).toDouble(),
            aspect: aspect,
            thumb: p['thumb'] as Uint8List?,
            masked: p['masked'] as bool? ?? false,
          ),
      ],
    );
  }
}
