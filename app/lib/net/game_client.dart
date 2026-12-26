import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../vision/appearance.dart';
import '../vision/color_math.dart';
import 'models.dart';

/// The public LensTag server. Phones on different networks meet here.
const String defaultServerUrl = 'wss://lenstag.revvlabs.tech';

/// Something that happened in the room, for sounds, buzzes and flashes.
sealed class GameEvent {}

class TaggedEvent extends GameEvent {
  TaggedEvent({
    required this.shooterId,
    required this.targetId,
    required this.weapon,
    required this.headshot,
    required this.damage,
    required this.frozen,
    required this.targetShield,
  });
  final String shooterId;
  final String targetId;
  final String weapon;
  final bool headshot;
  final int damage;
  final bool frozen;
  final int targetShield;
}

class StartedEvent extends GameEvent {}

class EndedEvent extends GameEvent {}

class DeniedEvent extends GameEvent {
  DeniedEvent(this.action, this.reason);
  final String action;
  final String reason;
}

/// Talks to the LensTag server over one WebSocket. See server/PROTOCOL.md.
class GameClient extends ChangeNotifier {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  String serverUrl = '';

  /// True for a game hosted by a phone on this Wi-Fi. Only then is a
  /// player's appearance shared, and only with the other game phones.
  bool local = false;

  String? playerId;
  String? _token;
  String? code;
  RoomState? room;
  bool connected = false;

  /// True once the connection dropped and every try to get back in failed,
  /// for example when the phone hosting a Wi-Fi game left.
  bool lost = false;
  bool _leaving = false;
  int _retries = 0;

  final _events = StreamController<GameEvent>.broadcast();
  Stream<GameEvent> get events => _events.stream;

  final _waiters = <({bool Function(Map<String, dynamic>) match, Completer<Map<String, dynamic>> done})>[];

  PlayerState? get me => playerId == null ? null : room?.player(playerId!);
  bool get isHost => room != null && room!.hostId == playerId;

  Future<void> connect(String url) async {
    serverUrl = url;
    await _sub?.cancel();
    final ch = WebSocketChannel.connect(Uri.parse(url));
    await ch.ready.timeout(const Duration(seconds: 5));
    _channel = ch;
    connected = true;
    _sub = ch.stream.listen(_onMessage, onDone: _onDrop, onError: (_) => _onDrop());
    notifyListeners();
  }

  /// Hosts a new room. Returns null on success, or a reason to show.
  Future<String?> create(String name) => _enter({'t': 'create', 'name': name});

  Future<String?> join(String roomCode, String name) =>
      _enter({'t': 'join', 'code': roomCode.trim().toUpperCase(), 'name': name});

  Future<String?> _enter(Map<String, dynamic> msg) async {
    final reply = await _ask(msg, (m) => m['t'] == 'welcome' || m['t'] == 'denied');
    if (reply == null) return 'No answer from the server.';
    if (reply['t'] == 'denied') return reasonText(reply['reason'] as String);
    return null;
  }

  Future<String?> setTeam(String team) => _simple({'t': 'team', 'team': team});

  /// Saves this player's scan: their shirt colour and, in Wi-Fi games, how
  /// they look. The online server only ever gets the colour.
  ///
  /// [forId] is a friend you scanned. Their looks go to them, for every phone
  /// in a Wi-Fi game. In an online game, or one hosted by an older LensTag,
  /// they stay on this phone: enough for it to know whom you hit.
  Future<String?> setColor(Hsv c, {Appearance? looks, String? forId}) async {
    final friend = forId != null && forId != playerId;
    if (friend && !(local && (room?.scanOthers ?? false))) {
      if (looks == null) return 'Not enough of them was in view. Try again.';
      _seenHere[forId] = looks;
      notifyListeners();
      return null;
    }
    return _simple({
      't': 'color',
      ...c.toJson(),
      if (local && looks != null && !looks.isEmpty) 'looks': looks.toJson(),
      if (friend) 'for': forId,
    });
  }

  final _seenHere = <String, Appearance>{};

  /// How [p] looks: from this phone's own scan of them, or the shared one.
  Appearance? looksOf(PlayerState p) => _seenHere[p.id] ?? p.looks;
  Future<String?> start() => _simple({'t': 'start'}, ok: 'started');
  void reload() => _send({'t': 'reload'});
  void switchWeapon(String id) => _send({'t': 'weapon', 'weapon': id});

  int _seq = 0;

