// Playing on one Wi-Fi with no server: the referee that runs on the host phone,
// its WebSocket server, and the beacons phones use to find each other.
// These are plain `test`s (no widget binding) so real sockets on this machine
// can be used.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lenstag/local/lan.dart';
import 'package:lenstag/local/local_server.dart';
import 'package:lenstag/local/referee.dart';
import 'package:lenstag/local/wifi_play.dart';
import 'package:lenstag/net/game_client.dart';
import 'package:lenstag/vision/color_math.dart';

void main() {
  group('referee on the host phone', () {
    test('plays a headshot exactly like the server', () {
      var clock = 1000;
      final ref = Referee(now: () => clock);
      final a = ref.createRoom('Aarav');
      expect(a.ok, isTrue);
      final room = a.room!;
      expect(room.code, matches(RegExp(r'^[A-Z]{4}$')));
      expect(ref.joinRoom(room.code, 'aarav').reason, 'name_taken');
      final b = ref.joinRoom(room.code, 'Neha');
      expect(b.player!.team, 'blue');
      expect(ref.setColor(room, a.player!.id, 0, 0.8, 0.8).ok, isTrue);
      expect(ref.setColor(room, b.player!.id, 10, 0.8, 0.8).reason, 'color_too_close');
      expect(ref.setColor(room, b.player!.id, 200, 0.8, 0.8).ok, isTrue);
      expect(ref.start(room, b.player!.id).reason, 'not_host');
      expect(ref.start(room, a.player!.id).ok, isTrue);

      final shot = ref.fire(room, a.player!.id);
      expect(shot.weapon, 'falcon');
      final hit = ref.hit(room, a.player!.id, shot.pulseId!, b.player!.id, 0.9, 'head');
      expect(hit.event!['damage'], 39);
      expect(hit.event!['targetShield'], 61);
      expect(ref.hit(room, a.player!.id, shot.pulseId!, b.player!.id, 0.9, 'body').reason, 'pulse_used');

      clock += 5 * 60000;
      expect(ref.fire(room, a.player!.id).reason, 'match_over');
      expect(room.phase, 'ended');
    });

    test('two body hits from the Longbow (65 each) freeze a player and score', () {
      var clock = 0;
      final ref = Referee(now: () => clock);
      final room = ref.createRoom('A').room!;
      final a = room.players.values.first;
      final b = ref.joinRoom(room.code, 'B').player!;
      ref.setColor(room, a.id, 0, 0.8, 0.8);
      ref.setColor(room, b.id, 200, 0.8, 0.8);
      ref.start(room, a.id);
      clock += 1;
      expect(ref.switchWeapon(room, a.id, 'longbow').ok, isTrue);
      for (var i = 0; i < 1; i++) {
        clock += 2000;
        final s = ref.fire(room, a.id);
        expect(ref.hit(room, a.id, s.pulseId!, b.id, 0.9, 'body').event!['frozen'], isFalse);
      }
      clock += 2000;
      final s = ref.fire(room, a.id);
      final last = ref.hit(room, a.id, s.pulseId!, b.id, 0.9, 'body').event!;
      expect(last['frozen'], isTrue);
      expect(room.score['red'], 1);
      expect(ref.snapshot(room)['players'][1]['frozenMs'], 10000);
    });
  });

  group('game server on the host phone', () {
    test('two phones join, start and tag over WebSockets', () async {
      final server = await LocalServer.start(port: 0);
      final a = GameClient();
      final b = GameClient();
      try {
        await a.connect('ws://127.0.0.1:${server.port}');
        await b.connect('ws://127.0.0.1:${server.port}');
        expect(await a.create('Aarav'), isNull);
        expect(await b.join(a.code!, 'Neha'), isNull);
        expect(await a.setColor(const Hsv(0, 0.8, 0.8)), isNull);
        expect(await b.setColor(const Hsv(200, 0.8, 0.8)), isNull);
        expect(await b.start(), 'Only the host can start.');

        final started = b.events.firstWhere((e) => e is StartedEvent);
        expect(await a.start(), isNull);
        await started.timeout(const Duration(seconds: 2));

        final shot = await a.fire();
        expect(shot.pulseId, isNotNull);
        final tagged = b.events.firstWhere((e) => e is TaggedEvent).timeout(const Duration(seconds: 2));
        a.claimHit(shot.pulseId!, b.playerId!, 0.9, head: true);
        final event = await tagged as TaggedEvent;
        expect(event.damage, 39);
        expect(event.headshot, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(b.me!.shield, 61);
        expect(server.room!.players.length, 2);
      } finally {
        a.dispose();
        b.dispose();
        await server.close();
      }
    });
  });

  group('finding games on the Wi-Fi', () {
    // Two "phones" on one machine: each listens on its own port and sends to the other's.
    Future<(LanNode, LanNode)> pair() async {
      final loop = InternetAddress.loopbackIPv4;
      final a = await LanNode.open(listenPort: 47911, targets: [(address: loop, port: 47912)]);
      final b = await LanNode.open(listenPort: 47912, targets: [(address: loop, port: 47911)]);
      return (a, b);
    }

    test('a phone sees a hosted game within a couple of seconds and joins it', () async {
      final (hostNode, joinNode) = await pair();
      WifiSeat? host;
      WifiSeat? guest;
      try {
        host = await hostWifiGame(hostNode, 'Asha');
        final found = await joinNode.waitForOpenGame(const Duration(seconds: 3));
        expect(found, isNotNull);
        expect(found!.hostName, 'Asha');
        expect(found.code, host.client.code);
        expect(found.port, host.server!.port);

        // Same name as the host: they get a number instead of a refusal.
        guest = await joinWifiGame(found, 'asha');
        await Future<void>.delayed(const Duration(milliseconds: 150));
        final names = guest.client.room!.players.map((p) => p.name).toList();
        expect(names, containsAll(['Asha', 'asha 2']));
        expect(guest.hostName, 'Asha');

        // The beacon keeps the count current.
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        expect(joinNode.games.single.players, 2);
      } finally {
        await guest?.close();
        await host?.close();
        await hostNode.close();
        await joinNode.close();
      }
    });

    test('when two phones host at once, the later one moves to the other game', () async {
      final (nodeA, nodeB) = await pair();
      WifiSeat? a;
      WifiSeat? b;
      try {
        a = await hostWifiGame(nodeA, 'A');
        b = await hostWifiGame(nodeB, 'B');
        await Future<void>.delayed(const Duration(milliseconds: 2000));
        final moveA = betterGameThan(nodeA, a);
        final moveB = betterGameThan(nodeB, b);
        // Exactly one of them should move, to the other's game.
        expect((moveA == null) != (moveB == null), isTrue);
        final mover = moveA ?? moveB!;
        expect(mover.code, moveA != null ? b.client.code : a.client.code);
      } finally {
        await a?.close();
        await b?.close();
        await nodeA.close();
        await nodeB.close();
      }
    });

    test('a game that cannot be reached gives a clear Wi-Fi message', () async {
      final ghost = LanGame(
        address: InternetAddress.loopbackIPv4,
        port: 1,
        code: 'ABCD',
        hostName: 'Ravi',
        players: 1,
        phase: 'lobby',
        key: 'x',
        since: 0,
        seenAt: DateTime.now(),
      );
      await expectLater(
        joinWifiGame(ghost, 'Me'),
        throwsA(isA<WifiProblem>().having((p) => p.message, 'message', contains('phone hotspot'))),
      );
    });
  });
}
