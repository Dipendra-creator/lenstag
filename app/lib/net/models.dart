import '../game/weapons.dart';
import '../vision/appearance.dart';
import '../vision/color_math.dart';

enum Phase { lobby, playing, ended }

class PlayerState {
  PlayerState.fromJson(Map<String, dynamic> j)
    : id = j['id'] as String,
      name = j['name'] as String,
      team = j['team'] as String,
      color = j['color'] == null ? null : Hsv.fromJson(j['color'] as Map<String, dynamic>),
      looks = Appearance.fromJson(j['looks']),
      connected = j['connected'] as bool? ?? true,
      shield = (j['shield'] as num).toInt(),
      frozenMs = (j['frozenMs'] as num).toInt(),
      weapon = j['weapon'] as String,
      mags = {for (final e in (j['mags'] as Map).entries) e.key as String: (e.value as num).toInt()},
      reserve = {for (final e in (j['reserve'] as Map).entries) e.key as String: (e.value as num).toInt()},
      reloadMs = (j['reloadMs'] as num).toInt(),
      switchMs = (j['switchMs'] as num? ?? 0).toInt(),
      pulses = (j['pulses'] as num).toInt(),
      hits = (j['hits'] as num).toInt(),
      headshots = (j['headshots'] as num? ?? 0).toInt(),
      tags = (j['tags'] as num).toInt(),
      frozenCount = (j['frozenCount'] as num).toInt(),
      suspect = j['suspect'] as bool? ?? false;

  final String id;
  final String name;
  final String team;
  final Hsv? color;

  /// How this player looks, from their scan. Only shared between the phones
  /// of a Wi-Fi game; the online server never has it.
  final Appearance? looks;
  final bool connected;
  final int shield;
  final int frozenMs;

  /// The gun in hand, and rounds left in each gun's magazine.
  final String weapon;
  final Map<String, int> mags;

  /// Spare rounds by calibre (9mm, 5.56mm, 7.62mm), shared by guns that use it.
  final Map<String, int> reserve;
  final int reloadMs;
  final int switchMs;
  final int pulses;
  final int hits;
  final int headshots;
  final int tags;
  final int frozenCount;
  final bool suspect;

  bool get frozen => frozenMs > 0;
  int get mag => mags[weapon] ?? 0;
  int spareFor(WeaponSpec w) => reserve[w.caliber] ?? 0;
  int get accuracy => pulses == 0 ? 0 : (100 * hits / pulses).round();
}

class RoomState {
  RoomState.fromJson(Map<String, dynamic> j)
    : code = j['code'] as String,
      hostId = j['hostId'] as String,
      scanOthers = j['scanOthers'] == true,
      phase = Phase.values.byName(j['phase'] as String),
      timeLeftMs = (j['timeLeftMs'] as num).toInt(),
      scoreRed = ((j['score'] as Map)['red'] as num).toInt(),
      scoreBlue = ((j['score'] as Map)['blue'] as num).toInt(),
      shieldMax = ((j['rules'] as Map)['shieldMax'] as num).toInt(),
      weapons = [
        for (final w in (j['rules'] as Map)['weapons'] as List) WeaponSpec.fromJson(w as Map<String, dynamic>),
      ],
      minConfidence = ((j['rules'] as Map)['minConfidence'] as num).toDouble(),
      players = [for (final p in j['players'] as List) PlayerState.fromJson(p as Map<String, dynamic>)];

  final String code;
  final String hostId;

  /// The phone running this Wi-Fi game can save a scan for another player.
  final bool scanOthers;
  final Phase phase;
  final int timeLeftMs;
  final int scoreRed;
  final int scoreBlue;
  final int shieldMax;
  final List<WeaponSpec> weapons;
  final double minConfidence;
  final List<PlayerState> players;

  WeaponSpec? weapon(String id) {
    for (final w in weapons) {
      if (w.id == id) return w;
    }
    return null;
  }

  PlayerState? player(String id) {
    for (final p in players) {
      if (p.id == id) return p;
    }
    return null;
  }
}

/// Short, friendly text for the server's refusal codes.
String reasonText(String reason) => switch (reason) {
  'no_such_room' => 'No room with that code.',
  'match_running' => 'That room is already playing.',
  'room_full' => 'That room is full.',
  'name_taken' => 'Someone in the room already has that name.',
  'bad_name' => 'Please enter a name.',
  'color_too_close' => 'Another player already has a very similar colour. Try a different item.',
  'color_too_dull' => 'Online games need a bright shirt or band. On Wi-Fi, any clothes work.',
  'need_both_teams' => 'Both teams need at least one player.',
  'colors_missing' => 'Everyone needs to scan themselves first.',
  'not_host' => 'Only the host can start.',
  'frozen' => 'You are frozen.',
  'reloading' => 'Reloading...',
  'switching' => 'Switching guns...',
  'empty' => 'Magazine empty.',
  'no_ammo' => 'No spare rounds for this gun.',
  'too_fast' => 'Too fast.',
  _ => reason.replaceAll('_', ' '),
};
