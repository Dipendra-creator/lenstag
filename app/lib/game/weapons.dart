import 'dart:ui' show Color, Offset, Size;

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

/// The art for each gun: the picture, where its muzzle is (as a fraction of
/// the picture), its glow colour and how hard it kicks.
class GunLook {
  const GunLook({
    required this.asset,
    required this.pixels,
    required this.muzzle,
    required this.accent,
    required this.widthShare,
    required this.kick,
    required this.flashSize,
  });

  final String asset;
  final Size pixels;
  final Offset muzzle;
  final Color accent;

  /// Width on screen as a share of the screen's width.
  final double widthShare;

  /// Recoil strength, 0-1.
  final double kick;

  /// Muzzle flash size in logical pixels.
  final double flashSize;

  String get shotSound => 'sounds/shot_${asset.split('/').last.replaceAll('.png', '')}.wav';
}

const gunLooks = <String, GunLook>{
  'viper': GunLook(
    asset: 'assets/guns/viper.png',
    pixels: Size(730, 490),
    muzzle: Offset(706 / 730, 148 / 490),
    accent: Color(0xFF3DFFA0),
    widthShare: 0.27,
    kick: 0.75,
    flashSize: 70,
  ),
  'hornet': GunLook(
    asset: 'assets/guns/hornet.png',
    pixels: Size(1130, 500),
    muzzle: Offset(1108 / 1130, 197 / 500),
    accent: Color(0xFFFF3D9A),
    widthShare: 0.37,
    kick: 0.35,
    flashSize: 55,
  ),
  'falcon': GunLook(
    asset: 'assets/guns/falcon.png',
    pixels: Size(1420, 490),
    muzzle: Offset(1400 / 1420, 190 / 490),
    accent: Color(0xFF22E4FF),
    widthShare: 0.44,
    kick: 0.55,
    flashSize: 85,
  ),
  'longbow': GunLook(
    asset: 'assets/guns/longbow.png',
    pixels: Size(1470, 430),
    muzzle: Offset(1452 / 1470, 193 / 430),
    accent: Color(0xFFFFB340),
    widthShare: 0.46,
    kick: 1.0,
    flashSize: 120,
  ),
};
