import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../net/game_client.dart';
import '../vision/appearance.dart';
import '../vision/color_math.dart';
import '../vision/target_scanner.dart';
import '../widgets/camera_fill.dart';
import '../widgets/color_swatch.dart';
import '../widgets/neon.dart';

/// "Scan me": one quick step before the round. The selfie camera looks at
/// you for a moment and learns your shirt colour and, in Wi-Fi games, how you
/// look (hair, face, clothes), so other phones know who they hit. Or a friend
/// can scan you with their back camera, head to knees.
///
/// Everything is worked out on this phone. Only colour counts go to the other
/// game phones (never to the online server), and they are forgotten when the
/// game is over.
class CalibrateScreen extends StatefulWidget {
  const CalibrateScreen({super.key, required this.client});
  final GameClient client;

  @override
  State<CalibrateScreen> createState() => _CalibrateScreenState();
}

class _CalibrateScreenState extends State<CalibrateScreen> {
  /// Good readings needed before the scan saves itself.
  static const _needed = 14;

  bool _selfie = true;
  late TargetScanner _scanner = _newScanner();
  final _looks = <Appearance>[];
  final _colours = <Hsv>[];
  bool _saving = false;
  bool _done = false;
  String? _problem;

  TargetScanner _newScanner() {
    final s = TargetScanner(front: _selfie, scanMode: true)..addListener(_onReading);
    s.start();
    return s;
  }

  void _switchCamera() {
    _scanner.removeListener(_onReading);
    _scanner.dispose();
    setState(() {
      _selfie = !_selfie;
      _looks.clear();
      _colours.clear();
      _problem = null;
      _scanner = _newScanner();
    });
  }

  void _onReading() {
    if (_saving || _done) return;
    final r = _scanner.reading;
    final seen = r.seen;
    // A reading counts once the shirt and one more part were seen.
    if (seen == null || !seen.regions.containsKey('shirt') || seen.regions.length < 2 || r.targetColor == null) {
      if (mounted) setState(() {});
      return;
    }
    _looks.add(seen);
    _colours.add(r.targetColor!);
    if (_looks.length >= _needed) _save();
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _problem = null;
    });
    final looks = averageAppearance(_looks);
    final colour = averageHsv(_colours);
    final problem = await widget.client.setColor(colour, looks: looks);
    if (!mounted) return;
    if (problem == null) {
      setState(() => _done = true);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (mounted) Navigator.of(context).pop();
    } else {
      setState(() {
        _saving = false;
        _problem = problem;
        _looks.clear();
        _colours.clear();
      });
    }
  }

  @override
  void dispose() {
    _scanner.removeListener(_onReading);
    _scanner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_looks.length / _needed).clamp(0.0, 1.0);
    final seeing = _scanner.reading.seen != null && _scanner.reading.isFresh(const Duration(milliseconds: 600));
    final colour = _colours.isEmpty ? null : averageHsv(_colours);
    final local = widget.client.local;
    final hint = _done
        ? 'Got you!'
        : _saving
        ? 'Saving...'
        : _selfie
        ? (seeing ? 'Hold still...' : 'Hold the phone out so your face and shoulders show')
        : (seeing ? 'Hold steady on them...' : 'Point at your friend, head to knees');

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          CameraFill(controller: _scanner.controller),
          // Darken the edges so the guide and text stand out.
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: 1.0,
                  colors: [Colors.transparent, Color(0xCC060914)],
                  stops: [0.45, 1],
                ),
              ),
            ),
          ),
          // Corner brackets that fill as the scan goes.
          IgnorePointer(
            child: Center(
              child: SizedBox(
                width: 220,
                height: 260,
                child: CustomPaint(
                  painter: _GuidePainter(progress: progress, active: seeing, done: _done),
                ),
              ),
            ),
          ),
          if (_scanner.error != null)
            Center(
              child: Text(_scanner.error!, style: const TextStyle(color: neonPink)),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Stack(
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: IconButton.filledTonal(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                  ),
                  Align(
                    alignment: Alignment.topCenter,
                    child: _CameraToggle(
                      selfie: _selfie,
                      onChanged: (v) {
                        if (v != _selfie) _switchCamera();
                      },
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: GlassPanel(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        glow: _done ? const Color(0xFF3DFFA0) : (_problem != null ? neonPink : neonCyan),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                ColorDot(color: colour, size: 30),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    _problem ?? hint,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                      color: _problem != null ? neonPink : Colors.white,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${(progress * 100).round()}%',
                                  style: const TextStyle(color: Colors.white60, fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: progress,
                                minHeight: 6,
                                backgroundColor: Colors.white12,
                                color: _done ? const Color(0xFF3DFFA0) : neonCyan,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                const Icon(Icons.lock_outline, size: 13, color: Colors.white38),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    local
                                        ? 'Worked out on this phone. Only colour counts go to the game phones, '
                                              'and they are forgotten after the game.'
                                        : 'Online games keep only your shirt colour. Wear something bright.',
                                    style: const TextStyle(color: Colors.white38, fontSize: 11),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CameraToggle extends StatelessWidget {
  const _CameraToggle({required this.selfie, required this.onChanged});
  final bool selfie;
  final void Function(bool selfie) onChanged;

  @override
  Widget build(BuildContext context) {
    Widget option(bool value, IconData icon, String label) {
      final on = selfie == value;
      return GestureDetector(
        onTap: () => onChanged(value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(color: on ? neonCyan : Colors.transparent, borderRadius: BorderRadius.circular(20)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: on ? inkDeep : Colors.white70),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(fontWeight: FontWeight.w800, color: on ? inkDeep : Colors.white70),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          option(true, Icons.face_retouching_natural, 'Scan me'),
          option(false, Icons.group_outlined, 'Scan a friend'),
        ],
      ),
    );
  }
}

/// Corner brackets around where the person should be, filling from the
/// bottom as readings come in.
class _GuidePainter extends CustomPainter {
  _GuidePainter({required this.progress, required this.active, required this.done});
  final double progress;
  final bool active;
  final bool done;

  @override
  void paint(Canvas canvas, Size size) {
    final color = done ? const Color(0xFF3DFFA0) : (active ? neonCyan : Colors.white60);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    const l = 34.0;
    final w = size.width, h = size.height;
    for (final (x, y, dx, dy) in [(0.0, 0.0, 1.0, 1.0), (w, 0.0, -1.0, 1.0), (0.0, h, 1.0, -1.0), (w, h, -1.0, -1.0)]) {
      canvas.drawLine(Offset(x, y), Offset(x + dx * l, y), p);
      canvas.drawLine(Offset(x, y), Offset(x, y + dy * l), p);
    }
    final fillTop = h * (1 - progress);
    canvas.drawRect(
      Rect.fromLTRB(6, fillTop, w - 6, h - 6),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0.02)],
        ).createShader(Rect.fromLTRB(0, fillTop, w, h)),
    );
    if (progress > 0 && !done) {
      canvas.drawLine(
        Offset(10, fillTop),
        Offset(w - 10, fillTop),
        Paint()
          ..color = color
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) => old.progress != progress || old.active != active || old.done != done;
}
