// The game server, running on the host phone for a game on one Wi-Fi.
// It speaks exactly the same WebSocket messages as server/src/server.ts, so the
// rest of the app can't tell the two apart. See server/PROTOCOL.md.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'referee.dart';

/// Port the host phone tries first. If something else has it, any free port is
/// used; the Wi-Fi beacon tells the other phones which one.
const lanGamePort = 47800;

const _maxMsgsPerSec = 30;
const _maxMsgBytes = 2048;

class _Conn {
  _Conn(this.ws);
  final WebSocket ws;
  RefRoom? room;
  String? playerId;
  int budget = _maxMsgsPerSec;
  int budgetAt = DateTime.now().millisecondsSinceEpoch;
}

class LocalServer {
  LocalServer._(this._http, this.referee, this._roundMs);

  final HttpServer _http;
  final Referee referee;
  final int? _roundMs;
  final _conns = <_Conn>{};
  final _announced = <RefRoom, int>{};
  Timer? _ticker;

  int get port => _http.port;

  /// The room the host made, for the Wi-Fi beacon.
  RefRoom? get room => referee.rooms.isEmpty ? null : referee.rooms.values.first;

  /// Starts listening on every network the phone is on, or only inside the
  /// phone when [phoneOnly] (practice games).
  static Future<LocalServer> start({
    int port = lanGamePort,
    Referee? referee,
    int? roundMs,
    bool phoneOnly = false,
  }) async {
    final where = phoneOnly ? InternetAddress.loopbackIPv4 : InternetAddress.anyIPv4;
    HttpServer http;
    try {
      http = await HttpServer.bind(where, phoneOnly ? 0 : port);
    } on SocketException {
      http = await HttpServer.bind(where, 0);
    }
    final server = LocalServer._(http, referee ?? Referee(), roundMs);
    server._run();
    return server;
  }

