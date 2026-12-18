import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../net/game_client.dart';
import '../vision/color_math.dart';
import '../vision/target_scanner.dart';
import '../widgets/camera_fill.dart';
import '../widgets/color_swatch.dart';

/// Learns how this player's colour item looks in today's light.
/// Point the camera at your own item, or have a friend scan you.
class CalibrateScreen extends StatefulWidget {
  const CalibrateScreen({super.key, required this.client});
  final GameClient client;

  @override
  State<CalibrateScreen> createState() => _CalibrateScreenState();
}

class _CalibrateScreenState extends State<CalibrateScreen> {
  final _scanner = TargetScanner(detectPose: false);
  final _recent = <Hsv>[];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _scanner.addListener(_onReading);
    _scanner.start();
  }

  void _onReading() {
    final c = _scanner.reading.centerColor;
    if (c == null) return;
    _recent.add(c);
    if (_recent.length > 15) _recent.removeAt(0);
    setState(() {});
  }

  Future<void> _save() async {
    if (_recent.length < 5) return;
    setState(() => _saving = true);
    final problem = await widget.client.setColor(averageHsv(_recent));
    if (!mounted) return;
    setState(() => _saving = false);
    if (problem == null) {
      Navigator.of(context).pop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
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
    final avg = _recent.isEmpty ? null : averageHsv(_recent);
    final tooDull = avg != null && (avg.s < 0.25 || avg.v < 0.2);
    return Scaffold(
      appBar: AppBar(title: const Text('Scan your colour')),
      body: Stack(
        children: [
          CameraFill(controller: _scanner.controller),
          Center(
            child: Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(border: Border.all(color: neonCyan, width: 3), borderRadius: BorderRadius.circular(12)),
            ),
          ),
          if (_scanner.error != null)
            Center(child: Text(_scanner.error!, style: const TextStyle(color: neonPink))),
          Positioned(
            right: 16,
            bottom: 16,
            width: 330,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Fill the square with your shirt, bib or armband, about one step away.'),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        ColorDot(color: avg, size: 44),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            avg == null
                                ? 'Looking...'
                                : tooDull
                                    ? 'Too grey or dark. Try a brighter item or more light.'
                                    : 'Looks good.',
                          ),
                        ),
                        FilledButton(
                          onPressed: avg == null || tooDull || _saving ? null : _save,
                          child: const Text('Save'),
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
    );
  }
}
