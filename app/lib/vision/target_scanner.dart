import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'aim.dart';
import 'color_math.dart';
import 'frame_tools.dart';

/// Runs the back camera, and for each frame works out whether a body is under
/// the centre ring and what colour is there. All on the phone: frames are never
/// saved or sent anywhere.
class TargetScanner extends ChangeNotifier {
  TargetScanner({this.detectPose = true});

  /// Calibration only needs the colour, so it can skip the pose model.
  final bool detectPose;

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
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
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
          options: PoseDetectorOptions(
            mode: PoseDetectionMode.stream,
            model: PoseDetectionModel.base,
          ),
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
        for (final p in poses) {
          final torso = torsoBox([
            for (final t in const [
              PoseLandmarkType.leftShoulder,
              PoseLandmarkType.rightShoulder,
              PoseLandmarkType.leftHip,
              PoseLandmarkType.rightHip,
            ])
              ?point(p, t),
          ]);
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
          // Who is it? Read the colour at the middle of their chest.
          if (torso != null) {
            final mx = (torso.left + torso.right) / 2, my = (torso.top + torso.bottom) / 2;
            final (rx, ry) = upright ? uprightToRaw(mx, my, rotation, frame.width, frame.height) : (mx, my);
            final patch = (math.min(torso.width, torso.height) * 0.3).clamp(8, 40).round();
            final (r2, g2, b2) = frame.sampleAt(rx.round(), ry.round(), size: patch);
            targetColor = Hsv.fromRgb(r2, g2, b2);
          } else if (part == AimPart.body) {
            targetColor = color;
          }
          break;
        }
      }

      reading = AimReading(
        at: DateTime.now(),
        bodyOnReticle: onBody,
        poseConfidence: poseConf,
        centerColor: color,
        part: part,
        targetColor: targetColor,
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
