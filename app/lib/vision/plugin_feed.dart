import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'camera_feed.dart';
import 'frame_tools.dart';
import 'people.dart';

/// iPhone: the camera plugin and ML Kit's pose model, which finds one person
/// at a time. Not tried on an iPhone yet.
class PluginFeed extends CameraFeed {
  // The camera plugin keeps one camera for the whole app, so one screen has
  // to finish closing it before the next opens it.
  static Future<void> _line = Future.value();

  CameraController? _controller;
  PoseDetector? _pose;
  bool _busy = false, _closed = false;
  double _minZoom = 1, _maxZoom = 1;

  @override
  bool stopped = false;

  Future<void> _inLine(Future<void> Function() work) {
    final mine = _line.then((_) => work());
    _line = mine.catchError((_) {});
    return mine;
  }

  @override
  Future<void> open({required bool front, required bool detect}) => _inLine(() async {
    if (_closed) return;
    final cameras = await availableCameras();
    if (cameras.isEmpty) throw StateError('No camera found');
    final want = front ? CameraLensDirection.front : CameraLensDirection.back;
    final c = CameraController(
      cameras.firstWhere((c) => c.lensDirection == want, orElse: () => cameras.first),
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.bgra8888,
    );
    await c.initialize();
    _controller = c;
    _minZoom = await c.getMinZoomLevel();
    _maxZoom = await c.getMaxZoomLevel();
    if (detect) {
      _pose = PoseDetector(options: PoseDetectorOptions());
      await c.startImageStream(_look);
    }
    onChange?.call();
  });

  Future<void> _look(CameraImage image) async {
    final pose = _pose;
    if (_busy || _closed || pose == null || image.planes.length != 1) return;
    _busy = true;
    final at = DateTime.now();
    try {
      final plane = image.planes.first;
      final frame = FrameBuffer(image.width, image.height, plane.bytes, plane.bytesPerRow);
      final poses = await pose.processImage(
        InputImage.fromBytes(
          bytes: frame.bytes,
          metadata: InputImageMetadata(
            size: Size(frame.width.toDouble(), frame.height.toDouble()),
            rotation:
                InputImageRotationValue.fromRawValue(_controller!.description.sensorOrientation) ??
                InputImageRotation.rotation0deg,
            format: InputImageFormat.bgra8888,
            bytesPerRow: frame.bytesPerRow,
          ),
        ),
      );
      if (_closed) return;
      onPeople?.call(PeopleFrame(takenAt: at, closeUp: false, people: [for (final p in poses) ?_person(p, frame)]));
    } catch (e) {
      debugPrint('frame skipped: $e');
    } finally {
      _busy = false;
    }
  }

  SeenPerson? _person(Pose p, FrameBuffer frame) {
    final sure = [
      for (final l in p.landmarks.values)
        if (l.likelihood >= 0.5) l,
    ];
    if (sure.length < 6) return null;
    final w = frame.width.toDouble(), h = frame.height.toDouble();
    var l = sure.map((s) => s.x).reduce(math.min), r = sure.map((s) => s.x).reduce(math.max);
    var t = sure.map((s) => s.y).reduce(math.min), b = sure.map((s) => s.y).reduce(math.max);
    // Points sit inside the body; a body is wider, and the hair is above the eyes.
    final padX = math.max((r - l) * 0.15, (b - t) * 0.05), padY = (b - t) * 0.08;
    l = math.max(0, l - padX);
    r = math.min(w, r + padX);
    t = math.max(0, t - padY);
    b = math.min(h, b + padY / 2);
    if (r - l < 8 || b - t < 16) return null;
    final box = Box(l / w, t / h, r / w, b / h);
    final thumb = Uint8List(thumbW * thumbH * 4);
    for (var j = 0; j < thumbH; j++) {
      for (var i = 0; i < thumbW; i++) {
        final (cr, cg, cb) = frame.pixel(
          (l + (r - l) * (i + 0.5) / thumbW).floor(),
          (t + (b - t) * (j + 0.5) / thumbH).floor(),
        );
        final k = (j * thumbW + i) * 4;
        thumb[k] = cr;
        thumb[k + 1] = cg;
        thumb[k + 2] = cb;
      }
    }
    final score = sure.map((s) => s.likelihood).reduce((a, b) => a + b) / sure.length;
    return SeenPerson(box: box, crop: box, score: score.clamp(0, 1).toDouble(), aspect: w / h, thumb: thumb);
  }

  @override
  double get aspect {
    final s = _controller?.value.previewSize;
    return s == null ? 16 / 9 : s.longestSide / s.shortestSide;
  }

  @override
  Widget? get picture {
    final c = _controller;
    if (c == null || _closed || !c.value.isInitialized) return null;
    final s = c.value.previewSize!;
    return SizedBox(width: s.longestSide, height: s.shortestSide, child: CameraPreview(c));
  }

  @override
  Future<void> close() {
    _closed = true;
    return _inLine(() async {
      final c = _controller;
      _controller = null;
      if (c != null && c.value.isStreamingImages) await c.stopImageStream();
      await c?.dispose();
      await _pose?.close();
    });
  }

  @override
  Future<double> zoom(double wanted) async {
    final z = wanted.clamp(_minZoom, _maxZoom).toDouble();
    await _controller?.setZoomLevel(z);
    return z;
  }

  @override
  Future<void> restart() async {}

  @override
  Future<String> log() async => '';
}
