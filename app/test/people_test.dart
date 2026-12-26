// Whether a shot counts: on the whole body, on the right player, and never on
// a wall; and scanning a friend. These are the faults players met in 0.7.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lenstag/local/local_server.dart';
import 'package:lenstag/net/game_client.dart';
import 'package:lenstag/vision/appearance.dart';
import 'package:lenstag/vision/camera_feed.dart';
import 'package:lenstag/vision/color_math.dart';
import 'package:lenstag/vision/people.dart';
import 'package:lenstag/vision/tracker.dart';

typedef Rgb = (int, int, int);
const wall = (225, 225, 220), black = (20, 18, 18), skin = (180, 130, 100);
const whiteShirt = (235, 235, 235), redShirt = (200, 30, 35), blueShirt = (35, 60, 190), jeans = (50, 65, 110);
const blonde = (215, 185, 110), khaki = (190, 165, 120), green = (40, 150, 60);

/// A standing person drawn in the tiny picture: a head, a body with arms, and
/// two legs with wall between them. The box fits them tightly.
SeenPerson person({
  double x = 0.5,
  double top = 0.2,
  double height = 0.6,
  Rgb shirt = redShirt,
  Rgb hair = black,
  Rgb legs = jeans,
  bool masked = true,
  double score = 0.8,
  double light = 1,
}) {
  const aspect = 16 / 9;
  final w = height * 0.36 / aspect;
  final box = Box(x - w / 2, top, x + w / 2, top + height);
  final crop = Box(box.left - w * .12, box.top - height * .12, box.right + w * .12, box.bottom + height * .12);
  final t = Uint8List(thumbW * thumbH * 4);
  for (var j = 0; j < thumbH; j++) {
    final v = (crop.top + (j + .5) / thumbH * crop.height - box.top) / height;
    for (var i = 0; i < thumbW; i++) {
      final u = (crop.left + (i + .5) / thumbW * crop.width - x) / (w / 2); // -1 to 1
      var c = wall;
      var body = false;
      if (v >= 0 && v < .15 && u.abs() < .35) (c, body) = (v < .06 ? hair : skin, true);
      if (v >= .16 && v < .5 && u.abs() < .95) (c, body) = (shirt, true);
      if (v >= .5 && v <= 1 && u.abs() > .15 && u.abs() < .6) (c, body) = (legs, true);
      final k = (j * thumbW + i) * 4;
      t[k] = (c.$1 * light).round().clamp(0, 255);
      t[k + 1] = (c.$2 * light).round().clamp(0, 255);
      t[k + 2] = (c.$3 * light).round().clamp(0, 255);
      t[k + 3] = body ? 255 : 0;
    }
  }
  return SeenPerson(box: box, crop: crop, score: score, aspect: aspect, thumb: t, masked: masked);
}

final t0 = DateTime(2026, 12, 27, 12);
DateTime at(int ms) => t0.add(Duration(milliseconds: ms));
PeopleFrame frame(int ms, List<SeenPerson> people, {bool closeUp = false}) =>
    PeopleFrame(takenAt: at(ms), people: people, closeUp: closeUp);

