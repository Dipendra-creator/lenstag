// Throwaway: runs 0.7.0's own camera, scan switch and sound code for a while
// on an emulator and logs what happens. Not part of the game.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lenstag/game/sfx.dart';
import 'package:lenstag/vision/target_scanner.dart';
import 'package:lenstag/widgets/camera_fill.dart';

void log(String s) => print('DIAG $s'); // ignore: avoid_print

void main() {
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();
    FlutterError.onError = (d) => log('flutter-error ${d.exceptionAsString()}');
    runApp(const MaterialApp(home: Diag()));
  }, (e, s) => log('zone-error $e ${s.toString().split('\n').take(3).join(' | ')}'));
}

class Diag extends StatefulWidget {
  const Diag({super.key});
  @override
  State<Diag> createState() => _DiagState();
}

class _DiagState extends State<Diag> {
  TargetScanner? _s;
  int _frames = 0;

  @override
  void initState() {
    super.initState();
    _run();
  }

  TargetScanner _open({required bool front}) {
    final s = TargetScanner(front: front, scanMode: true)..addListener(_onReading);
    s.start();
    setState(() => _s = s);
    return s;
  }

  void _onReading() {
    _frames++;
    if (mounted) setState(() {});
  }

  void _close() {
    _s!.removeListener(_onReading);
    _s!.dispose();
  }

  Future<void> _run() async {
    await Future<void>.delayed(const Duration(seconds: 3));
    // 1. The scan screen's own switch: close one camera, open the other at once.
    var front = true;
    _open(front: front);
    await Future<void>.delayed(const Duration(seconds: 8));
    log('switch start frames=$_frames err=${_s!.error}');
    for (var i = 0; i < 10; i++) {
      _close();
      front = !front;
      _frames = 0;
      _open(front: front);
      await Future<void>.delayed(const Duration(seconds: 7));
      final early = _frames;
      _frames = 0;
      await Future<void>.delayed(const Duration(seconds: 2));
      log('switch $i front=$front first7s=$early next2s=$_frames err=${_s!.error}');
    }
    _close();
    await Future<void>.delayed(const Duration(seconds: 3));

    // 2. A long round: camera and pose running, automatic gun firing.
    final sfx = Sfx();
    await sfx.load();
    _open(front: false);
    final t0 = DateTime.now();
    var shots = 0;
    var worst = 0;
    var last = DateTime.now();
    Timer.periodic(const Duration(milliseconds: 100), (_) {
      final n = DateTime.now();
      final gap = n.difference(last).inMilliseconds;
      if (gap > worst) worst = gap;
      last = n;
    });
    Timer.periodic(const Duration(milliseconds: 130), (_) {
      if (DateTime.now().difference(t0).inSeconds % 10 < 6) {
        sfx.shot('falcon');
        shots++;
      }
    });
    _frames = 0;
    for (var i = 0; i < 60; i++) {
      await Future<void>.delayed(const Duration(seconds: 10));
      log('round t=${(i + 1) * 10}s frames=$_frames shots=$shots worstGapMs=$worst rssMB=${ProcessInfo.currentRss >> 20} err=${_s!.error}');
      _frames = 0;
      worst = 0;
    }
    log('END');
  }

  @override
  Widget build(BuildContext context) => Scaffold(body: CameraFill(controller: _s?.controller));
}
