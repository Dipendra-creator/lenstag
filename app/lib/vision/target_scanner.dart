import 'dart:io';
import 'dart:ui' show Size;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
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
      final pose = _pose;
      if (pose != null) {
        final rotation = _rotation();
        final poses = await pose.processImage(
          InputImage.fromBytes(
            bytes: frame.bytes,
            metadata: InputImageMetadata(
              size: Size(frame.width.toDouble(), frame.height.toDouble()),
              rotation: rotation,
              format: frame.isNv21 ? InputImageFormat.nv21 : InputImageFormat.bgra8888,
              bytesPerRow: frame.bytesPerRow,
            ),
          ),
        );
        // On Android, ML Kit gives points in the upright (rotated) picture; on
        // iPhone, in the raw frame. The centre is the same point either way,
        // only width and height swap.
        final sideways = Platform.isAndroid &&
            (rotation == InputImageRotation.rotation90deg ||
                rotation == InputImageRotation.rotation270deg);
        final cx = (sideways ? frame.height : frame.width) / 2;
        final cy = (sideways ? frame.width : frame.height) / 2;
        for (final p in poses) {
          final box = torsoBox([
            for (final t in const [
              PoseLandmarkType.leftShoulder,
              PoseLandmarkType.rightShoulder,
              PoseLandmarkType.leftHip,
              PoseLandmarkType.rightHip,
            ])
              if (p.landmarks[t] case final l?) BodyPoint(l.x, l.y, l.likelihood),
          ]);
          if (box != null && box.contains(cx, cy)) {
            onBody = true;
            poseConf = poseConfidenceFor(box, cx, cy);
            break;
          }
        }
      }

      reading = AimReading(
        at: DateTime.now(),
        bodyOnReticle: onBody,
        poseConfidence: poseConf,
        centerColor: color,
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

  /// The app is locked to portrait, so the needed rotation is the sensor's own.
  InputImageRotation _rotation() {
    final degrees = controller?.description.sensorOrientation ?? 90;
    return InputImageRotationValue.fromRawValue(degrees) ?? InputImageRotation.rotation90deg;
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
