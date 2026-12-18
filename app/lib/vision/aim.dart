import 'dart:math' as math;

import 'color_math.dart';

/// One body point from the pose model, in image pixels.
class BodyPoint {
  const BodyPoint(this.x, this.y, this.likelihood);
  final double x;
  final double y;
  final double likelihood;
}

/// The chest area: the box around both shoulders and both hips.
class TorsoBox {
  const TorsoBox(this.left, this.top, this.right, this.bottom, this.likelihood);
  final double left, top, right, bottom;

  /// The weakest of the four points' likelihoods.
  final double likelihood;

  bool contains(double x, double y) => x >= left && x <= right && y >= top && y <= bottom;

  double get width => right - left;
  double get height => bottom - top;

  /// 1 at the centre of the box, falling to 0 at its edge.
  double centeredness(double x, double y) {
    final cx = (left + right) / 2, cy = (top + bottom) / 2;
    final dx = width == 0 ? 1.0 : ((x - cx).abs() / (width / 2));
    final dy = height == 0 ? 1.0 : ((y - cy).abs() / (height / 2));
    return (1 - math.max(dx, dy)).clamp(0.0, 1.0).toDouble();
  }
}

/// Builds the chest box from shoulders and hips, grown by [grow] on each side
/// so a slightly loose aim still counts. Null if any point is too uncertain.
TorsoBox? torsoBox(
  List<BodyPoint> shouldersAndHips, {
  double minLikelihood = 0.5,
  double grow = 0.15,
}) {
  if (shouldersAndHips.length != 4) return null;
  var weakest = 1.0;
  for (final p in shouldersAndHips) {
    weakest = math.min(weakest, p.likelihood);
  }
  if (weakest < minLikelihood) return null;
  final xs = shouldersAndHips.map((p) => p.x);
  final ys = shouldersAndHips.map((p) => p.y);
  var left = xs.reduce(math.min), right = xs.reduce(math.max);
  var top = ys.reduce(math.min), bottom = ys.reduce(math.max);
  final w = right - left, h = bottom - top;
  // A person seen side-on has a thin torso; give it a minimum width.
  final padX = math.max(w * grow, h * 0.15);
  final padY = h * grow;
  left -= padX;
  right += padX;
  top -= padY;
  bottom += padY;
  return TorsoBox(left, top, right, bottom, weakest);
}

/// What the phone sees under the centre ring right now.
class AimReading {
  const AimReading({
    required this.at,
    required this.bodyOnReticle,
    required this.poseConfidence,
    required this.centerColor,
  });

  static final none = AimReading(
    at: DateTime.fromMillisecondsSinceEpoch(0),
    bodyOnReticle: false,
    poseConfidence: 0,
    centerColor: null,
  );

  final DateTime at;
  final bool bodyOnReticle;

  /// 0-1: how sure the pose model is and how central the aim is.
  final double poseConfidence;

  /// Average colour of the small patch under the ring (h, s, v).
  final Hsv? centerColor;

  bool isFresh([Duration maxAge = const Duration(milliseconds: 350)]) =>
      DateTime.now().difference(at) <= maxAge;
}

/// Combines how sure the body detection is with how well the colour matched.
double hitConfidence({required double pose, required double color}) =>
    (0.5 * pose + 0.5 * color).clamp(0.0, 1.0);

/// Pose confidence for a reticle at ([x], [y]) over [box]: mostly the model's
/// certainty, with a little credit for aiming near the middle of the chest.
double poseConfidenceFor(TorsoBox box, double x, double y) =>
    (0.75 * box.likelihood + 0.25 * box.centeredness(x, y)).clamp(0.0, 1.0);
