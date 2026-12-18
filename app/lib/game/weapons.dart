import 'dart:ui' show Color, Offset, Rect, Size;

/// One gun's numbers, as the server sends them in `rules.weapons`. The server
/// is the referee; the phone uses these to pace its trigger and draw the HUD.
class WeaponSpec {
  const WeaponSpec({
    required this.id,
    required this.name,
    required this.kind,
    required this.caliber,
    required this.damage,
    required this.headMultiplier,
    required this.magSize,
    required this.fireGapMs,
    required this.auto,
    required this.reloadMs,
  });

  WeaponSpec.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        name = j['name'] as String,
        kind = j['kind'] as String,
        caliber = j['caliber'] as String,
        damage = (j['damage'] as num).toInt(),
        headMultiplier = (j['headMultiplier'] as num).toDouble(),
        magSize = (j['magSize'] as num).toInt(),
        fireGapMs = (j['fireGapMs'] as num).toInt(),
        auto = j['auto'] as bool,
        reloadMs = (j['reloadMs'] as num).toInt();

  final String id;
  final String name;
  final String kind;
  final String caliber;
  final int damage;
  final double headMultiplier;
  final int magSize;
  final int fireGapMs;
  final bool auto;
  final int reloadMs;

  int get headDamage => (damage * headMultiplier).round();

  /// How it looks and sounds on this phone.
  GunLook get look => gunLooks[id] ?? gunLooks['falcon']!;
}

/// The kind of sight you look through when you aim down sights.
enum SightKind { iron, redDot, holo, scope }

/// One first-person picture of a gun, drawn from behind as you hold it.
/// Everything is in a 1600x740 reference frame (a landscape phone screen)
/// whose centre is the aiming ring; the game view scales it by screen height
/// and keeps that centre on the ring, so the barrel always points at it.
class FpPose {
  const FpPose({
    required this.asset,
    required this.rect,
    required this.muzzle,
    required this.port,
    required this.pivot,
  });

  final String asset;

  /// Where the picture sits in the reference frame.
  final Rect rect;

  /// Where the muzzle, the ejection port and the hand are in that frame.
  final Offset muzzle;
  final Offset port;
  final Offset pivot;

  static const frame = Size(1600, 740);
  static const centre = Offset(800, 370);
}

/// How a gun looks, sounds and aims on this phone.
class GunLook {
  const GunLook({
    required this.asset,
    required this.accent,
    required this.kick,
    required this.flashSize,
    required this.hip,
    required this.ads,
    required this.sight,
    required this.zoom,
  });

  /// Side view, used for the gun buttons.
  final String asset;
  final Color accent;

  /// Recoil strength, 0-1.
  final double kick;

  /// Muzzle flash size in reference pixels.
  final double flashSize;

  /// Held at the hip, barrel pointing at the ring.
  final FpPose hip;

  /// Aiming down the sights. Null for a scope, which hides the gun.
  final FpPose? ads;
  final SightKind sight;

  /// Camera zoom when you scope in.
  final double zoom;

  String get shotSound => 'sounds/shot_${asset.split('/').last.replaceAll('.png', '')}.wav';
}

const _viperHip = FpPose(
  asset: 'assets/guns/fp/viper_hip.png',
  rect: Rect.fromLTWH(916.0, 436.0, 263.3, 304.0),
  muzzle: Offset(935.0, 488.0),
  port: Offset(1014.9, 507.1),
  pivot: Offset(1081.3, 782.4),
);
const _viperAds = FpPose(
  asset: 'assets/guns/fp/viper_ads.png',
  rect: Rect.fromLTWH(739.3, 350.0, 121.3, 390.0),
  muzzle: Offset(800.0, 420.5),
  port: Offset(828.4, 404.9),
  pivot: Offset(800.0, 727.4),
);
const _hornetHip = FpPose(
  asset: 'assets/guns/fp/hornet_hip.png',
  rect: Rect.fromLTWH(915.3, 393.3, 684.7, 346.7),
  muzzle: Offset(965.0, 492.0),
  port: Offset(1165.3, 569.2),
  pivot: Offset(1546.4, 1171.2),
);
const _hornetAds = FpPose(
  asset: 'assets/guns/fp/hornet_ads.png',
  rect: Rect.fromLTWH(626.0, 308.7, 348.0, 431.3),
  muzzle: Offset(800.0, 482.0),
  port: Offset(851.5, 550.1),
  pivot: Offset(800.0, 1497.8),
);
const _falconHip = FpPose(
  asset: 'assets/guns/fp/falcon_hip.png',
  rect: Rect.fromLTWH(948.7, 457.3, 596.0, 282.7),
  muzzle: Offset(965.0, 492.0),
  port: Offset(1346.3, 694.1),
  pivot: Offset(1602.9, 1186.2),
);
const _falconAds = FpPose(
  asset: 'assets/guns/fp/falcon_ads.png',
  rect: Rect.fromLTWH(634.0, 272.0, 332.0, 468.0),
  muzzle: Offset(800.0, 452.8),
  port: Offset(879.5, 610.7),
  pivot: Offset(800.0, 1718.6),
);
const _longbowHip = FpPose(
  asset: 'assets/guns/fp/longbow_hip.png',
  rect: Rect.fromLTWH(948.7, 470.0, 651.3, 270.0),
  muzzle: Offset(965.0, 490.0),
  port: Offset(1368.8, 715.8),
  pivot: Offset(1731.3, 1280.2),
);

const gunLooks = <String, GunLook>{
  'viper': GunLook(
    asset: 'assets/guns/viper.png',
    accent: Color(0xFF3DFFA0),
    kick: 0.75,
    flashSize: 70,
    hip: _viperHip,
    ads: _viperAds,
    sight: SightKind.iron,
    zoom: 1.25,
  ),
  'hornet': GunLook(
    asset: 'assets/guns/hornet.png',
    accent: Color(0xFFFF3D9A),
    kick: 0.35,
    flashSize: 55,
    hip: _hornetHip,
    ads: _hornetAds,
    sight: SightKind.redDot,
    zoom: 1.5,
  ),
  'falcon': GunLook(
    asset: 'assets/guns/falcon.png',
    accent: Color(0xFF22E4FF),
    kick: 0.55,
    flashSize: 85,
    hip: _falconHip,
    ads: _falconAds,
    sight: SightKind.holo,
    zoom: 2,
  ),
  'longbow': GunLook(
    asset: 'assets/guns/longbow.png',
    accent: Color(0xFFFFB340),
    kick: 1.0,
    flashSize: 120,
    hip: _longbowHip,
    ads: null,
    sight: SightKind.scope,
    zoom: 4,
  ),
};
