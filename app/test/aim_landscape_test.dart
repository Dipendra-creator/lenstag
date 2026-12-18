import 'package:flutter_test/flutter_test.dart';
import 'package:lenstag/game/weapons.dart';
import 'package:lenstag/net/models.dart';
import 'package:lenstag/vision/aim.dart';

void main() {
  group('head and chest', () {
    final torso = torsoBox(const [
      BodyPoint(100, 200, 0.9),
      BodyPoint(160, 200, 0.9),
      BodyPoint(105, 320, 0.9),
      BodyPoint(155, 320, 0.9),
    ])!;
    final face = const [
      BodyPoint(130, 150, 0.95), // nose
      BodyPoint(122, 142, 0.9), // eyes
      BodyPoint(138, 142, 0.9),
      BodyPoint(112, 148, 0.7), // ears
      BodyPoint(148, 148, 0.7),
    ];

    test('builds a head box around the face', () {
      final head = headBox(face, torso: torso)!;
      expect(head.contains(130, 146), isTrue);
      expect(head.contains(130, 260), isFalse);
    });

    test('needs three face points it is sure of', () {
      expect(headBox(const [BodyPoint(1, 1, 0.9), BodyPoint(2, 2, 0.9), BodyPoint(3, 3, 0.2)]), isNull);
    });

    test('a far-away face still gets a head-sized box', () {
      final tiny = [for (final p in face) BodyPoint(130 + (p.x - 130) * 0.1, 150 + (p.y - 150) * 0.1, p.likelihood)];
      final head = headBox(tiny, torso: torso)!;
      expect(head.half, greaterThanOrEqualTo(torso.height * 0.16 - 0.001));
    });

    test('the ring on the face is a headshot, on the chest a body shot, beside them a miss', () {
      final head = headBox(face, torso: torso);
      expect(aimAt(torso: torso, head: head, x: 130, y: 146).part, AimPart.head);
      expect(aimAt(torso: torso, head: head, x: 130, y: 260).part, AimPart.body);
      expect(aimAt(torso: torso, head: head, x: 400, y: 260).part, AimPart.none);
      expect(aimAt(torso: torso, head: head, x: 130, y: 146).confidence, greaterThan(0.6));
    });
  });

  group('landscape camera maths', () {
    test('the frame turn follows the way the phone is held', () {
      // A typical back camera is mounted at 90 degrees.
      expect(backCameraRotation(90, 0), 90); // upright
      expect(backCameraRotation(90, 90), 0); // sideways, top to the left
      expect(backCameraRotation(90, 270), 180); // sideways, top to the right
    });

    test('upright points map back onto the raw frame', () {
      // Raw frame 640x480. Turned 90 degrees clockwise, it is 480x640.
      // The raw top-left corner ends up top-right in the upright picture.
      expect(uprightToRaw(480, 0, 90, 640, 480), (0.0, 0.0));
      expect(uprightToRaw(240, 320, 90, 640, 480), (320.0, 240.0)); // centre stays centre
      expect(uprightToRaw(0, 0, 180, 640, 480), (640.0, 480.0));
      expect(uprightToRaw(0, 640, 270, 640, 480), (0.0, 0.0));
      expect(uprightToRaw(10, 20, 0, 640, 480), (10.0, 20.0));
    });
  });

  group('guns from the server', () {
    final room = RoomState.fromJson({
      'code': 'ABCD',
      'hostId': 'a',
      'phase': 'playing',
      'timeLeftMs': 1000,
      'score': {'red': 0, 'blue': 0},
      'rules': {
        'shieldMax': 100,
        'minConfidence': 0.6,
        'freezeMs': 10000,
        'weapons': [
          {'id': 'viper', 'name': 'Viper P9', 'kind': 'Pistol', 'caliber': '9mm', 'damage': 18, 'headMultiplier': 2, 'magSize': 12, 'fireGapMs': 220, 'auto': false, 'reloadMs': 1400},
          {'id': 'falcon', 'name': 'Falcon AR', 'kind': 'Rifle', 'caliber': '5.56mm', 'damage': 22, 'headMultiplier': 1.75, 'magSize': 30, 'fireGapMs': 130, 'auto': true, 'reloadMs': 2300},
        ],
      },
      'players': [
        {
          'id': 'a', 'name': 'Asha', 'team': 'red', 'color': null, 'connected': true, 'shield': 100, 'frozenMs': 0,
          'weapon': 'falcon', 'mags': {'viper': 12, 'falcon': 27}, 'reserve': {'9mm': 90, '5.56mm': 90, '7.62mm': 15},
          'reloadMs': 0, 'switchMs': 0, 'pulses': 3, 'hits': 1, 'headshots': 1, 'tags': 0, 'frozenCount': 0, 'suspect': false,
        },
      ],
    });

    test('reads each gun and the loadout', () {
      final me = room.player('a')!;
      final falcon = room.weapon('falcon')!;
      expect(falcon.auto, isTrue);
      expect(falcon.headDamage, 39);
      expect(room.weapon('viper')!.headDamage, 36);
      expect(me.mag, 27);
      expect(me.spareFor(falcon), 90);
      expect(me.headshots, 1);
    });

    test('every gun is drawn from behind with its barrel aimed at the ring', () {
      const centre = FpPose.centre;
      for (final look in gunLooks.values) {
        expect(look.asset, startsWith('assets/guns/'));
        final hip = look.hip;
        // At the hip the muzzle sits just below and right of the ring, near
        // enough that the barrel visibly points at it.
        expect(hip.muzzle.dx, inExclusiveRange(centre.dx, centre.dx + 260));
        expect(hip.muzzle.dy, inExclusiveRange(centre.dy, centre.dy + 200));
        expect(hip.rect.contains(hip.muzzle), isTrue);
        // The rest of the gun runs off toward the bottom-right corner.
        expect(hip.rect.right, greaterThan(centre.dx + 250));
        expect(hip.rect.bottom, closeTo(FpPose.frame.height, 1));
        expect(look.zoom, greaterThanOrEqualTo(1));
        final ads = look.ads;
        if (look.sight == SightKind.scope) {
          expect(ads, isNull); // the scope hides the gun
        } else {
          // Scoped in, the gun is centred under the ring.
          expect(ads!.muzzle.dx, closeTo(centre.dx, 1));
          expect(ads.rect.center.dx, closeTo(centre.dx, 2));
        }
      }
      expect(gunLooks['longbow']!.zoom, greaterThan(gunLooks['falcon']!.zoom));
    });
  });
}
