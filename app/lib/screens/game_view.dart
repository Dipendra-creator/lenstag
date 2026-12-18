import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../net/game_client.dart';
import '../net/models.dart';
import '../vision/aim.dart';
import '../vision/color_math.dart';
import '../vision/target_scanner.dart';
import '../widgets/camera_fill.dart';
import '../widgets/color_swatch.dart';

/// The round itself: camera, centre ring, Pulse button, shield and ammo.
class GameView extends StatefulWidget {
  const GameView({super.key, required this.client});
  final GameClient client;

  @override
  State<GameView> createState() => _GameViewState();
}

class _GameViewState extends State<GameView> {
  final _scanner = TargetScanner();
  StreamSubscription<GameEvent>? _events;
  String _banner = '';
  Color _flash = Colors.transparent;
  Timer? _bannerTimer;

  GameClient get client => widget.client;

  @override
  void initState() {
    super.initState();
    _scanner.addListener(_refresh);
    _scanner.start();
    _events = client.events.listen(_onEvent);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _onEvent(GameEvent e) {
    final room = client.room;
    if (e is TaggedEvent && room != null) {
      final shooter = room.player(e.shooterId)?.name ?? 'Someone';
      final target = room.player(e.targetId)?.name ?? 'someone';
      if (e.targetId == client.playerId) {
        HapticFeedback.heavyImpact();
        _show(e.frozen ? 'Frozen by $shooter!' : 'Hit by $shooter', teamRed);
      } else if (e.shooterId == client.playerId) {
        HapticFeedback.mediumImpact();
        _show(e.frozen ? 'You froze $target!' : 'Hit $target', neonCyan);
      }
    }
  }

  void _show(String text, Color flash) {
    _bannerTimer?.cancel();
    setState(() {
      _banner = text;
      _flash = flash.withValues(alpha: 0.35);
    });
    Timer(const Duration(milliseconds: 180), () {
      if (mounted) setState(() => _flash = Colors.transparent);
    });
    _bannerTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _banner = '');
    });
  }

  /// Who is under the ring right now, if anyone: an opponent who isn't frozen,
  /// wearing their calibrated colour, with a body detected under the ring.
  ({PlayerState player, double confidence})? _currentTarget() {
    final room = client.room;
    final me = client.me;
    final r = _scanner.reading;
    if (room == null || me == null || !r.bodyOnReticle || !r.isFresh() || r.centerColor == null) {
      return null;
    }
    final opponents = [
      for (final p in room.players)
        if (p.team != me.team && !p.frozen && p.color != null) p,
    ];
    final everyone = [
      for (final p in room.players)
        if (p.id != me.id && p.color != null) ColorCandidate(p.id, p.color!),
    ];
    // Match against everyone, so a teammate's colour is recognised (and not
    // mistaken for the nearest opponent's).
    final match = matchColor(r.centerColor!, everyone);
    if (match == null) return null;
    final target = opponents.where((p) => p.id == match.id).firstOrNull;
    if (target == null) return null;
    final confidence = hitConfidence(pose: r.poseConfidence, color: match.score);
    if (confidence < room.minConfidence) return null;
    return (player: target, confidence: confidence);
  }

  Future<void> _pulse() async {
    final locked = _currentTarget(); // judge the aim at the moment of the tap
    HapticFeedback.selectionClick();
    final pulseId = await client.fire();
    if (pulseId == null) {
      final me = client.me;
      if (me != null && me.ammo == 0) _show('Reloading...', Colors.white);
      return;
    }
    if (locked == null) return; // a miss
    client.claimHit(pulseId, locked.player.id, locked.confidence);
  }

  @override
  void dispose() {
    _events?.cancel();
    _bannerTimer?.cancel();
    _scanner.removeListener(_refresh);
    _scanner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = client.room!;
    final me = client.me;
    final target = _currentTarget();
    final ringColor = target != null
        ? teamColor(target.player.team)
        : _scanner.reading.bodyOnReticle
            ? Colors.white
            : Colors.white38;
    final secs = (room.timeLeftMs / 1000).ceil();
    final frozen = me?.frozen ?? false;
    final reloading = (me?.reloadMs ?? 0) > 0;

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          CameraFill(controller: _scanner.controller),
          IgnorePointer(child: AnimatedContainer(duration: const Duration(milliseconds: 120), color: _flash)),
          // Centre ring.
          Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              width: target != null ? 64 : 80,
              height: target != null ? 64 : 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: ringColor, width: target != null ? 5 : 3),
              ),
              child: Center(child: Container(width: 6, height: 6, color: ringColor)),
            ),
          ),
          if (target != null)
            Align(
              alignment: const Alignment(0, 0.18),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ColorDot(color: target.player.color, size: 18),
                  const SizedBox(width: 6),
                  Text(target.player.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
                ],
              ),
            ),
          // Top bar: clock and score.
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  _Chip('${room.scoreRed}', teamRed),
                  const SizedBox(width: 6),
                  _Chip('${room.scoreBlue}', teamBlue),
                  const Spacer(),
                  _Chip('${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}', Colors.white),
                ],
              ),
            ),
          ),
          if (_banner.isNotEmpty)
            Align(
              alignment: const Alignment(0, -0.6),
              child: Text(_banner, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, shadows: [Shadow(blurRadius: 8)])),
            ),
          if (_scanner.error != null)
            Center(child: Text(_scanner.error!, style: const TextStyle(color: neonPink))),
          // Bottom: shield, ammo, buttons.
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (me != null) ...[
                      LinearProgressIndicator(
                        value: me.shield / room.shieldMax,
                        minHeight: 10,
                        color: teamColor(me.team),
                        backgroundColor: Colors.white24,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i < room.magSize; i++)
                            Container(
                              width: 10,
                              height: 18,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              decoration: BoxDecoration(
                                color: i < me.ammo ? neonCyan : Colors.white24,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        IconButton.filledTonal(
                          onPressed: frozen || reloading ? null : client.reload,
                          icon: const Icon(Icons.autorenew),
                          tooltip: 'Reload',
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SizedBox(
                            height: 72,
                            child: FilledButton(
                              onPressed: frozen || reloading ? null : _pulse,
                              style: FilledButton.styleFrom(backgroundColor: neonPink),
                              child: Text(
                                frozen ? 'FROZEN' : reloading ? 'RELOADING' : 'PULSE',
                                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: 3),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_scanner.fps.toStringAsFixed(0)} fps',
                      style: const TextStyle(fontSize: 11, color: Colors.white38),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (frozen)
            IgnorePointer(
              child: ColoredBox(
                color: const Color(0x8822E4FF),
                child: Center(
                  child: Text(
                    'FROZEN\n${(me!.frozenMs / 1000).ceil()}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ),
          if (!client.connected)
            const Align(
              alignment: Alignment(0, -0.8),
              child: Text('Reconnecting...', style: TextStyle(color: neonPink, fontSize: 18)),
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 18)),
      );
}
