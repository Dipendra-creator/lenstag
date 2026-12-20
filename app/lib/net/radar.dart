// "Enemy nearby": a rough hint from Bluetooth signal strength between the
// phones in a game. Each game phone sends out a tiny Bluetooth beacon that
// says only "a LensTag player in room X" (both as short scrambled tags) and
// listens for the others. A stronger signal means closer, very roughly:
// bodies, walls and pockets change it a lot, so it is shown as hot or cold,
// never as a distance or a direction.

import 'dart:math' as math;

/// The beacon's 128-bit id starts with this, so phones can pick LensTag
/// beacons out of everything else around.
const radarPrefix = '4c547461-6700';

/// FNV-1a, 64-bit, as 16 hex digits. Turns a room code or player id into a
/// short tag that doesn't give the code or id away.
String fnvHex(String s) {
  var h = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  for (final b in s.codeUnits) {
    h = ((h ^ BigInt.from(b)) * prime) & mask;
  }
  return h.toRadixString(16).padLeft(16, '0');
}

String roomTag(String code) => fnvHex('room:${code.toUpperCase()}').substring(0, 8);
String playerTag(String playerId) => fnvHex('player:$playerId').substring(0, 12);

/// The beacon id for one player in one room:
/// 4c547461-6700-RRRR-RRRR-PPPPPPPPPPPP (R: room tag, P: player tag).
String radarUuid(String roomCode, String playerId) {
  final r = roomTag(roomCode);
  return '$radarPrefix-${r.substring(0, 4)}-${r.substring(4, 8)}-${playerTag(playerId)}';
}

/// Reads a beacon id back: the room and player tags, or null if it isn't a
/// LensTag beacon.
({String room, String player})? parseRadarUuid(String uuid) {
  final u = uuid.toLowerCase();
  if (!u.startsWith('$radarPrefix-') || u.length != 36) return null;
  final parts = u.split('-');
  if (parts.length != 5) return null;
  return (room: parts[2] + parts[3], player: parts[4]);
}

/// How close the nearest opponent seems.
enum Heat { none, far, near, close }

/// Signal strength to heat. Thresholds are rough; real phones will tell us
/// where they belong.
Heat heatFor(double rssi) {
  if (rssi >= -62) return Heat.close;
  if (rssi >= -74) return Heat.near;
  if (rssi >= -88) return Heat.far;
  return Heat.none;
}

/// Smooths each player's signal, forgets players not heard for a while, and
/// answers how hot the nearest opponent is.
class RadarBoard {
  RadarBoard({this.forgetAfter = const Duration(seconds: 6), DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  final Duration forgetAfter;
  final DateTime Function() _now;
  final _rssi = <String, double>{};
  final _seen = <String, DateTime>{};

  /// One reading from a beacon with [playerTag].
  void add(String playerTag, int rssi) {
    final old = _rssi[playerTag];
    // Signal strength jumps around a lot; lean on the running average.
    _rssi[playerTag] = old == null ? rssi.toDouble() : old * 0.7 + rssi * 0.3;
    _seen[playerTag] = _now();
  }

  /// The strongest smoothed signal among [tags] heard recently, or null.
  double? strongest(Iterable<String> tags) {
    final now = _now();
    double? best;
    for (final t in tags) {
      final at = _seen[t];
      if (at == null || now.difference(at) > forgetAfter) continue;
      final r = _rssi[t]!;
      best = best == null ? r : math.max(best, r);
    }
    return best;
  }

  Heat heat(Iterable<String> enemyTags) {
    final s = strongest(enemyTags);
    return s == null ? Heat.none : heatFor(s);
  }
}
