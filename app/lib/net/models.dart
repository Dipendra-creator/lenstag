import '../vision/color_math.dart';

enum Phase { lobby, playing, ended }

class PlayerState {
  PlayerState.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        name = j['name'] as String,
        team = j['team'] as String,
        color = j['color'] == null ? null : Hsv.fromJson(j['color'] as Map<String, dynamic>),
        connected = j['connected'] as bool? ?? true,
        shield = (j['shield'] as num).toInt(),
        frozenMs = (j['frozenMs'] as num).toInt(),
        ammo = (j['ammo'] as num).toInt(),
        reloadMs = (j['reloadMs'] as num).toInt(),
        pulses = (j['pulses'] as num).toInt(),
        hits = (j['hits'] as num).toInt(),
        tags = (j['tags'] as num).toInt(),
        frozenCount = (j['frozenCount'] as num).toInt(),
        suspect = j['suspect'] as bool? ?? false;

  final String id;
  final String name;
  final String team;
  final Hsv? color;
  final bool connected;
  final int shield;
  final int frozenMs;
  final int ammo;
  final int reloadMs;
  final int pulses;
  final int hits;
  final int tags;
  final int frozenCount;
  final bool suspect;

  bool get frozen => frozenMs > 0;
  int get accuracy => pulses == 0 ? 0 : (100 * hits / pulses).round();
}

class RoomState {
  RoomState.fromJson(Map<String, dynamic> j)
      : code = j['code'] as String,
        hostId = j['hostId'] as String,
        phase = Phase.values.byName(j['phase'] as String),
        timeLeftMs = (j['timeLeftMs'] as num).toInt(),
        scoreRed = ((j['score'] as Map)['red'] as num).toInt(),
        scoreBlue = ((j['score'] as Map)['blue'] as num).toInt(),
        shieldMax = ((j['rules'] as Map)['shieldMax'] as num).toInt(),
        magSize = ((j['rules'] as Map)['magSize'] as num).toInt(),
        minConfidence = ((j['rules'] as Map)['minConfidence'] as num).toDouble(),
        players = [
          for (final p in j['players'] as List) PlayerState.fromJson(p as Map<String, dynamic>),
        ];

  final String code;
  final String hostId;
  final Phase phase;
  final int timeLeftMs;
  final int scoreRed;
  final int scoreBlue;
  final int shieldMax;
  final int magSize;
  final double minConfidence;
  final List<PlayerState> players;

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
      'color_too_dull' => 'That colour is too grey or dark. Use something bright.',
      'need_both_teams' => 'Both teams need at least one player.',
      'colors_missing' => 'Everyone needs to scan their colour first.',
      'not_host' => 'Only the host can start.',
      'frozen' => 'You are frozen.',
      'reloading' => 'Reloading...',
      'empty' => 'Out of pulses. Reload!',
      'too_fast' => 'Too fast.',
      _ => reason.replaceAll('_', ' '),
    };
