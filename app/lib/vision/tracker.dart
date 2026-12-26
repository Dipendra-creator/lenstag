import 'dart:async';
import 'dart:math' as math;

import 'appearance.dart';
import 'color_math.dart';
import 'people.dart';

/// Another player in the game, as the tracker needs to know them.
class Rival {
  const Rival(this.id, {required this.enemy, this.looks, this.color, this.frozen = false});
  final String id;
  final bool enemy;
  final Appearance? looks;
  final Hsv? color;
  final bool frozen;
}

/// One person followed from picture to picture.
class Track {
  Track._(this.number, this.box, this.person, this.seenAt);
  final int number;

  /// Where they are, smoothed a little so the frame on screen doesn't shake.
  Box box;
  SeenPerson person;
  DateTime seenAt;

  /// In how many pictures they were seen.
  int sightings = 1;

  /// How much they look like each player so far, 0 to 1.
  final likeness = <String, double>{};

  /// Which player this is, or null while unsure.
  String? playerId;
}

/// Someone under the ring.
class RingTarget {
  const RingTarget(this.playerId, this.part, this.confidence);
  final String playerId;
  final AimPart part;

  /// 0.6 to 1: how sure we are, for the referee.
  final double confidence;
}

class _RingMoment {
  const _RingMoment(this.at, this.target);
  final DateTime at;
  final RingTarget? target;
}

/// Follows the people the camera sees, works out which player each one is
/// from how they look, and says whether a shot landed on an opponent.
///
/// A person stays "locked" to a player once recognised, so one picture in odd
/// light or half behind a door doesn't lose them.
class PeopleTracker {
  PeopleTracker({this.forgetAfter = const Duration(milliseconds: 900)});

  final Duration forgetAfter;
  final tracks = <Track>[];
  final _moments = <_RingMoment>[];
  final _waiting = <({DateTime shotAt, Completer<RingTarget?> done})>[];
  int _next = 1;

  /// Everyone else in the game. Keep it up to date.
  List<Rival> rivals = const [];

  /// Who is under the ring in the newest picture, if it is an opponent.
  RingTarget? get onRing => _moments.isEmpty ? null : _moments.last.target;

  /// Whether any person at all is under the ring in the newest picture.
  bool personOnRing = false;

  /// The usual time between pictures. Slow phones look less often, so more
  /// time around a shot has to count for them.
  Duration gap = const Duration(milliseconds: 100);

  /// Takes in one picture's people. The ring is at the picture's middle.
  void add(PeopleFrame frame) {
    if (_moments.isNotEmpty) {
      final ms = frame.takenAt.difference(_moments.last.at).inMilliseconds;
      if (ms > 0 && ms < 2000) gap = Duration(milliseconds: (gap.inMilliseconds * 0.8 + ms * 0.2).round());
    }
    final free = {...tracks};
    for (final p in [...frame.people]..sort((a, b) => b.score.compareTo(a.score))) {
      // A close-up can cut a person off, so there "mostly inside" is enough.
      double fit(Track t) =>
          frame.closeUp ? math.max(t.box.overlap(p.box), t.box.cover(p.box) * 0.9) : t.box.overlap(p.box);
      Track? best;
      for (final t in free) {
        if (fit(t) >= 0.2 && (best == null || fit(t) > fit(best))) best = t;
      }
      // A player who ran, or a phone that turned fast: the nearest one of
      // about the same size, a body's width away at most.
      if (best == null) {
        for (final t in free) {
          final far = math.max((t.box.cx - p.box.cx).abs() * p.aspect, (t.box.cy - p.box.cy).abs());
          final size = p.box.height / math.max(1e-6, t.box.height);
          if (far < p.box.height * 0.6 && size > 0.6 && size < 1.7) best ??= t;
        }
      }
      if (best == null) {
        tracks.add(Track._(_next++, p.box, p, frame.takenAt).._learn(p, rivals));
        continue;
      }
      free.remove(best);
      final cut =
          frame.closeUp && (p.box.left < 0.255 || p.box.right > 0.745 || p.box.top < 0.255 || p.box.bottom > 0.745);
      if (!cut) best.box = best.box.towards(p.box, 0.65);
      best
        ..person = p
        ..seenAt = frame.takenAt
        ..sightings += 1;
      if (!cut) best._learn(p, rivals);
    }
    tracks.removeWhere((t) => frame.takenAt.difference(t.seenAt) > forgetAfter);
    _nameThem();
    _readRing(frame);
  }

