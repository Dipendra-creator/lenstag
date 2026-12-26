import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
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

  group('camera frames', () {
    test('a BGRA pixel reads the right channel order', () {
      const w = 4, h = 4, bpr = 16;
      final bytes = Uint8List(bpr * h);
      for (var i = 0; i < bytes.length; i += 4) {
        bytes[i] = 200; // B
        bytes[i + 1] = 10; // G
        bytes[i + 2] = 20; // R
        bytes[i + 3] = 255;
      }
      expect(FrameBuffer(w, h, bytes, bpr).pixel(2, 9), (20, 10, 200));
    });
  });
}
