import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../net/game_client.dart';
import '../net/models.dart';
import '../vision/appearance.dart';
import '../vision/color_math.dart';
import '../vision/people.dart';
import '../vision/target_scanner.dart';
import '../widgets/camera_fill.dart';
import '../widgets/color_swatch.dart';
import '../widgets/people_marks.dart';
import '../widgets/tac.dart';

/// The scan before a round: the phone learns how a player looks (hair, face,
/// clothes), so it knows whom it hit. You scan yourself with the selfie
/// camera, or pick a friend's name and point the back camera at them. Their
/// scan is saved under their name, whoever holds the phone.
///
/// Everything is worked out on this phone. Only colour counts go to the other
/// game phones (never to the online server), and they are forgotten when the
/// game is over.
class CalibrateScreen extends StatefulWidget {
  const CalibrateScreen({super.key, required this.client, @visibleForTesting this.makeScanner});
  final GameClient client;
  final TargetScanner Function(bool front)? makeScanner;

  @override
  State<CalibrateScreen> createState() => _CalibrateScreenState();
}

class _CalibrateScreenState extends State<CalibrateScreen> {
  /// Good readings needed before the scan saves itself.
  static const _needed = 10;

  /// The friend being scanned, or null for yourself.
  PlayerState? _friend;
  bool get _selfie => _friend == null;

  late TargetScanner _scanner = _newScanner();
  final _looks = <Appearance>[];
  final _colours = <Hsv>[];
  int _seenLooks = 0;
  bool _saving = false;
  bool _done = false;
  String? _problem;
  String _hint = '';

  TargetScanner _newScanner() {
    final s = (widget.makeScanner?.call(_selfie) ?? TargetScanner(front: _selfie))..addListener(_onReading);
    s.start();
    _hint = _start;
    return s;
  }

  String get _start => _selfie
      ? 'Hold the phone out so your face and shoulders show'
      : 'Point at ${_friend!.name}, so their whole body shows';

  void _pick(PlayerState? friend) {
    if (friend?.id == _friend?.id || _saving) return;
    final otherCamera = (friend == null) != _selfie;
    setState(() {
      _friend = friend;
      _done = false;
      _problem = null;
      _looks.clear();
      _colours.clear();
      _hint = _start;
      if (!otherCamera) return;
      _scanner.removeListener(_onReading);
      _scanner.dispose();
      _seenLooks = 0;
      _scanner = _newScanner();
    });
  }

  /// The person being scanned: the tallest one whose shape is clear.
  SeenPerson? get _person {
    final f = _scanner.frame;
    if (f == null || f.closeUp || f.people.isEmpty) return null;
    return f.people.reduce((a, b) => a.box.height >= b.box.height ? a : b);
  }

  void _onReading() {
    if (!mounted) return;
    if (_saving || _done || _scanner.looks == _seenLooks) return setState(() {});
    _seenLooks = _scanner.looks;
    if (_scanner.frame?.closeUp ?? true) return;
    final p = _person;
    setState(() => _hint = _read(p));
    if (_looks.length >= _needed) _save();
  }

  /// Takes one reading, and says what to do better if it was no good.
  String _read(SeenPerson? p) {
    if (p == null) return _selfie ? 'Can\'t see you. $_start' : 'Can\'t see a person. $_start';
    if (p.box.height < (_selfie ? 0.35 : 0.3)) return 'Come closer';
    if (!p.masked) return 'Stand apart from other people and things';
    final looks = p.looks;
    final shirt = p.shirt;
    if (looks == null || shirt == null || looks.regions.length < 2) {
      return _selfie ? 'Move the phone back a little, so your shirt shows' : 'Step back a little, head to knees';
    }
    if (shirt.v < 0.07) return 'Too dark here. Find more light';
    _looks.add(looks);
    _colours.add(shirt);
    return 'Hold still...';
  }

  Future<void> _save() async {
    final friend = _friend;
    setState(() {
      _saving = true;
      _problem = null;
    });
    final looks = averageAppearance(_looks);
    final colour = averageHsv(_colours);
    final problem = await widget.client.setColor(colour, looks: looks, forId: friend?.id);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _done = problem == null;
      _problem = problem;
      _looks.clear();
      if (problem != null) _colours.clear();
    });
    if (problem != null) return;
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (mounted && _done) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _scanner.removeListener(_onReading);
    _scanner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _done || _saving ? 1.0 : (_looks.length / _needed).clamp(0.0, 1.0);
    final seeing = _looks.isNotEmpty;
    final colour = _colours.isEmpty ? null : averageHsv(_colours);
    final local = widget.client.local;
    final others = [
      for (final p in widget.client.room?.players ?? const <PlayerState>[])
        if (p.id != widget.client.playerId) p,
    ];
    final hint = _done
        ? (_selfie ? 'Got you!' : 'Got ${_friend!.name}!')
        : _saving
        ? 'Saving...'
        : _scanner.stopped
        ? 'Camera stopped. Starting it again...'
        : _hint;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          CameraFill(scanner: _scanner),
          IgnorePointer(
            child: PeopleMarks(
              scanner: _scanner,
              mirrored: _selfie,
              nameOf: (t) => (
                name: null,
                color: identical(t.person, _person) || t.box.overlap(_person?.box ?? t.box) > 0.5
                    ? (_done ? const Color(0xFF3DFFA0) : tacAmber)
                    : Colors.white38,
                locked: seeing,
              ),
            ),
          ),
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
          if (_scanner.error != null)
            Center(
              child: Text(_scanner.error!, style: const TextStyle(color: tacAlert)),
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
                    child: Padding(
                      padding: const EdgeInsets.only(left: 60),
                      child: _WhoPicker(friends: others, picked: _friend?.id, onPick: _pick),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: TacPanel(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        accent: _done ? const Color(0xFF3DFFA0) : (_problem != null ? tacAlert : tacAmber),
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
                                      color: _problem != null ? tacAlert : Colors.white,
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
                                color: _done ? const Color(0xFF3DFFA0) : tacAmber,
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

/// Who to scan: yourself, or one of the others by name.
class _WhoPicker extends StatelessWidget {
  const _WhoPicker({required this.friends, required this.picked, required this.onPick});
  final List<PlayerState> friends;
  final String? picked;
  final void Function(PlayerState? friend) onPick;

  @override
  Widget build(BuildContext context) {
    Widget option(PlayerState? who, IconData icon, String label) {
      final on = who?.id == picked;
      return GestureDetector(
        onTap: () => onPick(who),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(color: on ? tacAmber : Colors.transparent, borderRadius: BorderRadius.circular(20)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: on ? tacInk : Colors.white70),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(fontWeight: FontWeight.w800, color: on ? tacInk : Colors.white70),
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
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            option(null, Icons.face_retouching_natural, 'Scan me'),
            for (final f in friends) option(f, Icons.group_outlined, 'Scan ${f.name}'),
          ],
        ),
      ),
    );
  }
}
