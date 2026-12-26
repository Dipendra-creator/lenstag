// The LensTag referee, in Dart, so one phone can run the game for everyone on
// the same Wi-Fi. It is a line-by-line port of server/src/game.ts and
// server/src/weapons.ts: same rules, same numbers, same messages. If you change
// one, change the other. (Wi-Fi games add one thing the server never sees:
// each player's appearance, so it stays on the game phones.)

import 'dart:convert';
import 'dart:math';

import '../vision/appearance.dart' show Appearance;

class RefWeapon {
  const RefWeapon({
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

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'kind': kind,
    'caliber': caliber,
    'damage': damage,
    'headMultiplier': headMultiplier,
    'magSize': magSize,
    'fireGapMs': fireGapMs,
    'auto': auto,
    'reloadMs': reloadMs,
  };
}

const refWeapons = <String, RefWeapon>{
  'viper': RefWeapon(
    id: 'viper',
    name: 'Viper P9',
    kind: 'Pistol',
    caliber: '9mm',
    damage: 18,
    headMultiplier: 2,
    magSize: 12,
    fireGapMs: 220,
    auto: false,
    reloadMs: 1400,
  ),
  'hornet': RefWeapon(
    id: 'hornet',
    name: 'Hornet SMG',
    kind: 'SMG',
    caliber: '9mm',
    damage: 12,
    headMultiplier: 1.5,
    magSize: 30,
    fireGapMs: 90,
    auto: true,
    reloadMs: 1900,
  ),
  'falcon': RefWeapon(
    id: 'falcon',
    name: 'Falcon AR',
    kind: 'Rifle',
    caliber: '5.56mm',
    damage: 22,
    headMultiplier: 1.75,
    magSize: 30,
    fireGapMs: 130,
    auto: true,
    reloadMs: 2300,
  ),
  'longbow': RefWeapon(
    id: 'longbow',
    name: 'Longbow',
    kind: 'Sniper',
    caliber: '7.62mm',
    damage: 65,
    headMultiplier: 2,
    magSize: 5,
    fireGapMs: 1300,
    auto: false,
    reloadMs: 3000,
  ),
};

const refWeaponOrder = ['viper', 'hornet', 'falcon', 'longbow'];
const refStartReserve = {'9mm': 90, '5.56mm': 90, '7.62mm': 15};

int damageFor(RefWeapon w, String part) => (w.damage * (part == 'head' ? w.headMultiplier : 1)).round();

class Rules {
  const Rules({
    this.maxPlayers = 8,
    this.shieldMax = 100,
    this.freezeMs = 10000,
    this.switchMs = 450,
    this.fireGapSlack = 0.6,
    this.roundMs = 5 * 60000,
    this.hitWindowMs = 1500,
    this.minConfidence = 0.6,
    this.suspectHitRate = 0.9,
    this.suspectMinPulses = 20,
  });
  final int maxPlayers;
  final int shieldMax;
  final int freezeMs;
  final int switchMs;
  final double fireGapSlack;
  final int roundMs;
  final int hitWindowMs;
  final double minConfidence;
  final double suspectHitRate;
  final int suspectMinPulses;
}

class RefHsv {
  RefHsv(this.h, this.s, this.v);
  final double h;
  final double s;
  final double v;
  Map<String, dynamic> toJson() => {'h': h, 's': s, 'v': v};
}

class RefPlayer {
  RefPlayer(this.id, this.token, this.name, this.team, this.shield);
  final String id;
  final String token;
  final String name;
  String team;
  RefHsv? color;

  /// How the player looks, from their scan (colour counts only). Kept in
  /// memory for this game and shared only with the phones in it.
  Map<String, dynamic>? looks;
  bool connected = true;
  int shield;
  int frozenUntil = 0;
  String weapon = 'falcon';
  Map<String, int> mags = _freshMags();
  Map<String, int> reserve = Map.of(refStartReserve);
  int reloadUntil = 0;
  int switchUntil = 0;
  int lastFireAt = 0;
  int pulses = 0;
  int hits = 0;
  int headshots = 0;
  int tags = 0;
  int frozenCount = 0;

