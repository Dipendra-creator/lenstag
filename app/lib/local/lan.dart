// Finding LensTag games on the same Wi-Fi, with no server and no room code.
//
// A phone hosting a game shouts a small "beacon" (a UDP broadcast) about once a
// second: the room code, the port its game runs on, the host's name and how many
// players are in. Phones that are looking listen for beacons, and also shout a
// "probe" that hosts answer straight away, so a game turns up within a second.
// Everything here is plain Dart sockets, so it needs no extra plugin.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';

/// UDP port for beacons and probes.
const lanBeaconPort = 47801;

/// A game some phone on this network is hosting.
class LanGame {
  LanGame({
    required this.address,
    required this.port,
    required this.code,
    required this.hostName,
    required this.players,
    required this.phase,
    required this.key,
    required this.since,
    required this.seenAt,
  });

  final InternetAddress address;
  final int port;
  final String code;
  final String hostName;
  final int players;
  final String phase;

  /// Random id of the hosting phone, so a phone can ignore its own beacon.
  final String key;

  /// When the host made the game (its clock). Older games win a tie.
  final int since;
  final DateTime seenAt;

  String get url => 'ws://${address.address}:$port';
  bool get open => phase == 'lobby';

  /// When two phones both start hosting at the same moment, the one that
  /// "wins" here keeps hosting and the other joins it.
  bool beats(LanGame other) {
    if (players != other.players) return players > other.players;
    if (since != other.since) return since < other.since;
    return key.compareTo(other.key) < 0;
  }
}

/// What the host puts in its beacon.
class BeaconInfo {
  const BeaconInfo({
    required this.code,
    required this.port,
    required this.hostName,
    required this.players,
    required this.phase,
  });
  final String code;
  final int port;
  final String hostName;
  final int players;
  final String phase;
}

/// One UDP socket that listens for games and, when hosting, announces one.
class LanNode {
  LanNode._(this._socket, this._targets, this.key, this.since);

  final RawDatagramSocket _socket;
  final List<({InternetAddress address, int port})> _targets;
  final String key;

  /// When this phone opened the node; goes in its beacons.
  final int since;

  /// While true and not hosting, stop asking around (for example mid-game).
  bool quiet = false;
  final _games = <String, LanGame>{};
  final _changes = StreamController<List<LanGame>>.broadcast();
  Timer? _timer;
  BeaconInfo Function()? _hosting;

  /// Every game heard in the last few seconds, best first. Our own is left out.
  List<LanGame> get games {
    final cutoff = DateTime.now().subtract(const Duration(seconds: 4));
    _games.removeWhere((_, g) => g.seenAt.isBefore(cutoff));
    final list = _games.values.toList()..sort((a, b) => a.beats(b) ? -1 : 1);
    return list;
  }

  Stream<List<LanGame>> get changes => _changes.stream;

  /// Opens the socket. [listenPort] and [targets] can be changed for tests on
  /// one machine; on a phone the defaults are right.
  static Future<LanNode> open({
    int listenPort = lanBeaconPort,
    List<({InternetAddress address, int port})>? targets,
  }) async {
    await lanMulticastLock(true);
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, listenPort, reuseAddress: true);
    socket.broadcastEnabled = true;
    final rand = Random.secure();
    final key = List.generate(8, (_) => rand.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final node = LanNode._(socket, targets ?? await _broadcastTargets(), key, DateTime.now().millisecondsSinceEpoch);
    socket.listen(node._onEvent, onError: (_) {});
    node._timer = Timer.periodic(const Duration(milliseconds: 900), (_) => node._tick());
    node._probe();
    return node;
  }

  /// Start (or stop, with null) announcing a game. [info] is read each beacon,
  /// so the player count stays current.
  void host(BeaconInfo Function()? info) {
    _hosting = info;
    if (info != null) _beacon();
  }

  void _tick() {
    if (_hosting != null) {
      _beacon();
    } else if (!quiet) {
      _probe();
    }
    _changes.add(games);
  }

  void _probe() => _sendAll({'lt': 1, 'probe': true, 'key': key});