  /// Decides which player each person is.
  void _nameThem() {
    final byId = {for (final r in rivals) r.id: r};
    final taken = <String>{};
    final order = [...tracks]..sort((a, b) => _best(b).compareTo(_best(a)));
    for (final t in order) {
      if (!byId.containsKey(t.playerId)) t.playerId = null;
      final open = [
        for (final e in t.likeness.entries)
          if (byId.containsKey(e.key) && !taken.contains(e.key)) e,
      ]..sort((a, b) => b.value.compareTo(a.value));
      if (open.isEmpty) {
        t.playerId = null;
        continue;
      }
      final top = open.first;
      if (rivals.length == 1) {
        // One opponent: a person in view is them, unless they look nothing like them.
        t.playerId = top.value >= 0.28 ? top.key : null;
      } else {
        final kept = t.playerId == null ? null : t.likeness[t.playerId];
        if (kept != null && !taken.contains(t.playerId) && kept >= 0.3 && top.value - kept < 0.08) {
          // Still them.
        } else {
          // Mixing up two opponents still hits an opponent, but a teammate
          // must not be taken for one.
          final other = open.where((e) => byId[e.key]!.enemy != byId[top.key]!.enemy).map((e) => e.value);
          final clear = other.isEmpty || top.value - other.first >= 0.03;
          t.playerId = top.value >= 0.38 && clear ? top.key : null;
        }
      }
      if (t.playerId != null) taken.add(t.playerId!);
    }
  }

  double _best(Track t) => t.likeness.isEmpty ? 0 : t.likeness.values.reduce(math.max);

  void _readRing(PeopleFrame frame) {
    personOnRing = false;
    RingTarget? target;
    var nearest = double.infinity;
    for (final t in tracks) {
      if (t.seenAt != frame.takenAt) continue;
      final part = t.person.partAt(0.5, 0.5);
      if (part == AimPart.none) continue;
      personOnRing = true;
      // Seen once can be a coat on a chair; twice is a person.
      if (t.sightings < 2 || t.playerId == null) continue;
      final r = rivals.where((r) => r.id == t.playerId).firstOrNull;
      if (r == null || !r.enemy || r.frozen) continue;
      final off = (t.person.box.cx - 0.5).abs();
      if (off >= nearest) continue;
      nearest = off;
      target = RingTarget(r.id, part, (0.62 + 0.38 * (t.likeness[r.id] ?? 0) * t.person.score).clamp(0.62, 1.0));
    }
    _moments.add(_RingMoment(frame.takenAt, target));
    _moments.removeWhere((m) => frame.takenAt.difference(m.at).inMilliseconds > 2000);
    for (final w in [..._waiting]) {
      if (frame.takenAt.isBefore(w.shotAt) && _around(w.shotAt) == null) continue;
      _waiting.remove(w);
      w.done.complete(_around(w.shotAt));
    }
  }

  RingTarget? _around(DateTime shotAt) {
    // Finding people takes a moment, so what the player saw when they pulled
    // the trigger is in the picture just before or just after it.
    final back = (gap.inMilliseconds * 1.3).clamp(300, 900);
    final ahead = (gap.inMilliseconds * 1.1).clamp(120, 600);
    for (final m in _moments.reversed) {
      final ms = m.at.difference(shotAt).inMilliseconds;
      if (ms <= ahead && ms >= -back && m.target != null) return m.target;
    }
    return null;
  }

  /// Who a shot fired at [shotAt] hit, or null for a miss. Answers at once
  /// when the ring was on an opponent just before, and otherwise waits for
  /// the picture from the moment of the shot.
  Future<RingTarget?> judge(DateTime shotAt, {Duration atMost = const Duration(milliseconds: 1000)}) {
    final now = _around(shotAt);
    if (now != null) return Future.value(now);
    final done = Completer<RingTarget?>();
    final wait = (shotAt: shotAt, done: done);
    _waiting.add(wait);
    return done.future.timeout(
      atMost,
      onTimeout: () {
        _waiting.remove(wait);
        return null;
      },
    );
  }

  void clear() {
    tracks.clear();
    _moments.clear();
    for (final w in _waiting) {
      w.done.complete(null);
    }
    _waiting.clear();
    personOnRing = false;
  }
}

extension on Track {
  /// Compares one more look with every player and leans the score that way.
  void _learn(SeenPerson p, List<Rival> rivals) {
    final looks = p.looks;
    for (final r in rivals) {
      double? like;
      if (looks != null && r.looks != null) like = appearanceSimilarity(looks, r.looks!);
      if (like == null && p.shirt != null && r.color != null && r.color!.s >= 0.25 && r.color!.v >= 0.2) {
        // Online games share only a shirt colour.
        final m = matchColor(p.shirt!, [ColorCandidate(r.id, r.color!)], maxHueDistance: 40);
        like = m == null ? 0.2 : 0.45 + 0.55 * m.score;
      }
      if (like == null && r.looks == null && r.color == null) like = 0.4;
      if (like == null) continue;
      final old = likeness[r.id];
      likeness[r.id] = old == null ? like : old * 0.75 + like * 0.25;
    }
  }
}