  /// Asks the server for a shot. Each shot is numbered, so several can be in
  /// flight at once (automatic guns). Returns the pulse id, or the reason the
  /// server refused it, or neither if no answer came.
  Future<({int? pulseId, String? refused})> fire() async {
    final seq = ++_seq;
    final reply = await _ask(
      {'t': 'fire', 'seq': seq},
      (m) => (m['t'] == 'fired' || (m['t'] == 'denied' && m['action'] == 'fire')) && m['seq'] == seq,
      timeout: const Duration(seconds: 1),
    );
    if (reply == null) return (pulseId: null, refused: null);
    if (reply['t'] != 'fired') return (pulseId: null, refused: reply['reason'] as String?);
    return (pulseId: (reply['pulseId'] as num).toInt(), refused: null);
  }

  void claimHit(int pulseId, String targetId, double confidence, {bool head = false}) => _send({
    't': 'hit',
    'pulseId': pulseId,
    'targetId': targetId,
    'confidence': double.parse(confidence.toStringAsFixed(3)),
    'part': head ? 'head' : 'body',
  });

  Future<void> leave() async {
    _leaving = true;
    _send({'t': 'leave'});
    await _sub?.cancel();
    await _channel?.sink.close();
    _channel = null;
    room = null;
    code = null;
    _seenHere.clear();
    playerId = null;
    _token = null;
    connected = false;
    _leaving = false;
    notifyListeners();
  }

  Future<String?> _simple(Map<String, dynamic> msg, {String ok = 'state'}) async {
    final reply = await _ask(msg, (m) => m['t'] == ok || (m['t'] == 'denied' && m['action'] == msg['t']));
    if (reply == null) return 'No answer from the server.';
    if (reply['t'] == 'denied') return reasonText(reply['reason'] as String);
    return null;
  }

  Future<Map<String, dynamic>?> _ask(
    Map<String, dynamic> msg,
    bool Function(Map<String, dynamic>) match, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final done = Completer<Map<String, dynamic>>();
    final waiter = (match: match, done: done);
    _waiters.add(waiter);
    _send(msg);
    try {
      return await done.future.timeout(timeout);
    } on TimeoutException {
      return null;
    } finally {
      _waiters.remove(waiter);
    }
  }

  void _send(Map<String, dynamic> msg) {
    _channel?.sink.add(jsonEncode(msg));
  }

  void _onMessage(dynamic raw) {
    final Map<String, dynamic> m;
    try {
      m = jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (m['t']) {
      case 'welcome':
        playerId = m['playerId'] as String;
        _token = m['token'] as String;
        code = m['code'] as String;
        _retries = 0;
      case 'state':
        room = RoomState.fromJson(m['room'] as Map<String, dynamic>);
        notifyListeners();
      case 'tagged':
        _events.add(
          TaggedEvent(
            shooterId: m['shooterId'] as String,
            targetId: m['targetId'] as String,
            weapon: m['weapon'] as String? ?? '',
            headshot: m['part'] == 'head',
            damage: (m['damage'] as num? ?? 0).toInt(),
            frozen: m['frozen'] as bool,
            targetShield: (m['targetShield'] as num).toInt(),
          ),
        );
      case 'started':
        _events.add(StartedEvent());
      case 'ended':
        _events.add(EndedEvent());
      case 'denied':
        // Shot refusals are answered to the shot itself; don't repeat them here.
        if (m['action'] != 'fire') {
          _events.add(DeniedEvent(m['action'] as String? ?? '', m['reason'] as String? ?? ''));
        }
    }
    for (final w in [..._waiters]) {
      if (!w.done.isCompleted && w.match(m)) w.done.complete(m);
    }
  }

  /// If the connection drops mid-game, try to get back in with our token.
  Future<void> _onDrop() async {
    connected = false;
    notifyListeners();
    if (_leaving || _token == null || code == null || playerId == null) return;
    while (_retries < 10 && !connected && !_leaving) {
      _retries++;
      await Future<void>.delayed(const Duration(seconds: 2));
      try {
        await connect(serverUrl);
        _send({'t': 'resume', 'code': code, 'playerId': playerId, 'token': _token});
      } catch (_) {}
    }
    if (!connected && !_leaving) {
      lost = true;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _leaving = true;
    _sub?.cancel();
    _channel?.sink.close();
    _events.close();
    super.dispose();
  }
}

/// The server address to show in the app: the saved one, unless nothing was
/// saved yet or it is the old example address, in which case the LensTag server.
String savedServerOrDefault(String? saved) {
  final s = saved?.trim() ?? '';
  if (s.isEmpty || s == 'ws://192.168.1.10:8080') return defaultServerUrl;
  return s;
}