void main() {
  group('the whole body counts', () {
    final p = person();
    test('head, chest, arm, belly, thigh and shin are hits', () {
      expect(p.partAt(.5, .2 + .6 * .08), AimPart.head);
      for (final v in [.2, .3, .45, .7, .95]) {
        // On a leg rather than between the two.
        expect(p.partAt(v > .5 ? .5 + p.box.width * .18 : .5, .2 + .6 * v), AimPart.body, reason: 'at $v');
      }
      expect(p.partAt(.5 + p.box.width * .44, .2 + .6 * .3), AimPart.body, reason: 'arm');
    });

    test('the wall beside them, over the shoulder and above the head are misses', () {
      expect(p.partAt(p.box.right + .06, .4), AimPart.none);
      expect(p.partAt(p.box.left - .06, .4), AimPart.none);
      expect(p.partAt(p.box.right, .2 + .6 * .05), AimPart.none, reason: 'over the shoulder, inside the box');
      expect(p.partAt(.5, .1), AimPart.none);
    });

    test('without a body shape a narrowed box decides', () {
      final q = person(masked: false);
      expect(q.partAt(.5, .5), AimPart.body);
      expect(q.partAt(q.box.right, .22), AimPart.none);
    });

    test('someone cut off at the waist has a bigger head zone', () {
      final q = SeenPerson(
        box: const Box(.4, .3, .6, .75),
        crop: const Box(.38, .25, .62, .8),
        score: .8,
        aspect: 16 / 9,
      );
      expect(q.partAt(.5, .4), AimPart.head);
      expect(q.partAt(.5, .6), AimPart.body);
    });
  });

  group('who was hit', () {
    Rival enemy(String id, SeenPerson p, {bool frozen = false}) =>
        Rival(id, enemy: true, looks: p.looks, frozen: frozen);

    test('the scanned opponent is locked, and a leg shot counts on them', () async {
      final tr = PeopleTracker()..rivals = [enemy('b', person())];
      tr.add(frame(0, [person(top: -.15, height: .8, light: .75)]));
      expect(tr.onRing, isNull, reason: 'seen only once');
      tr.add(frame(100, [person(top: -.15, height: .8, x: .52, light: .8)]));
      expect(tr.tracks.single.playerId, 'b');
      expect(tr.onRing?.part, AimPart.body);
      expect((await tr.judge(at(120)))?.playerId, 'b');
    });

    test('a wall is never hit, even right after the opponent left', () async {
      final tr = PeopleTracker()..rivals = [enemy('b', person())];
      for (var i = 0; i < 5; i++) {
        tr.add(frame(i * 100, [person(x: .2)]));
      }
      final shot = tr.judge(at(410), atMost: const Duration(milliseconds: 50));
      tr.add(frame(500, []));
      expect(await shot, isNull);
    });

    test('a teammate in front of you is not an opponent', () async {
      final tr = PeopleTracker()
        ..rivals = [
          Rival('mate', enemy: false, looks: person(shirt: blueShirt).looks),
          enemy('foe', person(shirt: redShirt)),
        ];
      for (var i = 0; i < 3; i++) {
        tr.add(frame(i * 100, [person(shirt: blueShirt, light: .85)]));
      }
      expect(tr.tracks.single.playerId, 'mate');
      expect(tr.onRing, isNull);
      expect(tr.personOnRing, isTrue);
    });

    test('two in the same shirt are told apart by hair and trousers', () {
      final a = person(shirt: whiteShirt), b = person(shirt: whiteShirt, hair: blonde, legs: khaki);
      final tr = PeopleTracker()..rivals = [enemy('a', a), enemy('b', b)];
      for (var i = 0; i < 3; i++) {
        tr.add(
          frame(i * 100, [
            person(shirt: whiteShirt, x: .25, light: .8),
            person(shirt: whiteShirt, hair: blonde, legs: khaki, x: .7, light: .8),
          ]),
        );
      }
      final left = tr.tracks.firstWhere((t) => t.box.cx < .5), right = tr.tracks.firstWhere((t) => t.box.cx > .5);
      expect((left.playerId, right.playerId), ('a', 'b'));
    });

    test('a passer-by who looks like nobody in the game is left alone', () {
      final tr = PeopleTracker()..rivals = [enemy('a', person(shirt: redShirt))];
      for (var i = 0; i < 3; i++) {
        tr.add(frame(i * 100, [person(shirt: green, hair: blonde, legs: khaki)]));
      }
      expect(tr.onRing, isNull);
    });

    test('one odd picture does not lose a locked player', () {
      final tr = PeopleTracker()
        ..rivals = [enemy('a', person(shirt: redShirt)), enemy('b', person(shirt: blueShirt, hair: blonde))];
      for (var i = 0; i < 4; i++) {
        tr.add(frame(i * 100, [person(shirt: redShirt)]));
      }
      tr.add(frame(400, [person(shirt: blueShirt)]));
      expect(tr.tracks.single.playerId, 'a');
    });

    test('a slow phone, three looks a second, still hits', () async {
      final tr = PeopleTracker()..rivals = [enemy('b', person())];
      for (var i = 0; i < 6; i++) {
        tr.add(frame(i * 350, [person(top: -.1, height: .9)]));
      }
      expect((await tr.judge(at(5 * 350 + 340)))?.playerId, 'b');
    });

    test('a shot waits for the picture of its own moment', () async {
      final tr = PeopleTracker()..rivals = [enemy('b', person())];
      for (var i = 0; i < 6; i++) {
        tr.add(frame(i * 100, [person(x: .2, top: -.1, height: .9)]));
      }
      final shot = tr.judge(at(540));
      tr.add(frame(600, [person(x: .5, top: -.1, height: .9)]));
      expect((await shot)?.playerId, 'b');
    });

    test('a frozen opponent takes no more hits', () {
      final tr = PeopleTracker()..rivals = [enemy('b', person(), frozen: true)];
      tr.add(frame(0, [person()]));
      tr.add(frame(100, [person()]));
      expect(tr.onRing, isNull);
    });

    test('online, with only a shirt colour, the opponent is found', () {
      final tr = PeopleTracker()..rivals = const [Rival('b', enemy: true, color: Hsv(358, .85, .8))];
      tr.add(frame(0, [person()]));
      tr.add(frame(100, [person()]));
      expect(tr.onRing?.playerId, 'b');
    });
  });

  group('scanning a friend', () {
    test("saves the friend's looks under the friend's name, for every phone", () async {
      final server = await LocalServer.start(port: 0);
      final a = GameClient()..local = true, b = GameClient()..local = true;
      try {
        await a.connect('ws://127.0.0.1:${server.port}');
        await b.connect('ws://127.0.0.1:${server.port}');
        await a.create('A');
        await b.join(a.code!, 'B');
        final looks = person(shirt: blueShirt).looks!;
        // A scans B with A's phone. Up to 0.7 this became A's own look.
        expect(await a.setColor(const Hsv(230, .8, .7), looks: looks, forId: b.playerId), isNull);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(b.me!.looks, isNotNull);
        expect(b.me!.color, isNotNull);
        expect(b.room!.player(a.playerId!)!.looks, isNull);
        expect(appearanceSimilarity(b.me!.looks!, looks), greaterThan(.95));
      } finally {
        a.dispose();
        b.dispose();
        await server.close();
      }
    });

    test('in an online game it stays on this phone', () async {
      final server = await LocalServer.start(port: 0); // speaks the same as the online one
      final a = GameClient(), b = GameClient();
      try {
        await a.connect('ws://127.0.0.1:${server.port}');
        await b.connect('ws://127.0.0.1:${server.port}');
        await a.create('A');
        await b.join(a.code!, 'B');
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(await a.setColor(const Hsv(230, .8, .7), looks: person().looks, forId: b.playerId), isNull);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(server.room!.players[b.playerId]!.looks, isNull);
        expect(a.looksOf(a.room!.player(b.playerId!)!), isNotNull);
      } finally {
        a.dispose();
        b.dispose();
        await server.close();
      }
    });
  });

  group('camera handover between screens', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const calls = MethodChannel('lenstag/camera');

    test('a screen that closes while still opening gives back only its own camera', () async {
      final log = <String>[];
      final gates = <Completer<void>>[];
      var next = 0;
      messenger.setMockMethodCallHandler(calls, (c) async {
        if (c.method == 'open') {
          final n = ++next;
          final gate = Completer<void>();
          gates.add(gate);
          await gate.future;
          log.add('open $n');
          return {'session': n, 'texture': n};
        }
        log.add('${c.method} ${(c.arguments as Map?)?['session']}');
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(calls, null));
      final first = AndroidFeed(), second = AndroidFeed();
      final o1 = first.open(front: true, detect: true);
      await first.close();
      final o2 = second.open(front: false, detect: true);
      gates[0].complete();
      gates[1].complete();
      await Future.wait([o1, o2]);
      expect(log.where((l) => l.startsWith('close')), ['close 1']);
      await second.close();
      expect(log.last, 'close 2');
    });
  });
}
