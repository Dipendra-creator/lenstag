// Throwaway: runs the new camera, people finder and sounds on an emulator.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lenstag/game/sfx.dart';
import 'package:lenstag/vision/people.dart';
import 'package:lenstag/vision/target_scanner.dart';
import 'package:lenstag/widgets/camera_fill.dart';
import 'package:lenstag/widgets/people_marks.dart';

void log(String s) => print('DIAG $s'); // ignore: avoid_print

void main() {
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    FlutterError.onError = (d) => log('flutter-error ${d.exceptionAsString()}');
    runApp(const MaterialApp(home: Diag()));
  }, (e, s) => log('zone-error $e'));
}

class Diag extends StatefulWidget {
  const Diag({super.key});
  @override
  State<Diag> createState() => _DiagState();
}

class _DiagState extends State<Diag> {
  TargetScanner? _s;
  int _frames = 0, _people = 0;
  String _last = '';

  @override
  void initState() {
    super.initState();
    _run();
  }

  void _open({required bool front}) {
    final s = TargetScanner(front: front)..addListener(_onReading);
    s.start();
    setState(() => _s = s);
  }

  int _looks = 0;
  void _onReading() {
    if (_s!.looks != _looks) {
      _looks = _s!.looks;
      _frames++;
      final f = _s!.frame;
      if (f == null) return;
      _people += f.people.length;
      if (f.people.isNotEmpty) {
        final p = f.people.first;
        _last = '${p.score.toStringAsFixed(2)} [${[p.box.left, p.box.top, p.box.right, p.box.bottom].map((v) => v.toStringAsFixed(2)).join(' ')}] masked=${p.masked} closeUp=${f.closeUp}';
      }
    }
    if (mounted) setState(() {});
  }

  void _close() {
    _s!.removeListener(_onReading);
    _s!.dispose();
  }

  Future<void> _photos() async {
    for (final n in ['pose.jpg', 'male_full_height_hands.jpg']) {
      final data = await rootBundle.load('assets/diag/$n');
      final img = (await (await ui.instantiateImageCodec(data.buffer.asUint8List())).getNextFrame()).image;
      final rgba = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
      for (var i = 0; i < 3; i++) {
        final r = await const MethodChannel('lenstag/camera').invokeMethod<Map<Object?, Object?>>('lookAt', {'w': img.width, 'h': img.height, 'rgba': rgba});
        final f = PeopleFrame.fromNative(r!);
        log('photo $n ${r['ageMs']}ms ${[for (final p in f.people) '${p.score.toStringAsFixed(2)} [${[p.box.left, p.box.top, p.box.right, p.box.bottom].map((v) => v.toStringAsFixed(3)).join(' ')}] masked=${p.masked} looks=${p.looks?.regions.keys} centre=${p.partAt(p.box.cx, p.box.top + p.box.height * .3).name}']}');
      }
    }
  }

  Future<void> _run() async {
    await Future<void>.delayed(const Duration(seconds: 3));
    log('back open');
    _open(front: false);
    for (var i = 0; i < 200; i++) {
      _frames = _people = 0;
      _last = '';
      await Future<void>.delayed(const Duration(seconds: 2));
      final r = _s!.tracker;
      log('t=${i * 2} frames=$_frames people=$_people tracks=${r.tracks.length} last=$_last');
    }
    log('END');
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      backgroundColor: Colors.black,
      body: s == null
          ? null
          : Stack(
              fit: StackFit.expand,
              children: [
                CameraFill(scanner: s),
                PeopleMarks(scanner: s, mirrored: s.front, nameOf: (t) => (name: 'person', color: Colors.amber, locked: true)),
                Center(child: Text('+ $_frames', style: const TextStyle(color: Colors.red, fontSize: 30))),
              ],
            ),
    );
  }
}