  void freshLoadout() {
    weapon = 'falcon';
    mags = _freshMags();
    reserve = Map.of(refStartReserve);
  }
}

Map<String, int> _freshMags() => {for (final id in refWeaponOrder) id: refWeapons[id]!.magSize};

class _Pulse {
  _Pulse(this.id, this.shooterId, this.weapon, this.at);
  final int id;
  final String shooterId;
  final String weapon;
  final int at;
  bool used = false;
}

class RefRoom {
  RefRoom(this.code, this.createdAt);
  final String code;
  String hostId = '';
  String phase = 'lobby';
  final players = <String, RefPlayer>{};
  final _pulses = <int, _Pulse>{};
  int nextPulseId = 1;
  int startedAt = 0;
  int endsAt = 0;
  Map<String, int> score = {'red': 0, 'blue': 0};
  final int createdAt;
}

/// The answer to one request: ok, or a reason code the phone turns into text.
class RefResult {
  const RefResult.ok({this.room, this.player, this.pulseId, this.weapon, this.event}) : reason = null;
  const RefResult.fail(this.reason) : room = null, player = null, pulseId = null, weapon = null, event = null;
  final String? reason;
  final RefRoom? room;
  final RefPlayer? player;
  final int? pulseId;
  final String? weapon;
  final Map<String, dynamic>? event;
  bool get ok => reason == null;
}

const _codeLetters = 'ABCDEFGHJKMNPQRSTUVWXYZ';

class Referee {
  Referee({this.rules = const Rules(), int Function()? now, Random? random})
    : now = now ?? (() => DateTime.now().millisecondsSinceEpoch),
      _rand = random ?? Random.secure();

  final Rules rules;
  final int Function() now;
  final Random _rand;
  final rooms = <String, RefRoom>{};

  // ---------- rooms and players ----------

  RefResult createRoom(Object? name) {
    final clean = cleanName(name);
    if (clean.isEmpty) return const RefResult.fail('bad_name');
    final room = RefRoom(_newCode(), now());
    final player = _newPlayer(clean, 'red');
    room.hostId = player.id;
    room.players[player.id] = player;
    rooms[room.code] = room;
    return RefResult.ok(room: room, player: player);
  }

  RefResult joinRoom(String code, Object? name) {
    final room = rooms[code.toUpperCase()];
    if (room == null) return const RefResult.fail('no_such_room');
    if (room.phase != 'lobby') return const RefResult.fail('match_running');
    if (room.players.length >= rules.maxPlayers) return const RefResult.fail('room_full');
    final clean = cleanName(name);
    if (clean.isEmpty) return const RefResult.fail('bad_name');
    if (room.players.values.any((p) => p.name.toLowerCase() == clean.toLowerCase())) {
      return const RefResult.fail('name_taken');
    }
    final reds = room.players.values.where((p) => p.team == 'red').length;
    final team = reds <= room.players.length - reds ? 'red' : 'blue';
    final player = _newPlayer(clean, team);
    room.players[player.id] = player;
    return RefResult.ok(room: room, player: player);
  }

  RefResult resume(String code, String playerId, String token) {
    final room = rooms[code.toUpperCase()];
    final player = room?.players[playerId];
    if (room == null || player == null || player.token != token) return const RefResult.fail('bad_token');
    player.connected = true;
    return RefResult.ok(room: room, player: player);
  }

  void leave(RefRoom room, String playerId) {
    final player = room.players[playerId];
    if (player == null) return;
    if (room.phase == 'lobby') {
      room.players.remove(playerId);
      if (room.hostId == playerId) {
        if (room.players.isEmpty) {
          rooms.remove(room.code);
        } else {
          room.hostId = room.players.keys.first;
        }
      }
    } else {
      player.connected = false;
    }
  }

  RefResult setTeam(RefRoom room, String playerId, String team) {
    if (room.phase != 'lobby') return const RefResult.fail('match_running');
    final player = room.players[playerId];
    if (player == null) return const RefResult.fail('not_in_room');
    player.team = team;
    return const RefResult.ok();
  }

  /// Saves a player's scan. With [looks] (how they look, Wi-Fi games only)
  /// players are told apart by more than colour, so grey or black clothes
  /// and two players in similar colours are fine.
  ///
  /// [forId] is who was scanned, when it wasn't [playerId] themselves: a friend
  /// scanning you with their own phone saves your looks, not theirs.
  RefResult setColor(RefRoom room, String playerId, double h, double s, double v, {Object? looks, String? forId}) {
    if (room.phase != 'lobby') return const RefResult.fail('match_running');
    if (!room.players.containsKey(playerId)) return const RefResult.fail('not_in_room');
    final player = room.players[forId ?? playerId];
    if (player == null) return const RefResult.fail('not_in_room');
    final valid = h.isFinite && h >= 0 && h < 360 && s.isFinite && s >= 0 && s <= 1 && v.isFinite && v >= 0 && v <= 1;
    if (!valid) return const RefResult.fail('bad_color');
    final appearance = looks == null ? null : Appearance.fromJson(looks);
    if (looks != null && appearance == null) return const RefResult.fail('bad_looks');
    if (appearance == null) {
      if (s < 0.25 || v < 0.2) return const RefResult.fail('color_too_dull');
      for (final other in room.players.values) {
        if (other.id != player.id && other.color != null && hueDistance(other.color!.h, h) < 25) {
          return const RefResult.fail('color_too_close');
        }
      }
    }
    player.looks = appearance?.toJson();
    player.color = RefHsv((h * 10).round() / 10, (s * 100).round() / 100, (v * 100).round() / 100);
    return const RefResult.ok();
  }

