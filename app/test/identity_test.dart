// How a player looks, and the enemy-nearby radar's maths.

import 'package:flutter_test/flutter_test.dart';
import 'package:lenstag/local/referee.dart';
import 'package:lenstag/net/radar.dart';
import 'package:lenstag/vision/appearance.dart';
import 'package:lenstag/vision/color_math.dart';

/// A region made of one colour.
List<double> solid(Hsv c) => histogramOf(List.filled(20, c))!;

const white = Hsv(0, 0.02, 0.95);
const black = Hsv(0, 0.05, 0.08);
const brownSkin = Hsv(25, 0.45, 0.6);
const paleSkin = Hsv(20, 0.25, 0.85);
const blonde = Hsv(45, 0.5, 0.8);
const navy = Hsv(225, 0.7, 0.35);
const red = Hsv(0, 0.85, 0.8);

Appearance person({required Hsv shirt, required Hsv hair, required Hsv skin, Hsv? legs}) => Appearance({
  'shirt': solid(shirt),
  'hair': solid(hair),
  'skin': solid(skin),
  if (legs != null) 'legs': solid(legs),
});

void main() {
  group('appearance', () {
    test('a hue on a slice edge still matches the same shirt in other light', () {
      final a = histogramOf(List.filled(10, const Hsv(29, 0.8, 0.8)))!;
      final b = histogramOf(List.filled(10, const Hsv(31, 0.8, 0.8)))!;
      expect(histogramSimilarity(a, b), greaterThan(0.9));
    });

    test('round-trips through JSON and refuses junk', () {
      final a = person(shirt: red, hair: black, skin: brownSkin);
      final back = Appearance.fromJson(a.toJson())!;
      expect(appearanceSimilarity(a, back), closeTo(1, 0.01));
      expect(
        Appearance.fromJson({
          'shirt': [1, 2],
        }),
        isNull,
      );
      expect(Appearance.fromJson({'passport': solid(red)}), isNull);
      expect(Appearance.fromJson('nope'), isNull);
    });
  });

  group('Wi-Fi referee and looks', () {
    test('with looks, a white shirt and a shared colour are fine; without, the old rules hold', () {
      final ref = Referee();
      final created = ref.createRoom('Asha');
      final room = created.room!;
      final b = ref.joinRoom(room.code, 'Ben').player!;
      final looks = person(shirt: white, hair: black, skin: brownSkin).toJson();
      expect(ref.setColor(room, created.player!.id, 0, 0.02, 0.95, looks: looks).ok, isTrue);
      expect(ref.setColor(room, b.id, 0, 0.02, 0.95, looks: looks).ok, isTrue);
      expect(ref.setColor(room, b.id, 0, 0.02, 0.95).reason, 'color_too_dull');
      expect(ref.setColor(room, b.id, 0, 0.8, 0.8, looks: {'shirt': 'x'}).reason, 'bad_looks');
      final shared = ref.snapshot(room)['players'] as List;
      expect((shared.first as Map)['looks'], isNotNull);
    });
  });

  group('radar', () {
    test('beacon ids carry room and player tags and nothing readable', () {
      final u = radarUuid('qzkx', 'abc123');
      expect(u.length, 36);
      expect(u, startsWith(radarPrefix));
      expect(u.contains('abc123'), isFalse);
      final t = parseRadarUuid(u.toUpperCase())!;
      expect(t.room, roomTag('QZKX'));
      expect(t.player, playerTag('abc123'));
      expect(parseRadarUuid('0000180d-0000-1000-8000-00805f9b34fb'), isNull);
    });

    test('nearest enemy heat, smoothed, and forgotten after a while', () {
      var now = DateTime(2026);
      final board = RadarBoard(clock: () => now);
      board.add('e1', -90);
      board.add('e2', -60);
      board.add('mate', -40);
      expect(board.heat(['e1', 'e2']), Heat.close);
      expect(board.heat(['e1']), Heat.none);
      now = now.add(const Duration(seconds: 10));
      expect(board.heat(['e2']), Heat.none);
    });

    test('one loud reading does not jump straight to close', () {
      final board = RadarBoard();
      board.add('e', -90);
      board.add('e', -50);
      expect(board.heat(['e']), isNot(Heat.close));
    });
  });
}