  void _beacon([InternetAddress? to, int? port]) {
    final info = _hosting?.call();
    if (info == null) return;
    final msg = {
      'lt': 1,
      'code': info.code,
      'port': info.port,
      'host': info.hostName,
      'players': info.players,
      'phase': info.phase,
      'key': key,
      'since': since,
    };
    if (to != null) {
      _sendTo(msg, to, port ?? lanBeaconPort);
    } else {
      _sendAll(msg);
    }
  }

  void _sendAll(Map<String, dynamic> msg) {
    for (final t in _targets) {
      _sendTo(msg, t.address, t.port);
    }
  }

  void _sendTo(Map<String, dynamic> msg, InternetAddress to, int port) {
    try {
      _socket.send(utf8.encode(jsonEncode(msg)), to, port);
    } catch (_) {
      // A network can vanish (Wi-Fi off); the next tick tries again.
    }
  }

  void _onEvent(RawSocketEvent e) {
    if (e != RawSocketEvent.read) return;
    Datagram? d;
    while ((d = _socket.receive()) != null) {
      _onDatagram(d!);
    }
  }

  void _onDatagram(Datagram d) {
    if (d.data.length > 1024) return;
    Object? msg;
    try {
      msg = jsonDecode(utf8.decode(d.data));
    } catch (_) {
      return;
    }
    if (msg is! Map || msg['lt'] != 1 || msg['key'] == key) return;
    if (msg['probe'] == true) {
      // Someone is looking: answer them directly.
      _beacon(d.address, d.port);
      return;
    }
    final code = msg['code'];
    final port = msg['port'];
    if (code is! String || port is! int || port <= 0 || port > 65535) return;
    final game = LanGame(
      address: d.address,
      port: port,
      code: code,
      hostName: msg['host'] is String ? msg['host'] as String : '?',
      players: msg['players'] is int ? msg['players'] as int : 0,
      phase: msg['phase'] is String ? msg['phase'] as String : 'lobby',
      key: msg['key'] is String ? msg['key'] as String : '',
      since: msg['since'] is int ? msg['since'] as int : 0,
      seenAt: DateTime.now(),
    );
    final isNew = !_games.containsKey(game.key);
    _games[game.key] = game;
    if (isNew) _changes.add(games);
  }

  /// Waits up to [timeout] for an open game (still in its lobby).
  Future<LanGame?> waitForOpenGame(Duration timeout) async {
    LanGame? pick() {
      for (final g in games) {
        if (g.open) return g;
      }
      return null;
    }

    final now = pick();
    if (now != null) return now;
    _probe();
    try {
      return await changes.map((_) => pick()).firstWhere((g) => g != null).timeout(timeout);
    } on TimeoutException {
      return null;
    } on StateError {
      return null;
    }
  }

  Future<void> close() async {
    _timer?.cancel();
    _hosting = null;
    _socket.close();
    await _changes.close();
    await lanMulticastLock(false);
  }
}

/// This phone's Wi-Fi (or hotspot) addresses on a private network.
Future<List<InternetAddress>> lanAddresses() async {
  try {
    final list = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
    return [
      for (final i in list)
        for (final a in i.addresses)
          if (_isPrivate(a)) a,
    ];
  } catch (_) {
    return const [];
  }
}

bool _isPrivate(InternetAddress a) {
  final b = a.rawAddress;
  if (b.length != 4) return false;
  return b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) || (b[0] == 192 && b[1] == 168);
}

/// The everyone-on-this-network address, plus the x.y.z.255 address of each
/// network the phone is on (some routers only pass that one).
Future<List<({InternetAddress address, int port})>> _broadcastTargets() async {
  final out = <({InternetAddress address, int port})>[
    (address: InternetAddress('255.255.255.255'), port: lanBeaconPort),
  ];
  for (final a in await lanAddresses()) {
    final b = a.rawAddress;
    out.add((address: InternetAddress('${b[0]}.${b[1]}.${b[2]}.255'), port: lanBeaconPort));
  }
  return out;
}

const _channel = MethodChannel('lenstag/lan');

/// Android drops broadcast packets to save battery unless an app holds a
/// "multicast lock". Holding it only while looking for or hosting a game.
Future<void> lanMulticastLock(bool on) async {
  try {
    await _channel.invokeMethod<bool>(on ? 'acquire' : 'release');
  } catch (_) {
    // Not on Android, or in tests: nothing to do.
  }
}
