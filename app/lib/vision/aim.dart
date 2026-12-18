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
    this.part = AimPart.none,
    this.targetColor,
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

  /// Head or chest, when a body is under the ring.
  final AimPart part;

  /// The colour of that person's chest, which says who they are. For a chest
  /// shot it is close to [centerColor]; for a headshot the ring is on their
  /// face, so the chest is sampled separately.
  final Hsv? targetColor;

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

/// Where on a body the ring is: nowhere, the chest or the head.
enum AimPart { none, body, head }

/// A square around the face, from whichever of the nose, eyes and ears the
/// pose model is sure of. It is square and centred on the face so it works
/// whichever way up the picture is.
class HeadBox {
  const HeadBox(this.cx, this.cy, this.half, this.likelihood);
  final double cx, cy, half;
  final double likelihood;

  bool contains(double x, double y) => (x - cx).abs() <= half && (y - cy).abs() <= half;

  /// 1 at the centre, 0 at the edge.
  double centeredness(double x, double y) {
    final d = math.max((x - cx).abs(), (y - cy).abs()) / half;
    return (1 - d).clamp(0.0, 1.0).toDouble();
  }
}

/// Builds the head box from face points. Needs the nose and at least two more
/// points the model is sure of. [torso] sets a minimum size, since a face far
/// away gives points that sit very close together.
HeadBox? headBox(List<BodyPoint> facePoints, {TorsoBox? torso, double minLikelihood = 0.5}) {
  final sure = [for (final p in facePoints) if (p.likelihood >= minLikelihood) p];
  if (sure.length < 3) return null;
  final cx = sure.map((p) => p.x).reduce((a, b) => a + b) / sure.length;
  final cy = sure.map((p) => p.y).reduce((a, b) => a + b) / sure.length;
  final spanX = sure.map((p) => p.x).reduce(math.max) - sure.map((p) => p.x).reduce(math.min);
  final spanY = sure.map((p) => p.y).reduce(math.max) - sure.map((p) => p.y).reduce(math.min);
  var half = math.max(spanX, spanY) * 0.85;
  if (torso != null) {
    // A head is roughly a third as wide as the shoulders-to-hips box is tall.
    half = math.max(half, math.max(torso.width, torso.height) * 0.16);
  }
  if (half <= 0) return null;
  var weakest = 1.0;
  for (final p in sure) {
    weakest = math.min(weakest, p.likelihood);
  }
  return HeadBox(cx, cy, half, weakest);
}

/// Which part of this body is under the ring at ([x], [y]), and how sure we
/// are. The head wins where the two boxes overlap.
({AimPart part, double confidence}) aimAt({TorsoBox? torso, HeadBox? head, required double x, required double y}) {
  if (head != null && head.contains(x, y)) {
    return (
      part: AimPart.head,
      confidence: (0.75 * head.likelihood + 0.25 * head.centeredness(x, y)).clamp(0.0, 1.0).toDouble(),
    );
  }
  if (torso != null && torso.contains(x, y)) {
    return (part: AimPart.body, confidence: poseConfidenceFor(torso, x, y));
  }
  return (part: AimPart.none, confidence: 0.0);
}

/// Turns a point in the upright picture (the one the pose model saw after
/// turning the frame by [rotation] degrees clockwise) back into a pixel of
/// the raw camera frame, which is [rawWidth] by [rawHeight].
(double, double) uprightToRaw(double u, double v, int rotation, int rawWidth, int rawHeight) => switch (rotation) {
      90 => (v, rawHeight - u),
      180 => (rawWidth - u, rawHeight - v),
      270 => (rawWidth - v, u),
      _ => (u, v),
    };

/// The rotation, in degrees clockwise, that makes a back-camera frame upright
/// for the way the phone is held: the sensor's own mounting angle, less the
/// phone's turn. Android needs this; iPhone frames use the sensor angle.
int backCameraRotation(int sensorOrientation, int deviceTurn) => (sensorOrientation - deviceTurn + 360) % 360;
