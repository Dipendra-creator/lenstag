// The scan and game screens with a pretend camera and a real game server on
// this machine: scan a friend, then shoot them in the leg.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lenstag/local/local_server.dart';
import 'package:lenstag/main.dart';
import 'package:lenstag/net/game_client.dart';
import 'package:lenstag/net/models.dart';
import 'package:lenstag/screens/calibrate_screen.dart';
import 'package:lenstag/screens/game_view.dart';
import 'package:lenstag/vision/people.dart';
import 'package:lenstag/vision/target_scanner.dart';
import 'package:material_ui/material_ui.dart';

import 'drawn_person.dart';

void main() {
  testWidgets('scan a friend, then a shot at their leg takes their shield down', (tester) async {
    tester.view.physicalSize = const Size(1600, 720);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    // No sound on this machine.
    for (final c in ['xyz.luan/audioplayers.global', 'xyz.luan/audioplayers.global/events', 'xyz.luan/audioplayers']) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        MethodChannel(c),
        (_) async => c.endsWith('events') ? null : throw PlatformException(code: 'off'),
      );
    }
    late LocalServer server;
    final a = GameClient()..local = true, b = GameClient()..local = true;
    Future<void> wait(int ms) => tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms))).then((_) {});

    await tester.runAsync(() async {
      server = await LocalServer.start(port: 0, phoneOnly: true);
      await a.connect('ws://127.0.0.1:${server.port}');
      await b.connect('ws://127.0.0.1:${server.port}');
      await a.create('Asha');
      await b.join(a.code!, 'Ben');
      final me = person(shirt: blueShirt);
      final looks = me.looks;
      await a.setColor(me.shirt!, looks: looks);
    });

    // Asha picks Ben's name and points her phone at him.
    final feeds = <bool, FakeFeed>{};
    await tester.pumpWidget(
      LensTagApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CalibrateScreen(
                  client: a,
                  makeScanner: (front) => TargetScanner(front: front, feed: feeds[front] = FakeFeed()),
                ),
              ),
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Scan Ben'));
    await tester.pump();
    expect(feeds[true]!.open_, isFalse, reason: 'the selfie camera is given back');
    expect(feeds[false]!.open_, isTrue);
    feeds[false]!.see([]);
    await tester.pump();
    expect(find.textContaining("Can't see a person"), findsOneWidget);
    for (var i = 0; i < 10; i++) {
      feeds[false]!.see([person(top: .1, height: .8)]);
      await tester.pump(const Duration(milliseconds: 80));
    }
    for (var i = 0; i < 20 && find.text('Got Ben!').evaluate().isEmpty; i++) {
      await wait(50);
      await tester.pump();
    }
    expect(find.text('Got Ben!'), findsOneWidget);
    expect(b.me!.looks, isNotNull);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    // The round.
    await tester.runAsync(() => a.start());
    expect(a.room!.phase, Phase.playing);
    final feed = FakeFeed();
    await tester.pumpWidget(
      LensTagApp(
        home: GameView(
          client: a,
          scanner: TargetScanner(feed: feed),
          backdrop: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pump();
    Future<void> shoot() async {
      final fire = find.text('FIRE');
      final g = await tester.startGesture(tester.getCenter(fire));
      await g.up();
      for (var i = 0; i < 12; i++) {
        await wait(40);
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    // The ring is on his shin: his feet are just below the middle.
    SeenPerson shin(double light) {
      final p = person(top: -.08, height: .65, light: light);
      return person(top: -.08, height: .65, light: light, x: .5 + p.box.width * .18);
    }

    for (final light in [.8, .9, .85]) {
      feed.see([shin(light)]);
      await tester.pump();
    }
    expect(find.text('BEN'), findsWidgets);
    await shoot();
    expect(b.me!.shield, 78, reason: 'a Falcon body hit is 22');

    // He has gone; the same shot now meets the wall.
    await wait(1000);
    for (var i = 0; i < 3; i++) {
      feed.see([]);
      await tester.pump();
    }
    final late = Future<void>.delayed(const Duration(milliseconds: 300), () => feed.see([]));
    await shoot();
    await tester.runAsync(() => late.timeout(const Duration(seconds: 1), onTimeout: () {}));
    expect(b.me!.shield, 78);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      a.dispose();
      b.dispose();
      await server.close();
    });
    await tester.pump(const Duration(seconds: 2));
  });
}
