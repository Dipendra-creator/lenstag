import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'people.dart';

/// Where the camera picture and the people in it come from. One screen at a
/// time has it; opening it again takes it over cleanly.
abstract class CameraFeed {
  void Function(PeopleFrame frame)? onPeople;

  /// Something changed: the picture is ready, turned, or the camera stopped
  /// or came back.
  VoidCallback? onChange;

  /// Null until the picture is ready.
  Widget? get picture;

  /// The picture's width over its height, the right way up.
  double get aspect;

  /// Set while the camera has stopped and is being started again.
  bool get stopped;

  Future<void> open({required bool front, required bool detect});
  Future<void> close();

  /// Zooms, and returns the zoom the camera could do.
  Future<double> zoom(double wanted);

  /// Starts the camera again.
  Future<void> restart();

  /// The last camera events, for a player who wants to report a problem.
  Future<String> log();
}

/// Android: LensTag's own camera code (CameraEngine.kt).
class AndroidFeed extends CameraFeed {
  static const _calls = MethodChannel('lenstag/camera');
  static const _news = EventChannel('lenstag/camera/news');
  static final _feeds = <AndroidFeed>{};
  static StreamSubscription<Object?>? _listening;

  int? _session;
  int? _texture;
  double _w = 1280, _h = 720;
  int _turns = 0;
  bool _front = false, _ready = false;
  bool _closed = false;

  @override
  bool stopped = false;

  @override
  Future<void> open({required bool front, required bool detect}) async {
    _feeds.add(this);
    _listening ??= _news.receiveBroadcastStream().listen((e) {
      final m = e as Map<Object?, Object?>;
      for (final f in [..._feeds]) {
        f._hear(m);
      }
    });
    final r = await _calls.invokeMapMethod<String, Object?>('open', {'front': front, 'detect': detect});
    _session = r!['session'] as int;
    _texture = r['texture'] as int;
    // Closed while it was opening: give it back.
    if (_closed) return _shut();
    for (final m in _early) {
      _hear(m);
    }
    _early.clear();
    onChange?.call();
  }

  final _early = <Map<Object?, Object?>>[];

  void _hear(Map<Object?, Object?> m) {
    if (_closed) return;
    if (_session == null) {
      // News can overtake the answer to "open".
      if (_early.length < 20) _early.add(m);
      return;
    }
    if (m['session'] != _session) return;
    switch (m['t']) {
      case 'picture':
        _w = (m['w'] as int).toDouble();
        _h = (m['h'] as int).toDouble();
        _turns = m['turns'] as int;
        _upright = m['upright'] as bool;
        _front = m['front'] as bool;
        _ready = true;
        onChange?.call();
      case 'health':
        stopped = m['ok'] != true;
        onChange?.call();
      case 'people':
        onPeople?.call(PeopleFrame.fromNative(m));
    }
  }

  bool _upright = false;

  @override
  double get aspect => _w > _h ? _w / _h : _h / _w; // the game is played sideways

  @override
  Widget? get picture {
    if (_texture == null || !_ready) return null;
    // The buffer is as wide as the camera sensor gives it; an "upright" one
    // has already been turned to the phone's natural way up.
    Widget t = Texture(textureId: _texture!);
    t = SizedBox(width: _upright ? _h : _w, height: _upright ? _w : _h, child: t);
    t = RotatedBox(quarterTurns: _turns, child: t);
    // Selfies are shown as in a mirror.
    if (_front && !_upright) t = Transform.flip(flipX: true, child: t);
    return t;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _feeds.remove(this);
    await _shut();
  }

  Future<void> _shut() async {
    if (_session == null) return;
    // Only this session: a newer screen may have the camera already.
    await _calls.invokeMethod<void>('close', {'session': _session});
  }

  @override
  Future<double> zoom(double wanted) async => await _calls.invokeMethod<double>('zoom', {'value': wanted}) ?? 1;

  @override
  Future<void> restart() => _calls.invokeMethod('restart');

  @override
  Future<String> log() async => await _calls.invokeMethod<String>('log') ?? '';
}
