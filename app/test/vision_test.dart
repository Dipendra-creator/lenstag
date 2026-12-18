import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lenstag/vision/aim.dart';
import 'package:lenstag/vision/color_math.dart';
import 'package:lenstag/vision/frame_tools.dart';

void main() {
  group('colour maths', () {
    test('converts basic colours to HSV', () {
      expect(Hsv.fromRgb(255, 0, 0).h, closeTo(0, 0.01));
      expect(Hsv.fromRgb(0, 255, 0).h, closeTo(120, 0.01));
      expect(Hsv.fromRgb(0, 0, 255).h, closeTo(240, 0.01));
      expect(Hsv.fromRgb(128, 128, 128).s, 0);
    });

    test('round-trips through RGB', () {
      final (r, g, b) = const Hsv(200, 0.8, 0.6).toRgb();
      final back = Hsv.fromRgb(r, g, b);
      expect(back.h, closeTo(200, 1));
      expect(back.s, closeTo(0.8, 0.02));
    });

    test('hue distance wraps around red', () {
      expect(hueDistance(350, 10), 20);
      expect(hueDistance(10, 190), 180);
    });

    test('average hue of reds either side of 0 stays red', () {
      final avg = averageHsv(const [Hsv(355, 0.8, 0.8), Hsv(5, 0.8, 0.8)]);
      expect(hueDistance(avg.h, 0), lessThan(1));
    });

    test('matches the closest calibrated player and rejects grey', () {
      const players = [
        ColorCandidate('red', Hsv(0, 0.8, 0.8)),
        ColorCandidate('yellow', Hsv(55, 0.8, 0.9)),
        ColorCandidate('blue', Hsv(220, 0.8, 0.7)),
      ];
      expect(matchColor(const Hsv(10, 0.7, 0.7), players)!.id, 'red');
      expect(matchColor(const Hsv(225, 0.7, 0.7), players)!.id, 'blue');
      expect(matchColor(const Hsv(140, 0.8, 0.8), players), isNull, reason: 'green is nobody');
      expect(matchColor(const Hsv(0, 0.05, 0.8), players), isNull, reason: 'grey');
    });
  });

  group('aim', () {
    const shouldersAndHips = [
      BodyPoint(100, 100, 0.9),
      BodyPoint(200, 100, 0.9),
      BodyPoint(110, 260, 0.8),
      BodyPoint(190, 260, 0.8),
    ];

    test('ring on the chest counts, beside the body does not', () {
      final box = torsoBox(shouldersAndHips)!;
      expect(box.contains(150, 180), isTrue);
      expect(box.contains(300, 180), isFalse);
      expect(box.likelihood, 0.8);
    });

    test('uncertain points give no box', () {
      final weak = [...shouldersAndHips.take(3), const BodyPoint(190, 260, 0.2)];
      expect(torsoBox(weak), isNull);
    });

    test('dead-centre aim scores higher than an edge aim', () {
      final box = torsoBox(shouldersAndHips)!;
      expect(poseConfidenceFor(box, 150, 180), greaterThan(poseConfidenceFor(box, box.left + 2, 180)));
    });

    test('hit confidence blends pose and colour', () {
      expect(hitConfidence(pose: 0.8, color: 0.6), closeTo(0.7, 1e-9));
    });
  });

  group('camera frames', () {
    test('NV21 centre sample of a solid red frame reads red', () {
      const w = 8, h = 8;
      // Pure red in BT.601: Y=76, U=85, V=255.
      final bytes = Uint8List(w * h * 3 ~/ 2);
      bytes.fillRange(0, w * h, 76);
      for (var i = w * h; i < bytes.length; i += 2) {
        bytes[i] = 255; // V
        bytes[i + 1] = 85; // U
      }
      final (r, g, b) = FrameBuffer.nv21(w, h, bytes).sampleCenter(size: 4);
      expect(r, greaterThan(230));
      expect(g, lessThan(30));
      expect(b, lessThan(30));
    });

    test('BGRA centre sample reads the right channel order', () {
      const w = 4, h = 4, bpr = 16;
      final bytes = Uint8List(bpr * h);
      for (var i = 0; i < bytes.length; i += 4) {
        bytes[i] = 200; // B
        bytes[i + 1] = 10; // G
        bytes[i + 2] = 20; // R
        bytes[i + 3] = 255;
      }
      expect(FrameBuffer.bgra(w, h, bytes, bpr).sampleCenter(size: 2), (20, 10, 200));
    });

    test('YUV_420_888 planes with padding pack into NV21', () {
      const w = 4, h = 2;
      final y = YuvPlane(Uint8List.fromList([1, 2, 3, 4, 0, 0, 5, 6, 7, 8, 0, 0]), 6);
      final u = YuvPlane(Uint8List.fromList([10, 0, 11, 0]), 4, 2);
      final v = YuvPlane(Uint8List.fromList([20, 0, 21, 0]), 4, 2);
      expect(yuv420ToNv21(w, h, y, u, v), [1, 2, 3, 4, 5, 6, 7, 8, 20, 10, 21, 11]);
    });
  });
}
