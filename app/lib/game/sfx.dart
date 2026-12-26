import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// The game's sound effects. Each sound has a few players of its own, used in
/// turn, so rapid fire can overlap. The number never grows: up to 0.7 every
/// shot left a player behind, and after a few magazines that stopped the
/// camera. If sound fails to load, the game carries on silently.
class Sfx {
  final _players = <String, List<AudioPlayer>>{};
  final _turn = <String, int>{};
  bool _ready = false, _over = false;

  static const sounds = {
    'shot_viper': 3,
    'shot_hornet': 5,
    'shot_falcon': 5,
    'shot_longbow': 2,
    'empty': 1,
    'reload': 1,
    'switch': 1,
    'hit': 3,
    'headshot': 2,
    'hurt': 2,
    'frozen': 1,
  };

  /// How many players there are, for tests.
  @visibleForTesting
  int get count => _players.values.fold(0, (n, l) => n + l.length);

  Future<void> load() async {
    try {
      // Play alongside the person's music rather than stopping it.
      await AudioPlayer.global.setAudioContext(
        AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build(),
      );
      for (final e in sounds.entries) {
        for (var i = 0; i < e.value; i++) {
          if (_over) return;
          final p = AudioPlayer();
          (_players[e.key] ??= []).add(p);
          await p.setPlayerMode(PlayerMode.lowLatency);
          await p.setReleaseMode(ReleaseMode.stop);
          await p.setSource(AssetSource('sounds/${e.key}.wav'));
        }
      }
      _ready = true;
    } catch (e) {
      debugPrint('sound off: $e');
    }
  }

  void play(String name, {double volume = 1}) {
    final all = _players[name];
    if (!_ready || _over || all == null) return;
    final n = _turn[name] = ((_turn[name] ?? -1) + 1) % all.length;
    _start(all[n], volume);
  }

  Future<void> _start(AudioPlayer p, double volume) async {
    try {
      await p.stop();
      await p.setVolume(volume);
      await p.resume();
    } catch (_) {
      // A sound that won't play is no reason to stop the game.
    }
  }

  void shot(String weaponId) => play('shot_$weaponId', volume: weaponId == 'hornet' ? 0.8 : 1);

  Future<void> dispose() async {
    _over = true;
    final all = [for (final l in _players.values) ...l];
    _players.clear();
    for (final p in all) {
      await p.dispose().catchError((Object _) {});
    }
  }
}
