import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'radar.dart';

/// Sends this phone's LensTag beacon and listens for the others in the same
/// room, for the "enemy nearby" hint. If Bluetooth is off, missing or not
/// allowed, it quietly stays [available] = false and the hint isn't shown.
class EnemyRadar extends ChangeNotifier {
  EnemyRadar({required this.roomCode, required this.myId, required this.others});
  final String roomCode;
  final String myId;

  /// Ids of the other players in the room.
  final List<String> others;

  final board = RadarBoard();
  bool available = false;
  bool _stopped = false;
  StreamSubscription<List<ScanResult>>? _sub;
  Timer? _tick;
  final _peripheral = FlutterBlePeripheral();

  late final String _room = roomTag(roomCode);

  Future<void> start() async {
    try {
      if (!await FlutterBluePlus.isSupported) return;
      // Advertising asks for the Bluetooth permissions on Android.
      await _peripheral.start(
        advertiseData: AdvertiseDataCore(serviceUuid: radarUuid(roomCode, myId)),
        androidSettings: const AndroidAdvertiseSettings(
          advertiseSettings: AdvertiseSettings(
            advertiseMode: AdvertiseMode.advertiseModeBalanced,
            txPowerLevel: AdvertiseTxPower.advertiseTxPowerMedium,
            connectable: false,
            timeout: 0,
          ),
        ),
      );
      if (_stopped) return await stop();
      _sub = FlutterBluePlus.onScanResults.listen(_onResults, onError: (_) {});
      // Listen only for this game's phones. Hearing every earbud and watch
      // around keeps the phone busy and warm for nothing.
      await FlutterBluePlus.startScan(
        withServices: [for (final id in others) Guid(radarUuid(roomCode, id))],
        continuousUpdates: true,
        removeIfGone: const Duration(seconds: 6),
        androidScanMode: AndroidScanMode.balanced,
      );
      if (_stopped) return await stop();
      available = true;
      // Redraw now and then so a player who walked away fades out.
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => notifyListeners());
      notifyListeners();
    } catch (e) {
      debugPrint('radar off: $e');
      available = false;
      notifyListeners();
    }
  }

  void _onResults(List<ScanResult> results) {
    for (final r in results) {
      for (final g in r.advertisementData.serviceUuids) {
        final tag = parseRadarUuid(g.str128);
        if (tag == null || tag.room != _room) continue;
        board.add(tag.player, r.rssi);
      }
    }
  }

  /// How hot the nearest of [enemyIds] (player ids) seems.
  Heat heatFor(Iterable<String> enemyIds) => board.heat(enemyIds.map(playerTag));

  Future<void> stop() async {
    _stopped = true;
    _tick?.cancel();
    await _sub?.cancel();
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {}
    try {
      await _peripheral.stop();
    } catch (_) {}
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
