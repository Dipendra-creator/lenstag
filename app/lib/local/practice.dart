// Practice: play alone against bots on this phone. A game server runs inside
// the phone (nothing is shared on the Wi-Fi), the bots are players with no
// phone, and they stand around you in a made-up circle: turn the phone (or
// drag the screen) to find them. Hits, ammo, reloads, damage, freezing, the
// radar and the results all work as in a real game, so one person can test
// them without a second phone.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../net/game_client.dart';
import '../net/radar.dart';
import '../vision/color_math.dart';
import 'local_server.dart';
import 'referee.dart';

enum Difficulty { recruit, soldier, elite }

extension DifficultyText on Difficulty {
  String get label => switch (this) {
    Difficulty.recruit => 'Recruit',
    Difficulty.soldier => 'Soldier',
    Difficulty.elite => 'Elite',
  };

  /// Shots a bot tries per second while it can see you.
  double get shotsPerSecond => switch (this) {
    Difficulty.recruit => 0.25,
    Difficulty.soldier => 0.5,
    Difficulty.elite => 0.9,
  };

  /// Share of those shots that land.
  double get accuracy => switch (this) {
    Difficulty.recruit => 0.2,
    Difficulty.soldier => 0.35,
    Difficulty.elite => 0.5,
  };

  /// How fast bots move about, 1 = walking pace.
  double get pace => switch (this) {
    Difficulty.recruit => 0.6,
    Difficulty.soldier => 1.0,
    Difficulty.elite => 1.5,
  };
}

const practiceBotNames = ['Alpha', 'Bravo', 'Charlie', 'Delta'];
const practiceRoundMs = 2 * 60 * 1000;

/// Where one bot stands at time t (seconds): an angle around you (yaw, 0 is
/// where you faced when the round started, positive to the right), a little
/// up or down (pitch), and a distance in metres.
class PracticeBot {
  PracticeBot({required this.id, required this.name, required this.slot, required this.seed});
  final String id;
  final String name;
  final int slot;
  final int seed;

  late final _r = math.Random(seed);
  late final double _baseYaw = -60 + slot * 40 + _r.nextDouble() * 16 - 8;
  late final double _sway = 14 + _r.nextDouble() * 18;
  late final double _phase = _r.nextDouble() * math.pi * 2;
  late final double _speed = 0.18 + _r.nextDouble() * 0.12;

  double yaw(double t, double pace) => _baseYaw + _sway * math.sin(t * _speed * pace + _phase);
  double pitch(double t, double pace) => -2 + 1.2 * math.sin(t * 0.9 * pace + _phase);
  double distance(double t, double pace) => 9 + 5 * math.sin(t * 0.11 * pace + _phase * 1.3);
}

/// Radar heat from how near the nearest bot is.
Heat heatForDistance(double? metres) {
  if (metres == null) return Heat.none;
  if (metres < 6) return Heat.close;
  if (metres < 10) return Heat.near;
  if (metres < 16) return Heat.far;
  return Heat.none;
}

class PracticeSession extends ChangeNotifier {
  PracticeSession._(this.server, this.client, this.room);

  final LocalServer server;
  final GameClient client;
  final RefRoom room;
  final bots = <PracticeBot>[];
  Difficulty difficulty = Difficulty.soldier;
  final _clock = Stopwatch()..start();
  final _rand = math.Random();
  Timer? _ai;
  var _seed = 1;

  /// Seconds since practice began; bots move with it.
  double get t => _clock.elapsedMilliseconds / 1000;

  /// Starts practice for [name] with [botCount] bots on the other side.
  static Future<PracticeSession> start(String name, {int botCount = 2}) async {
    final server = await LocalServer.start(roundMs: practiceRoundMs, phoneOnly: true);
    final client = GameClient()..local = true;
    try {
      await client.connect('ws://127.0.0.1:${server.port}');
      final problem = await client.create(name);
      if (problem != null) throw StateError(problem);
      final room = server.room!;
      final session = PracticeSession._(server, client, room);
      // Practice skips the scan: a stand-in colour lets the round start.
      await client.setTeam('red');
      await client.setColor(const Hsv(28, 0.85, 0.85));
      await session.setBotCount(botCount);
      session._ai = Timer.periodic(const Duration(milliseconds: 500), (_) => session._think());
      return session;
    } catch (_) {
      client.dispose();
      await server.close();
      rethrow;
    }
  }

  Future<void> setBotCount(int n) async {
    n = n.clamp(1, practiceBotNames.length);
    if (room.phase == 'playing') return;
    while (bots.length > n) {
      server.removeBot(room, bots.removeLast().id);
    }
    while (bots.length < n) {
      final slot = bots.length;
      final p = server.addBot(room, 'Bot ${practiceBotNames[slot]}', 'blue', 190 + slot * 40.0);
      if (p == null) break;
      bots.add(PracticeBot(id: p.id, name: p.name, slot: slot, seed: _seed++));
    }
    notifyListeners();
  }

  void setDifficulty(Difficulty d) {
    difficulty = d;
    notifyListeners();
  }

  bool _frozen(String id) => (client.room?.player(id)?.frozenMs ?? 0) > 0;

  /// Bots that are in play right now (not frozen).
  Iterable<PracticeBot> get activeBots => bots.where((b) => !_frozen(b.id));

  /// How near the nearest active bot is, for the radar.
  Heat get heat {
    double? nearest;
    for (final b in activeBots) {
      final d = b.distance(t, difficulty.pace);
      nearest = nearest == null ? d : math.min(nearest, d);
    }
    return heatForDistance(nearest);
  }

  /// Each half second, every active bot may take a shot at you.
  void _think() {
    if (room.phase != 'playing') return;
    final me = client.playerId;
    if (me == null || _frozen(me)) return;
    for (final b in activeBots) {
      final d = b.distance(t, difficulty.pace);
      // Closer bots shoot more often.
      final chance = difficulty.shotsPerSecond * 0.5 * (12 / d).clamp(0.5, 1.6);
      if (_rand.nextDouble() > chance) continue;
      final hits = _rand.nextDouble() < difficulty.accuracy;
      server.botShoot(room, b.id, me, hits: hits, head: hits && _rand.nextDouble() < 0.12);
    }
  }

  Future<void> close() async {
    _ai?.cancel();
    client.dispose();
    await server.close();
  }
}