  RefResult start(RefRoom room, String playerId, [int? roundMs]) {
    if (playerId != room.hostId) return const RefResult.fail('not_host');
    if (room.phase == 'playing') return const RefResult.fail('match_running');
    final players = room.players.values.toList();
    if (!players.any((p) => p.team == 'red') || !players.any((p) => p.team == 'blue')) {
      return const RefResult.fail('need_both_teams');
    }
    if (players.any((p) => p.color == null)) return const RefResult.fail('colors_missing');
    final t = now();
    room.phase = 'playing';
    room.startedAt = t;
    room.endsAt = t + (roundMs ?? rules.roundMs);
    room.score = {'red': 0, 'blue': 0};
    room._pulses.clear();
    for (final p in players) {
      p
        ..shield = rules.shieldMax
        ..frozenUntil = 0
        ..freshLoadout()
        ..reloadUntil = 0
        ..switchUntil = 0
        ..lastFireAt = 0
        ..pulses = 0
        ..hits = 0
        ..headshots = 0
        ..tags = 0
        ..frozenCount = 0;
    }
    return const RefResult.ok();
  }

  // ---------- the round ----------

  RefResult fire(RefRoom room, String playerId) {
    final t = now();
    if (tick(room)) return const RefResult.fail('match_over');
    if (room.phase != 'playing') return const RefResult.fail('not_playing');
    final p = room.players[playerId];
    if (p == null) return const RefResult.fail('not_in_room');
    _refresh(p, t);
    if (p.frozenUntil > t) return const RefResult.fail('frozen');
    if (p.switchUntil > t) return const RefResult.fail('switching');
    if (p.reloadUntil > t) return const RefResult.fail('reloading');
    final gun = refWeapons[p.weapon]!;
    if (p.mags[p.weapon]! <= 0) {
      if (p.reserve[gun.caliber]! > 0) p.reloadUntil = t + gun.reloadMs;
      return const RefResult.fail('empty');
    }
    if (p.lastFireAt != 0 && t - p.lastFireAt < gun.fireGapMs * rules.fireGapSlack) {
      return const RefResult.fail('too_fast');
    }
    p.mags[p.weapon] = p.mags[p.weapon]! - 1;
    p.lastFireAt = t;
    p.pulses += 1;
    if (p.mags[p.weapon] == 0 && p.reserve[gun.caliber]! > 0) p.reloadUntil = t + gun.reloadMs;
    final id = room.nextPulseId++;
    room._pulses[id] = _Pulse(id, playerId, p.weapon, t);
    room._pulses.removeWhere((_, pulse) => t - pulse.at > rules.hitWindowMs * 2);
    return RefResult.ok(pulseId: id, weapon: p.weapon);
  }

  RefResult reload(RefRoom room, String playerId) {
    final t = now();
    final p = room.players[playerId];
    if (p == null || room.phase != 'playing') return const RefResult.fail('not_playing');
    _refresh(p, t);
    if (p.frozenUntil > t) return const RefResult.fail('frozen');
    final gun = refWeapons[p.weapon]!;
    if (p.reloadUntil > t || p.mags[p.weapon] == gun.magSize) return const RefResult.fail('no_need');
    if (p.reserve[gun.caliber]! <= 0) return const RefResult.fail('no_ammo');
    p.reloadUntil = t + gun.reloadMs;
    return const RefResult.ok();
  }

  RefResult switchWeapon(RefRoom room, String playerId, Object? weapon) {
    final t = now();
    final p = room.players[playerId];
    if (p == null || room.phase != 'playing') return const RefResult.fail('not_playing');
    if (weapon is! String || !refWeapons.containsKey(weapon)) return const RefResult.fail('bad_weapon');
    _refresh(p, t);
    if (p.frozenUntil > t) return const RefResult.fail('frozen');
    if (p.weapon == weapon) return const RefResult.fail('no_need');
    p.weapon = weapon;
    p.reloadUntil = 0;
    p.switchUntil = t + rules.switchMs;
    return const RefResult.ok();
  }

