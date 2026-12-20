import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'aim.dart';
import 'appearance.dart';
import 'color_math.dart';
import 'frame_tools.dart';

/// Runs the back camera, and for each frame works out whether a body is under
/// the centre ring and what colour is there. All on the phone: frames are never
/// saved or sent anywhere.
class TargetScanner extends ChangeNotifier {
  TargetScanner({this.detectPose = true, this.front = false, this.scanMode = false});

  /// Without the pose model only the colour under the ring is read.
  final bool detectPose;

  /// Use the selfie camera (to scan yourself).
  final bool front;

  /// Scanning a player before the game: read the biggest person in view,
  /// wherever they are, instead of whoever is under the ring.
  final bool scanMode;

  final _steady = SteadyAim();

  CameraController? controller;
  PoseDetector? _pose;
  bool _busy = false;
  bool _disposed = false;
  String? error;

  AimReading reading = AimReading.none;

  /// Frames processed per second, shown in the debug line.
  double fps = 0;
  int _frames = 0;
  DateTime _fpsSince = DateTime.now();

  double _minZoom = 1, _maxZoom = 1;

  /// The zoom the camera is at now (1 = no zoom).
  double zoom = 1;

  /// Zooms the camera, for scoping in. The pose detector sees the zoomed
  /// picture too, so the centre of the screen is still where you aim.
  /// Asks for more than the camera can do are cut to its limit.
  Future<void> setZoom(double wanted) async {
    final c = controller;
    if (c == null || _disposed) return;
    final z = wanted.clamp(_minZoom, _maxZoom).toDouble();
    if (z == zoom) return;
    try {
      await c.setZoomLevel(z);
      zoom = z;
      notifyListeners();
    } catch (_) {
      // Some cameras refuse zoom; the scope still works, just without it.
    }
  }