  void _run() {
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final live = {for (final c in _conns) ?c.room};
      for (final room in live) {
        _checkEnd(room);
        if (room.phase == 'playing') _pushState(room);
      }
    });
    _http.listen((req) async {
      if (req.uri.path == '/health') {
        req.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'ok': true, 'rooms': referee.rooms.length, 'lenstag': true}));
        await req.response.close();
        return;
      }
      if (!WebSocketTransformer.isUpgradeRequest(req)) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      try {
        final ws = await WebSocketTransformer.upgrade(req);
        ws.pingInterval = const Duration(seconds: 5);
        _accept(ws);
      } catch (_) {}
    }, onError: (_) {});
  }

  void _accept(WebSocket ws) {
    final conn = _Conn(ws);
    _conns.add(conn);
    ws.listen(
      (data) {
        final t = DateTime.now().millisecondsSinceEpoch;
        if (t - conn.budgetAt >= 1000) {
          conn.budget = _maxMsgsPerSec;
          conn.budgetAt = t;
        }
        if (--conn.budget < 0) return;
        if (data is! String || data.length > _maxMsgBytes) return;
        Object? msg;
        try {
          msg = jsonDecode(data);
        } catch (_) {
          return _send(ws, {'t': 'error', 'reason': 'bad_json'});
        }
        if (msg is! Map<String, dynamic> || msg['t'] is! String) {
          return _send(ws, {'t': 'error', 'reason': 'bad_message'});
        }
        _handle(conn, msg);
      },
      onDone: () => _drop(conn),
      onError: (_) => _drop(conn),
      cancelOnError: true,
    );
  }

  void _drop(_Conn conn) {
    if (!_conns.remove(conn)) return;
    final room = conn.room;
    final id = conn.playerId;
    if (room != null && id != null) {
      referee.leave(room, id);
      if (referee.rooms.containsKey(room.code)) _pushState(room);
    }
  }

  void _send(WebSocket ws, Map<String, dynamic> msg) {
    if (ws.readyState == WebSocket.open) ws.add(jsonEncode(msg));
  }

  void _broadcast(RefRoom room, Map<String, dynamic> msg) {
    final text = jsonEncode(msg);
    for (final c in _conns) {
      if (c.room == room && c.ws.readyState == WebSocket.open) c.ws.add(text);
    }
  }

  void _pushState(RefRoom room) => _broadcast(room, {'t': 'state', 'room': referee.snapshot(room)});

  void _checkEnd(RefRoom room) {
    referee.tick(room);
    if (room.phase == 'ended' && _announced[room] != room.startedAt) {
      _announced[room] = room.startedAt;
      _broadcast(room, {'t': 'ended', 'score': room.score});
      _pushState(room);
    }
  }

  void _handle(_Conn conn, Map<String, dynamic> msg) {
    final ws = conn.ws;
    final type = msg['t'] as String;
    void deny(String reason) => _send(ws, {'t': 'denied', 'action': type, 'reason': reason});

    if (type == 'create' || type == 'join' || type == 'resume') {
      if (conn.room != null) return deny('already_in_room');
      final r = switch (type) {
        'create' => referee.createRoom(msg['name']),
        'join' => referee.joinRoom('${msg['code'] ?? ''}', msg['name']),
        _ => referee.resume('${msg['code'] ?? ''}', '${msg['playerId'] ?? ''}', '${msg['token'] ?? ''}'),
      };
      if (!r.ok) return deny(r.reason!);
      conn.room = r.room;
      conn.playerId = r.player!.id;
      _send(ws, {'t': 'welcome', 'code': r.room!.code, 'playerId': r.player!.id, 'token': r.player!.token});
      _pushState(r.room!);
      return;
    }

    final room = conn.room;
    final me = conn.playerId;
    if (room == null || me == null) return deny('not_in_room');
    try {
      _route(conn, msg, type, room, me, deny);
    } finally {
      _checkEnd(room);
    }
  }

  void _route(_Conn conn, Map<String, dynamic> msg, String type, RefRoom room, String me, void Function(String) deny) {
    final ws = conn.ws;
    double dbl(Object? v) => v is num ? v.toDouble() : double.nan;
    switch (type) {
      case 'team':
        final team = msg['team'];
        if (team != 'red' && team != 'blue') return deny('bad_team');
        final r = referee.setTeam(room, me, team as String);
        return r.ok ? _pushState(room) : deny(r.reason!);
      case 'color':
        final r = referee.setColor(
          room,
          me,
          dbl(msg['h']),
          dbl(msg['s']),
          dbl(msg['v']),
          looks: msg['looks'],
          forId: msg['for'] is String ? msg['for'] as String : null,
        );
        return r.ok ? _pushState(room) : deny(r.reason!);
      case 'start':
        final r = referee.start(room, me, _roundMs);
        if (!r.ok) return deny(r.reason!);
        _broadcast(room, {'t': 'started'});
        return _pushState(room);
      case 'fire':
        final seq = msg['seq'] is int ? msg['seq'] as int : null;
        final r = referee.fire(room, me);
        if (!r.ok) return _send(ws, {'t': 'denied', 'action': 'fire', 'reason': r.reason, 'seq': seq});
        _send(ws, {'t': 'fired', 'pulseId': r.pulseId, 'weapon': r.weapon, 'seq': seq});
        return _pushState(room);
      case 'weapon':
        final r = referee.switchWeapon(room, me, msg['weapon']);
        return r.ok ? _pushState(room) : deny(r.reason!);
      case 'reload':
        final r = referee.reload(room, me);
        return r.ok ? _pushState(room) : deny(r.reason!);
      case 'hit':
        final pulse = msg['pulseId'];
        final r = referee.hit(
          room,
          me,
          pulse is num ? pulse.toInt() : -1,
          '${msg['targetId'] ?? ''}',
          dbl(msg['confidence']),
          msg['part'] == 'head' ? 'head' : 'body',
        );
        if (!r.ok) return deny(r.reason!);
        _broadcast(room, {'t': 'tagged', ...r.event!});
        return _pushState(room);
      case 'leave':
        referee.leave(room, me);
        conn.room = null;
        conn.playerId = null;
        if (referee.rooms.containsKey(room.code)) _pushState(room);
        return _send(ws, {'t': 'left'});
      case 'ping':
        return _send(ws, {'t': 'pong', 'at': msg['at'], 'serverTime': DateTime.now().millisecondsSinceEpoch});
      default:
        return deny('unknown_type');
    }
  }

  // ---- Practice bots ----
  // Bots are players with no connection. These let the practice session act
  // for them through the same referee, and tell the real phone what happened.

  /// Adds a bot to [room] on [team], with a colour so the round can start.
  RefPlayer? addBot(RefRoom room, String name, String team, double hue) {
    final r = referee.joinRoom(room.code, name);
    final bot = r.player;
    if (bot == null) return null;
    referee.setTeam(room, bot.id, team);
    referee.setColor(room, bot.id, hue, 0.85, 0.85);
    _pushState(room);
    return bot;
  }

  /// Takes a bot out of the lobby.
  void removeBot(RefRoom room, String botId) {
    referee.leave(room, botId);
    _pushState(room);
  }

  /// A bot fires at [targetId]. If [hits], it claims the hit too. A bot with
  /// an empty magazine reloads instead.
  void botShoot(RefRoom room, String botId, String targetId, {required bool hits, bool head = false}) {
    final fired = referee.fire(room, botId);
    if (!fired.ok) {
      if (fired.reason == 'empty') referee.reload(room, botId);
      _checkEnd(room);
      return;
    }
    if (hits) {
      final r = referee.hit(room, botId, fired.pulseId!, targetId, 0.9, head ? 'head' : 'body');
      if (r.ok) _broadcast(room, {'t': 'tagged', ...r.event!});
    }
    _pushState(room);
    _checkEnd(room);
  }

  Future<void> close() async {
    _ticker?.cancel();
    for (final c in [..._conns]) {
      await c.ws.close(WebSocketStatus.goingAway).catchError((_) {});
    }
    _conns.clear();
    await _http.close(force: true);
  }
}
