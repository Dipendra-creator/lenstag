import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;

import 'camera_feed.dart';
import 'people.dart';
import 'plugin_feed.dart';
import 'tracker.dart';

/// The camera for one screen, and the people it sees. All on the phone:
/// pictures are never saved or sent anywhere.
class TargetScanner extends ChangeNotifier {
  TargetScanner({this.detect = true, this.front = false, @visibleForTesting CameraFeed? feed})
    : feed = feed ?? (Platform.isAndroid ? AndroidFeed() : PluginFeed());

  /// Whether to look for people. Practice needs only the picture.
  final bool detect;

  /// Use the selfie camera (to scan yourself).
  final bool front;

  final CameraFeed feed;
  final tracker = PeopleTracker();

  /// The newest picture's people.
  PeopleFrame? frame;

  /// Pictures looked at, for the scan screen to know a new one came.
  int looks = 0;
  String? error;
  bool _disposed = false;

  /// The zoom the camera is at now (1 = no zoom).
  double zoom = 1;

  /// The camera stopped and is being started again.
  bool get stopped => feed.stopped;

  Future<void> start() async {
    feed.onPeople = (f) {
      if (_disposed) return;
      frame = f;
      looks++;
      tracker.add(f);
      notifyListeners();
    };
    feed.onChange = () {
      if (!_disposed) notifyListeners();
    };
    try {
      await feed.open(front: front, detect: detect);
    } on PlatformException catch (e) {
      _fail(e.message ?? e.code);
    } catch (e) {
      _fail('$e');
    }
  }

  void _fail(String why) {
    if (_disposed) return;
    error = 'Camera problem: $why';
    notifyListeners();
  }

  /// Zooms the camera, for scoping in. People are looked for in the zoomed
  /// picture, so the centre of the screen is still where you aim.
  Future<void> setZoom(double wanted) async {
    if (_disposed || wanted == zoom) return;
    try {
      final z = await feed.zoom(wanted);
      if (_disposed) return;
      zoom = z;
      notifyListeners();
    } catch (_) {
      // Some cameras refuse zoom; the scope still works, just without it.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    feed.onPeople = null;
    feed.onChange = null;
    tracker.clear();
    feed.close().catchError((Object e) => debugPrint('camera close: $e'));
    super.dispose();
  }
}