  Future<void> start() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw Exception('No camera found');
      final want = front ? CameraLensDirection.front : CameraLensDirection.back;
      final back = cameras.firstWhere((c) => c.lensDirection == want, orElse: () => cameras.first);
      final c = CameraController(
        back,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.yuv420 : ImageFormatGroup.bgra8888,
      );
      await c.initialize();
      if (_disposed) {
        await c.dispose();
        return;
      }
      controller = c;
      try {
        _minZoom = await c.getMinZoomLevel();
        _maxZoom = await c.getMaxZoomLevel();
      } catch (_) {
        _minZoom = _maxZoom = 1;
      }
      if (detectPose) {
        _pose = PoseDetector(
          options: PoseDetectorOptions(mode: PoseDetectionMode.stream, model: PoseDetectionModel.base),
        );
      }
      await c.startImageStream(_onFrame);
      notifyListeners();
    } catch (e) {
      error = 'Camera problem: $e';
      notifyListeners();
    }
  }

  Future<void> _onFrame(CameraImage image) async {
    if (_busy || _disposed) return;
    _busy = true;
    try {
      final frame = _toBuffer(image);
      if (frame == null) return;
      final (r, g, b) = frame.sampleCenter();
      final color = Hsv.fromRgb(r, g, b);

      var onBody = false;
      var poseConf = 0.0;
      var part = AimPart.none;
      Hsv? targetColor;
      Appearance? seen;
      var steady = false;
      final pose = _pose;
      if (pose != null) {
        final rotation = _rotationDegrees();
        final poses = await pose.processImage(
          InputImage.fromBytes(
            bytes: frame.bytes,
            metadata: InputImageMetadata(
              size: Size(frame.width.toDouble(), frame.height.toDouble()),
              rotation: InputImageRotationValue.fromRawValue(rotation) ?? InputImageRotation.rotation0deg,
              format: frame.isNv21 ? InputImageFormat.nv21 : InputImageFormat.bgra8888,
              bytesPerRow: frame.bytesPerRow,
            ),
          ),
        );
        // On Android, ML Kit gives points in the upright (turned) picture; on
        // iPhone, in the raw frame. The centre is the same point either way,
        // only width and height swap.
        final upright = Platform.isAndroid;
        final sideways = upright && (rotation == 90 || rotation == 270);
        final cx = (sideways ? frame.height : frame.width) / 2;
        final cy = (sideways ? frame.width : frame.height) / 2;
        BodyPoint? point(Pose p, PoseLandmarkType t) =>
            p.landmarks[t] == null ? null : BodyPoint(p.landmarks[t]!.x, p.landmarks[t]!.y, p.landmarks[t]!.likelihood);
        Hsv? colourAt(double ux, double uy, int size) {
          final (rx, ry) = upright ? uprightToRaw(ux, uy, rotation, frame.width, frame.height) : (ux, uy);
          if (rx < 0 || ry < 0 || rx >= frame.width || ry >= frame.height) return null;
          final (r2, g2, b2) = frame.sampleAt(rx.round(), ry.round(), size: size);
          return Hsv.fromRgb(r2, g2, b2);
        }

        Pose? chosen;
        TorsoBox? chosenTorso;
        if (scanMode) {
          // The biggest person in view, measured by shoulder width.
          var widest = 0.0;
          for (final p in poses) {
            final ls = point(p, PoseLandmarkType.leftShoulder), rs = point(p, PoseLandmarkType.rightShoulder);
            if (ls == null || rs == null || ls.likelihood < 0.5 || rs.likelihood < 0.5) continue;
            final w = (ls.x - rs.x).abs();
            if (w > widest) {
              widest = w;
              chosen = p;
            }
          }
          if (chosen != null) {
            onBody = true;
            part = AimPart.body;
            poseConf = 1;
          }
        } else {
          for (final p in poses) {
            final shoulders = [point(p, PoseLandmarkType.leftShoulder), point(p, PoseLandmarkType.rightShoulder)];
            final hips = [point(p, PoseLandmarkType.leftHip), point(p, PoseLandmarkType.rightHip)];
            final torso = torsoBox([...shoulders, ...hips].whereType<BodyPoint>().toList());
            // A hit needs a real-looking person, not a shape on a wall.
            if (torso == null ||
                !bodyLooksReal(shoulders.whereType<BodyPoint>().toList(), hips.whereType<BodyPoint>().toList())) {
              continue;
            }
            final head = headBox([
              for (final t in const [
                PoseLandmarkType.nose,
                PoseLandmarkType.leftEye,
                PoseLandmarkType.rightEye,
                PoseLandmarkType.leftEar,
                PoseLandmarkType.rightEar,
              ])
                ?point(p, t),
            ], torso: torso);
            final aim = aimAt(torso: torso, head: head, x: cx, y: cy);
            if (aim.part == AimPart.none) continue;
            onBody = true;
            part = aim.part;
            poseConf = aim.confidence;
            chosen = p;
            chosenTorso = torso;
            break;
          }
        }

        final p = chosen;
        if (p != null) {
          // Who is it? Read their colours: the chest, and the whole look.
          final named = <String, BodyPoint>{
            for (final (name, t) in const [
              ('nose', PoseLandmarkType.nose),
              ('leftEye', PoseLandmarkType.leftEye),
              ('rightEye', PoseLandmarkType.rightEye),
              ('leftShoulder', PoseLandmarkType.leftShoulder),
              ('rightShoulder', PoseLandmarkType.rightShoulder),
              ('leftElbow', PoseLandmarkType.leftElbow),
              ('rightElbow', PoseLandmarkType.rightElbow),
              ('leftHip', PoseLandmarkType.leftHip),
              ('rightHip', PoseLandmarkType.rightHip),
              ('leftKnee', PoseLandmarkType.leftKnee),
              ('rightKnee', PoseLandmarkType.rightKnee),
            ])
              if (point(p, t) != null) name: point(p, t)!,
          };
          final boxes = appearanceBoxes(named);
          seen = readAppearance(boxes, (x, y) => colourAt(x, y, 4));
          final torso = chosenTorso;
          final shirt = boxes['shirt']?.first;
          if (torso != null) {
            final mx = (torso.left + torso.right) / 2, my = (torso.top + torso.bottom) / 2;
            final patch = (math.min(torso.width, torso.height) * 0.3).clamp(8, 40).round();
            targetColor = colourAt(mx, my, patch);
          } else if (shirt != null) {
            final patch = (math.min(shirt.width, shirt.height) * 0.6).clamp(8, 40).round();
            targetColor = colourAt((shirt.left + shirt.right) / 2, (shirt.top + shirt.bottom) / 2, patch);
          }
        }
      }
      steady = scanMode ? onBody : _steady.add(onBody);

      reading = AimReading(
        at: DateTime.now(),
        bodyOnReticle: onBody,
        poseConfidence: poseConf,
        centerColor: color,
        part: part,
        targetColor: targetColor,
        seen: seen == null || seen.isEmpty ? null : seen,
        steady: steady,
      );
      _countFrame();
      if (!_disposed) notifyListeners();
    } catch (e) {
      debugPrint('frame skipped: $e');
    } finally {
      _busy = false;
    }
  }

  FrameBuffer? _toBuffer(CameraImage image) {
    if (Platform.isAndroid) {
      if (image.planes.length == 3) {
        final [y, u, v] = image.planes;
        return FrameBuffer.nv21(
          image.width,
          image.height,
          yuv420ToNv21(
            image.width,
            image.height,
            YuvPlane(y.bytes, y.bytesPerRow),
            YuvPlane(u.bytes, u.bytesPerRow, u.bytesPerPixel ?? 1),
            YuvPlane(v.bytes, v.bytesPerRow, v.bytesPerPixel ?? 1),
          ),
        );
      }
      if (image.planes.length == 1) {
        return FrameBuffer.nv21(image.width, image.height, image.planes.first.bytes);
      }
      return null;
    }
    if (image.planes.length != 1) return null;
    final p = image.planes.first;
    return FrameBuffer.bgra(image.width, image.height, p.bytes, p.bytesPerRow);
  }

  /// How far to turn each frame so people stand upright in it. The app runs
  /// in landscape either way up, so on Android this follows the phone's turn.
  int _rotationDegrees() {
    final c = controller;
    final sensor = c?.description.sensorOrientation ?? 90;
    if (!Platform.isAndroid || c == null) return sensor;
    if (front) {
      final turn = switch (c.value.deviceOrientation) {
        DeviceOrientation.portraitUp => 0,
        DeviceOrientation.landscapeLeft => 90,
        DeviceOrientation.portraitDown => 180,
        DeviceOrientation.landscapeRight => 270,
      };
      return (sensor + turn) % 360;
    }
    final turn = switch (c.value.deviceOrientation) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
    };
    return backCameraRotation(sensor, turn);
  }

  void _countFrame() {
    _frames++;
    final ms = DateTime.now().difference(_fpsSince).inMilliseconds;
    if (ms >= 1000) {
      fps = _frames * 1000 / ms;
      _frames = 0;
      _fpsSince = DateTime.now();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final c = controller;
    controller = null;
    () async {
      try {
        if (c != null && c.value.isStreamingImages) await c.stopImageStream();
      } catch (_) {}
      await c?.dispose();
      await _pose?.close();
    }();
    super.dispose();
  }
}