  RefResult hit(RefRoom room, String shooterId, int pulseId, String targetId, double confidence, String part) {
    final t = now();
    if (tick(room)) return const RefResult.fail('match_over');
    if (room.phase != 'playing') return const RefResult.fail('not_playing');
    final pulse = room._pulses[pulseId];
    if (pulse == null || pulse.shooterId != shooterId) return const RefResult.fail('unknown_pulse');
    if (pulse.used) return const RefResult.fail('pulse_used');
    if (t - pulse.at > rules.hitWindowMs) return const RefResult.fail('pulse_expired');
    if (!(confidence >= rules.minConfidence && confidence <= 1)) return const RefResult.fail('low_confidence');
    if (part != 'body' && part != 'head') return const RefResult.fail('bad_part');
    final shooter = room.players[shooterId];
    final target = room.players[targetId];
    if (shooter == null || target == null) return const RefResult.fail('not_in_room');
    if (shooter.id == target.id) return const RefResult.fail('self_hit');
    if (shooter.team == target.team) return const RefResult.fail('friendly');
    _refresh(target, t);
    if (target.frozenUntil > t) return const RefResult.fail('target_frozen');

    pulse.used = true;
    shooter.hits += 1;
    if (part == 'head') shooter.headshots += 1;
    final damage = damageFor(refWeapons[pulse.weapon]!, part);
    target.shield = max(0, target.shield - damage);
    final frozen = target.shield == 0;
    if (frozen) {
      target.frozenUntil = t + rules.freezeMs;
      target.frozenCount += 1;
      shooter.tags += 1;
      room.score[shooter.team] = room.score[shooter.team]! + 1;
    }
    return RefResult.ok(
      event: {
        'shooterId': shooterId,
        'targetId': targetId,
        'weapon': pulse.weapon,
        'part': part,
        'damage': damage,
        'frozen': frozen,
        'targetShield': target.shield,
      },
    );
  }

  /// Ends the round when its time is up. Returns true if it just ended.
  bool tick(RefRoom room) {
    if (room.phase == 'playing' && now() >= room.endsAt) {
      room.phase = 'ended';
      return true;
    }
    return false;
  }

  void _refresh(RefPlayer p, int t) {
    if (p.frozenUntil != 0 && p.frozenUntil <= t) {
      p.frozenUntil = 0;
      p.shield = rules.shieldMax;
      p.freshLoadout();
      p.reloadUntil = 0;
    }
    if (p.reloadUntil != 0 && p.reloadUntil <= t) {
      p.reloadUntil = 0;
      final gun = refWeapons[p.weapon]!;
      final moved = min(gun.magSize - p.mags[p.weapon]!, p.reserve[gun.caliber]!);
      p.mags[p.weapon] = p.mags[p.weapon]! + moved;
      p.reserve[gun.caliber] = p.reserve[gun.caliber]! - moved;
    }
  }

  // ---------- what phones see ----------

  Map<String, dynamic> snapshot(RefRoom room) {
    final t = now();
    return {
      'code': room.code,
      'hostId': room.hostId,
      'scanOthers': true,
      'phase': room.phase,
      'timeLeftMs': room.phase == 'playing' ? max(0, room.endsAt - t) : 0,
      'score': Map.of(room.score),
      'rules': {
        'shieldMax': rules.shieldMax,
        'minConfidence': rules.minConfidence,
        'freezeMs': rules.freezeMs,
        'weapons': [for (final id in refWeaponOrder) refWeapons[id]!.toJson()],
      },
      'players': [for (final p in room.players.values) _publicPlayer(room, p, t)],
    };
  }

  Map<String, dynamic> _publicPlayer(RefRoom room, RefPlayer p, int t) {
    if (room.phase == 'playing') _refresh(p, t);
    return {
      'id': p.id,
      'name': p.name,
      'team': p.team,
      'color': p.color?.toJson(),
      if (p.looks != null) 'looks': p.looks,
      'connected': p.connected,
      'shield': p.shield,
      'frozenMs': max(0, p.frozenUntil - t),
      'weapon': p.weapon,
      'mags': Map.of(p.mags),
      'reserve': Map.of(p.reserve),
      'reloadMs': max(0, p.reloadUntil - t),
      'switchMs': max(0, p.switchUntil - t),
      'pulses': p.pulses,
      'hits': p.hits,
      'headshots': p.headshots,
      'tags': p.tags,
      'frozenCount': p.frozenCount,
      'suspect': p.pulses >= rules.suspectMinPulses && p.hits / p.pulses > rules.suspectHitRate,
    };
  }

  RefPlayer _newPlayer(String name, String team) =>
      RefPlayer(_hex(6), base64Url.encode(_bytes(18)).replaceAll('=', ''), name, team, rules.shieldMax);

  String _newCode() {
    for (;;) {
      final code = String.fromCharCodes(
        List.generate(4, (_) => _codeLetters.codeUnitAt(_rand.nextInt(_codeLetters.length))),
      );
      if (!rooms.containsKey(code)) return code;
    }
  }

  List<int> _bytes(int n) => List.generate(n, (_) => _rand.nextInt(256));
  String _hex(int n) => _bytes(n).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

String cleanName(Object? name) {
  if (name is! String) return '';
  final s = name.replaceAll(RegExp(r'[\u0000-\u001f<>]'), '').trim();
  return s.length > 20 ? s.substring(0, 20) : s;
}

double hueDistance(double a, double b) {
  final d = (a - b).abs() % 360;
  return d > 180 ? 360 - d : d;
}
