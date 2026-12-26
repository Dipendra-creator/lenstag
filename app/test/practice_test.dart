// Practice against bots: where bots appear on screen, what the crosshair is
// on, and a whole practice round on a phone-only server.

import 'package:flutter_test/flutter_test.dart';
import 'package:lenstag/local/practice.dart';
import 'package:lenstag/net/radar.dart';
import 'package:lenstag/widgets/practice_field.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const screen = Size(900, 400);

  test('a bot straight ahead sits on the crosshair; its head counts as a headshot', () {
    final bot = PracticeBot(id: 'b', name: 'Bot Alpha', slot: 1, seed: 3);
    const t = 5.0, pace = 1.0;
    final placed = placeBots([bot], t: t, pace: pace, yaw: bot.yaw(t, pace), pitch: bot.pitch(t, pace), size: screen);
    final p = placed.single!;
    expect(p.centre.dx, closeTo(450, 0.01));
    expect(botUnderCrosshair(placed, screen)?.head, isFalse);

    // Tilt up until the head is on the centre.
    final up = placeBots(
      [bot],
      t: t,
      pace: pace,
      yaw: bot.yaw(t, pace),
      pitch: bot.pitch(t, pace) + (p.centre.dy - p.headCentre.dy) / (screen.width / fieldOfView),
      size: screen,
    );
    expect(botUnderCrosshair(up, screen)?.head, isTrue);
  });

  test('turning away misses, and frozen bots are skipped', () {
    final bot = PracticeBot(id: 'b', name: 'Bot Alpha', slot: 1, seed: 3);
    final ahead = placeBots([bot], t: 0, pace: 1, yaw: bot.yaw(0, 1), pitch: bot.pitch(0, 1), size: screen);
    expect(botUnderCrosshair(ahead, screen, skip: {'b'}), isNull);
    final away = placeBots([bot], t: 0, pace: 1, yaw: bot.yaw(0, 1) + 40, pitch: 0, size: screen);
    expect(botUnderCrosshair(away, screen), isNull);
    final behind = placeBots([bot], t: 0, pace: 1, yaw: bot.yaw(0, 1) + 180, pitch: 0, size: screen);
    expect(behind.single, isNull);
  });

  test('radar heat follows the nearest bot', () {
    expect(heatForDistance(4), Heat.close);
    expect(heatForDistance(8), Heat.near);
    expect(heatForDistance(14), Heat.far);
    expect(heatForDistance(null), Heat.none);
  });

  test('a practice round: bots join blue, you can hit them, they can hit you', () async {
    final s = await PracticeSession.start('Asha', botCount: 2);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final room = s.client.room!;
      expect(room.players.where((p) => p.team == 'blue').length, 2);
      expect(s.client.me!.team, 'red');

      await s.setBotCount(3);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(s.client.room!.players.length, 4);

      expect(await s.client.start(), isNull);
      final shot = await s.client.fire();
      expect(shot.pulseId, isNotNull);
      s.client.claimHit(shot.pulseId!, s.bots.first.id, 0.95, head: true);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(s.client.room!.player(s.bots.first.id)!.shield, lessThan(100));

      // Bots also fire by themselves, at random: right after such a shot this one's gun isn't ready yet and the
      // referee refuses, so ask again until one goes off.
      for (var i = 0; i < 20 && s.client.me!.shield >= 100; i++) {
        s.server.botShoot(s.room, s.bots[1].id, s.client.playerId!, hits: true);
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      expect(s.client.me!.shield, lessThan(100));
    } finally {
      await s.close();
    }
  });
}
