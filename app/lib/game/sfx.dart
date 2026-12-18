import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// The game's sound effects. Each sound has a small pool of players so rapid
/// fire can overlap. If sound fails to load, the game carries on silently.
class Sfx {
  final _pools = <String, AudioPool>{};
  bool _ready = false;

  static const _sounds = {
    'shot_viper': 3,
    'shot_hornet': 6,
    'shot_falcon': 5,
    'shot_longbow': 2,
    'empty': 2,
    'reload': 1,
    'switch': 1,
    'hit': 4,
    'headshot': 2,
    'hurt': 2,
    'frozen': 1,
  };

  Future<void> load() async {
    try {
      // Play alongside the person's music rather than stopping it.
      await AudioPlayer.global.setAudioContext(
        AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build(),
      );
      for (final e in _sounds.entries) {
        _pools[e.key] = await AudioPool.createFromAsset(
          path: 'sounds/${e.key}.wav',
          maxPlayers: e.value,
          playerMode: PlayerMode.lowLatency,
        );
      }
      _ready = true;
    } catch (e) {
      debugPrint('sound off: $e');
    }
  }

  void play(String name, {double volume = 1}) {
    if (!_ready) return;
    _pools[name]?.start(volume: volume).catchError((Object _) => () async {});
  }

  void shot(String weaponId) => play('shot_$weaponId', volume: weaponId == 'hornet' ? 0.8 : 1);

  Future<void> dispose() async {
    for (final p in _pools.values) {
      await p.dispose();
    }
    _pools.clear();
  }
}
