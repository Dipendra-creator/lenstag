import 'package:flutter_test/flutter_test.dart';
import 'package:lenstag/game/weapons.dart';
import 'package:lenstag/net/models.dart';

void main() {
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
          {
            'id': 'viper',
            'name': 'Viper P9',
            'kind': 'Pistol',
            'caliber': '9mm',
            'damage': 18,
            'headMultiplier': 2,
            'magSize': 12,
            'fireGapMs': 220,
            'auto': false,
            'reloadMs': 1400,
          },
          {
            'id': 'falcon',
            'name': 'Falcon AR',
            'kind': 'Rifle',
            'caliber': '5.56mm',
            'damage': 22,
            'headMultiplier': 1.75,
            'magSize': 30,
            'fireGapMs': 130,
            'auto': true,
            'reloadMs': 2300,
          },
        ],
      },
      'players': [
        {
          'id': 'a',
          'name': 'Asha',
          'team': 'red',
          'color': null,
          'connected': true,
          'shield': 100,
          'frozenMs': 0,
          'weapon': 'falcon',
          'mags': {'viper': 12, 'falcon': 27},
          'reserve': {'9mm': 90, '5.56mm': 90, '7.62mm': 15},
          'reloadMs': 0,
          'switchMs': 0,
          'pulses': 3,
          'hits': 1,
          'headshots': 1,
          'tags': 0,
          'frozenCount': 0,
          'suspect': false,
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
