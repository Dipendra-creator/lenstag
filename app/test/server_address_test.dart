import 'package:flutter_test/flutter_test.dart';
import 'package:lenstag/net/game_client.dart';

void main() {
  test('uses the LensTag server when nothing is saved', () {
    expect(defaultServerUrl, 'wss://lenstag.revvlabs.tech');
    expect(savedServerOrDefault(null), defaultServerUrl);
    expect(savedServerOrDefault('  '), defaultServerUrl);
  });

  test('replaces the old example address', () {
    expect(savedServerOrDefault('ws://192.168.1.10:8080'), defaultServerUrl);
  });

  test('keeps an address the player chose', () {
    expect(savedServerOrDefault('ws://10.0.0.5:8080'), 'ws://10.0.0.5:8080');
  });
}
