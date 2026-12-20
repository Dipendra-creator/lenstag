// Playing on one Wi-Fi: join the game a nearby phone is hosting, or host one.
// Used by the home screen; the room screen itself works the same either way.

import 'dart:async';
import 'dart:io';
import 'dart:math';

import '../net/game_client.dart';
import '../net/models.dart';
import 'lan.dart';
import 'local_server.dart';

/// A game this phone is in, ready for the room screen.
class WifiSeat {
  WifiSeat(this.client, {this.server, this.addresses = const [], this.hostName = ''});
  final GameClient client;

  /// Whose phone runs the game.
  final String hostName;

  /// Set when this phone is the host and runs the game.
  final LocalServer? server;

  /// This phone's Wi-Fi addresses, shown to the host.
  final List<InternetAddress> addresses;
  bool get hosting => server != null;

  Future<void> close() async {
    client.dispose();
    await server?.close();
  }
}

/// Why getting into a Wi-Fi game failed, in words for the player.
class WifiProblem implements Exception {
  WifiProblem(this.message);
  final String message;
  @override
  String toString() => message;
}

const noWifiText = 'Connect to Wi-Fi first (or to a phone hotspot), then try again.';

String cantReachText(String host) =>
    "Found $host's game but couldn't connect to it. The Wi-Fi may be stopping phones from "
    "talking to each other (common on guest and office Wi-Fi). Try a phone hotspot instead: "
    'one phone turns its hotspot on and everyone joins it.';

/// Joins [game]. If the name is taken there, adds a number ("Asha 2").
Future<WifiSeat> joinWifiGame(LanGame game, String name) async {
  final client = GameClient()..local = true;
  try {
    await client.connect(game.url);
  } catch (_) {
    client.dispose();
    throw WifiProblem(cantReachText(game.hostName));
  }
  for (var n = 1; n <= 9; n++) {
    final tryName = n == 1 ? name : _numbered(name, n);
    final reply = await client.join(game.code, tryName);
    if (reply == null) return WifiSeat(client, hostName: game.hostName);
    if (reply != reasonText('name_taken')) {
      client.dispose();
      throw WifiProblem(reply);
    }
  }
  client.dispose();
  throw WifiProblem(reasonText('name_taken'));
}

String _numbered(String name, int n) {
  final base = name.length > 17 ? name.substring(0, 17) : name;
  return '$base $n';
}

/// Starts a game on this phone and lets [node] announce it on the Wi-Fi.
Future<WifiSeat> hostWifiGame(LanNode node, String name, {int? roundMs}) async {
  final addresses = await lanAddresses();
  final LocalServer server;
  try {
    server = await LocalServer.start(roundMs: roundMs);
  } catch (_) {
    throw WifiProblem("Couldn't start a game on this phone. Close other apps that host games and try again.");
  }
  final client = GameClient()..local = true;
  try {
    await client.connect('ws://127.0.0.1:${server.port}');
    final problem = await client.create(name);
    if (problem != null) throw WifiProblem(problem);
  } catch (e) {
    client.dispose();
    await server.close();
    if (e is WifiProblem) rethrow;
    throw WifiProblem("Couldn't start a game on this phone.");
  }
  node.host(() {
    final room = server.room;
    return BeaconInfo(
      code: room?.code ?? '',
      port: server.port,
      hostName: name,
      players: room?.players.length ?? 0,
      phase: room?.phase ?? 'lobby',
    );
  });
  return WifiSeat(client, server: server, addresses: addresses, hostName: name);
}

/// The "Play on this Wi-Fi" button: join the best open game, or if there is
/// none after a short look, host one. Two phones pressing at the same moment
/// both wait a slightly different time, and if both still end up hosting, the
/// room screen moves the emptier one across (see [betterGameThan]).
Future<WifiSeat> playOnWifi(LanNode node, String name, {Random? random}) async {
  if ((await lanAddresses()).isEmpty) throw WifiProblem(noWifiText);
  final wait = Duration(milliseconds: 1800 + (random ?? Random()).nextInt(1200));
  final game = await node.waitForOpenGame(wait);
  if (game != null) return joinWifiGame(game, name);
  return hostWifiGame(node, name);
}

/// While this phone hosts a lobby with nobody else in it, another phone's open
/// game that "wins" means both hosted at once: this one should join that one.
LanGame? betterGameThan(LanNode node, WifiSeat seat) {
  final server = seat.server;
  final room = server?.room;
  if (server == null || room == null || room.phase != 'lobby' || room.players.length > 1) return null;
  final mine = LanGame(
    address: InternetAddress.loopbackIPv4,
    port: server.port,
    code: room.code,
    hostName: '',
    players: room.players.length,
    phase: room.phase,
    key: node.key,
    since: node.since,
    seenAt: DateTime.now(),
  );
  for (final g in node.games) {
    if (g.open && g.beats(mine)) return g;
  }
  return null;
}
