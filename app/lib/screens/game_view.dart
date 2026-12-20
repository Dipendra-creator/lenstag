import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../game/sfx.dart';
import '../game/weapons.dart';
import '../main.dart';
import '../net/game_client.dart';
import '../net/models.dart';
import '../net/radar.dart';
import '../net/radar_ble.dart';
import '../vision/aim.dart';
import '../vision/appearance.dart';
import '../vision/target_scanner.dart';
import '../widgets/camera_fill.dart';
import '../widgets/color_swatch.dart';
import '../widgets/gun_view.dart';

/// The round itself, in landscape: camera, centre ring, the gun in hand, gun
/// slots on the left, ammo, reload and the trigger on the right.
class GameView extends StatefulWidget {
  const GameView({super.key, required this.client, this.scanner, this.backdrop});
  final GameClient client;

  /// For previews and tests: a scanner that needs no camera, and a picture
  /// to show in place of the camera.
  @visibleForTesting
  final TargetScanner? scanner;
  @visibleForTesting
  final Widget? backdrop;

  @override
  State<GameView> createState() => _GameViewState();
}

class _FeedLine {
  _FeedLine(this.shooter, this.target, this.weapon, this.headshot);
  final PlayerState? shooter;
  final PlayerState? target;
  final String weapon;
  final bool headshot;
  final at = DateTime.now();
}

class _GameViewState extends State<GameView> {
  late final TargetScanner _scanner = widget.scanner ?? TargetScanner();

  /// "Enemy nearby", from Bluetooth. Off in previews and tests.
  EnemyRadar? _radar;
  final _sfx = Sfx();
  final _gun = GunController();
  StreamSubscription<GameEvent>? _events;
  Timer? _bannerTimer;
  Timer? _autoFire;
  String _banner = '';

  // Trigger state.
  bool _triggerHeld = false;
  bool _clickedEmpty = false;
  DateTime _lastShot = DateTime.fromMillisecondsSinceEpoch(0);
  int _shotsSinceState = 0;
  String? _pendingWeapon;
  bool _wasReloading = false;
  bool _wasFrozen = false;

  // Scoped in (aiming down the sights), and the gun it was for.
  bool _aiming = false;

  // Feedback.
  DateTime _hitAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _hitWasHead = false;
  int _hitDamage = 0;
  DateTime _hurtAt = DateTime.fromMillisecondsSinceEpoch(0);
  final _feed = <_FeedLine>[];
  Timer? _fxTimer;

  GameClient get client => widget.client;

  @override
  void initState() {
    super.initState();
    _scanner.addListener(_refresh);
    _scanner.start();
    final room = client.room, myId = client.playerId;
    if (widget.scanner == null && room != null && myId != null) {
      _radar = EnemyRadar(roomCode: room.code, myId: myId)..addListener(_refresh);
      _radar!.start();
    }
    _sfx.load();
    _events = client.events.listen(_onEvent);
    client.addListener(_onState);
    // Redraw hit markers and the hurt glow as they fade.
    _fxTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      final now = DateTime.now();
      final fading = now.difference(_hitAt).inMilliseconds < 700 || now.difference(_hurtAt).inMilliseconds < 600;
      _feed.removeWhere((l) => now.difference(l.at).inSeconds >= 5);
      if (fading && mounted) setState(() {});
    });
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// A new room state from the server: our ammo count is the true one again.
  void _onState() {
    _shotsSinceState = 0;
    final me = client.me;
    if (me == null) return;
    if (_pendingWeapon == me.weapon) _pendingWeapon = null;
    final reloading = me.reloadMs > 0;
    if (reloading && !_wasReloading) {
      _sfx.play('reload');
      _setAiming(false);
    }
    _wasReloading = reloading;
    if (_wasFrozen && !me.frozen) _show('Back in the game');
    _wasFrozen = me.frozen;
    if (me.frozen) {
      _releaseTrigger();
      _setAiming(false);
    }
  }

  // ---- Scope ----

  void _setAiming(bool on) {
    final gun = _gunInHand;
    if (on && (gun == null || (client.me?.frozen ?? true))) return;
    if (_aiming == on) return;
    _aiming = on;
    _scanner.setZoom(on ? gun!.look.zoom : 1);
    if (on) _sfx.play('switch');
    HapticFeedback.selectionClick();
    if (mounted) setState(() {});
  }

  void _onEvent(GameEvent e) {
    final room = client.room;
    if (e is! TaggedEvent || room == null) return;
    final shooter = room.player(e.shooterId);
    final target = room.player(e.targetId);
    if (e.frozen) {
      _feed.insert(0, _FeedLine(shooter, target, room.weapon(e.weapon)?.name ?? e.weapon, e.headshot));
      if (_feed.length > 4) _feed.removeLast();
    }
    if (e.targetId == client.playerId) {
      HapticFeedback.heavyImpact();
      _hurtAt = DateTime.now();
      if (e.frozen) {
        _sfx.play('frozen');
        _show('Frozen by ${shooter?.name ?? 'someone'}');
      } else {
        _sfx.play('hurt');
      }
    } else if (e.shooterId == client.playerId) {
      HapticFeedback.mediumImpact();
      _hitAt = DateTime.now();
      _hitWasHead = e.headshot;
      _hitDamage = e.damage;
      _sfx.play(e.headshot ? 'headshot' : 'hit');
      if (e.frozen) _show('You froze ${target?.name ?? 'them'}!');
    }
    if (mounted) setState(() {});
  }

  void _show(String text) {
    _bannerTimer?.cancel();
    if (!mounted) return;
    setState(() => _banner = text);
    _bannerTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _banner = '');
    });
  }

  WeaponSpec? get _gunInHand {
    final room = client.room, me = client.me;
    if (room == null || me == null) return null;
    return room.weapon(_pendingWeapon ?? me.weapon);
  }

  /// Who is under the ring right now, if anyone: an opponent who isn't frozen,
  /// with a real person (chest or head) steadily under the ring, recognised
  /// by how they look (Wi-Fi games) and the colour of their chest.
  ({PlayerState player, double confidence, bool head})? _currentTarget() {
    final room = client.room;
    final me = client.me;
    final r = _scanner.reading;
    if (room == null || me == null || r.part == AimPart.none || !r.steady || !r.isFresh()) return null;
    if (r.targetColor == null && r.seen == null) return null;
    // Match against everyone, so a teammate is recognised (and not mistaken
    // for the nearest opponent).
    final match = identify(
      chestColor: r.targetColor,
      seen: r.seen,
      candidates: [
        for (final p in room.players)
          if (p.id != me.id && (p.color != null || p.looks != null))
            IdentityCandidate(p.id, color: p.color, appearance: p.looks),
      ],
    );
    if (match == null) return null;
    final target = room.player(match.id);
    if (target == null || target.team == me.team || target.frozen) return null;
    final confidence = hitConfidence(pose: r.poseConfidence, color: match.score);
    if (confidence < room.minConfidence) return null;
    return (player: target, confidence: confidence, head: r.part == AimPart.head);
  }

  // ---- Trigger ----

  void _pressTrigger() {
    final gun = _gunInHand;
    if (gun == null) return;
    _triggerHeld = true;
    _clickedEmpty = false;
    _shoot();
    _autoFire?.cancel();
    if (gun.auto) {
      _autoFire = Timer.periodic(Duration(milliseconds: gun.fireGapMs), (_) {
        if (_triggerHeld) _shoot();
      });
    }
  }

  void _releaseTrigger() {
    _triggerHeld = false;
    _autoFire?.cancel();
    _autoFire = null;
  }

  Future<void> _shoot() async {
    final me = client.me;
    final gun = _gunInHand;
    if (me == null || gun == null || me.frozen || _pendingWeapon != null) return;
    if (me.switchMs > 0 || me.reloadMs > 0) return;
    final now = DateTime.now();
    if (now.difference(_lastShot).inMilliseconds < gun.fireGapMs * 0.9) return;
    final left = me.mag - _shotsSinceState;
    if (left <= 0) {
      _releaseTrigger();
      if (!_clickedEmpty) {
        _clickedEmpty = true;
        _sfx.play('empty');
        if (me.spareFor(gun) > 0) {
          client.reload();
        } else {
          _show('No ${gun.caliber} rounds left. Change guns.');
        }
      }
      return;
    }
    final locked = _currentTarget(); // judge the aim at the moment of the shot
    _lastShot = now;
    _shotsSinceState++;
    _sfx.shot(gun.id);
    _gun.shoot();
    HapticFeedback.lightImpact();
    if (mounted) setState(() {});
    final shot = await client.fire();
    if (shot.pulseId == null) {
      if (shot.refused == 'empty') _sfx.play('empty');
      return;
    }
    if (locked == null) return; // a miss
    client.claimHit(shot.pulseId!, locked.player.id, locked.confidence, head: locked.head);
  }

  void _switchTo(WeaponSpec w) {
    final me = client.me;
    if (me == null || me.frozen || (_pendingWeapon ?? me.weapon) == w.id) return;
    _releaseTrigger();
    _setAiming(false);
    _pendingWeapon = w.id;
    _sfx.play('switch');
    HapticFeedback.selectionClick();
    client.switchWeapon(w.id);
    setState(() {});
  }

  @override
  void dispose() {
    _releaseTrigger();
    _events?.cancel();
    _bannerTimer?.cancel();
    _fxTimer?.cancel();
    client.removeListener(_onState);
    _scanner.removeListener(_refresh);
    _scanner.dispose();
    _radar?.removeListener(_refresh);
    _radar?.dispose();
    _sfx.dispose();
    _gun.dispose();
    super.dispose();
  }

  // ---- Screen ----

  @override
  Widget build(BuildContext context) {
    final room = client.room!;
    final me = client.me;
    final gun = _gunInHand;
    final target = _currentTarget();
    final frozen = me?.frozen ?? false;
    final reloading = (me?.reloadMs ?? 0) > 0;
    final switching = _pendingWeapon != null || (me?.switchMs ?? 0) > 0;
    final secs = (room.timeLeftMs / 1000).ceil();
    final now = DateTime.now();
    final hitAge = now.difference(_hitAt).inMilliseconds;
    final hurtAge = now.difference(_hurtAt).inMilliseconds;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          widget.backdrop ?? CameraFill(controller: _scanner.controller),
          // Red glow at the edges when you're hit.
          if (hurtAge < 600)
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: 1.1,
                    colors: [
                      Colors.transparent,
                      teamRed.withValues(alpha: 0.55 * (1 - hurtAge / 600)),
                    ],
                    stops: const [0.55, 1],
                  ),
                ),
              ),
            ),
          if (gun != null)
            IgnorePointer(
              child: GunView(
                weapon: gun,
                controller: _gun,
                reloading: reloading,
                lowered: frozen,
                aiming: _aiming,
                reticleColor: target != null ? (target.head ? headRed : teamColor(target.player.team)) : null,
              ),
            ),
          IgnorePointer(
            child: Center(
              child: _Crosshair(
                color: target != null
                    ? (target.head ? headRed : teamColor(target.player.team))
                    : _scanner.reading.bodyOnReticle
                    ? Colors.white
                    : Colors.white60,
                locked: target != null,
                scoped: _aiming,
                hitAge: hitAge,
                headHit: _hitWasHead,
                damage: _hitDamage,
              ),
            ),
          ),
          if (target != null)
            IgnorePointer(
              child: Align(
                alignment: const Alignment(0, 0.32),
                child: _Pill(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ColorDot(color: target.player.color, size: 14),
                      const SizedBox(width: 6),
                      Text(target.player.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (target.head) ...[
                        const SizedBox(width: 8),
                        const Text(
                          'HEAD',
                          style: TextStyle(color: headRed, fontWeight: FontWeight.w900, fontSize: 12),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Stack(
                children: [
                  // Top left: your shield, and the enemy-nearby hint under it.
                  if (me != null)
                    Align(
                      alignment: Alignment.topLeft,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _ShieldBar(me: me, max: room.shieldMax),
                          if (_radar?.available ?? false) ...[
                            const SizedBox(height: 6),
                            RadarChip(
                              heat: _radar!.heatFor([
                                for (final p in room.players)
                                  if (p.team != me.team && !p.frozen) p.id,
                              ]),
                            ),
                          ],
                        ],
                      ),
                    ),
                  // Top middle: score and clock.
                  Align(
                    alignment: Alignment.topCenter,
                    child: _Pill(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${room.scoreRed}',
                            style: const TextStyle(color: teamRed, fontWeight: FontWeight.w900, fontSize: 18),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '${room.scoreBlue}',
                            style: const TextStyle(color: teamBlue, fontWeight: FontWeight.w900, fontSize: 18),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Top right: who froze whom.
                  Align(
                    alignment: Alignment.topRight,
                    child: _KillFeed(lines: _feed),
                  ),
                  // Left: gun slots.
                  if (me != null)
                    Align(
                      alignment: const Alignment(-1, 0.35),
                      child: _GunSlots(
                        weapons: room.weapons,
                        me: me,
                        selected: _pendingWeapon ?? me.weapon,
                        onPick: _switchTo,
                      ),
                    ),
                  // Right: ammo, reload, trigger.
                  if (me != null && gun != null)
                    Align(
                      alignment: Alignment.bottomRight,
                      child: _TriggerPad(
                        gun: gun,
                        mag: math.max(0, me.mag - _shotsSinceState),
                        spare: me.spareFor(gun),
                        reloading: reloading,
                        switching: switching,
                        frozen: frozen,
                        onDown: _pressTrigger,
                        onUp: _releaseTrigger,
                        onReload: () {
                          _releaseTrigger();
                          _setAiming(false);
                          client.reload();
                        },
                        aiming: _aiming,
                        onScope: () => _setAiming(!_aiming),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_banner.isNotEmpty)
            IgnorePointer(
              child: Align(
                alignment: const Alignment(0, -0.55),
                child: Text(
                  _banner,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, shadows: [Shadow(blurRadius: 10)]),
                ),
              ),
            ),
          if (_scanner.error != null)
            Center(
              child: Text(_scanner.error!, style: const TextStyle(color: neonPink)),
            ),
          if (frozen)
            IgnorePointer(
              child: ColoredBox(
                color: const Color(0x7722E4FF),
                child: Center(
                  child: Text(
                    'FROZEN\n${(me!.frozenMs / 1000).ceil()}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w900, height: 1.1),
                  ),
                ),
              ),
            ),
          if (!client.connected)
            const Align(
              alignment: Alignment(0, -0.75),
              child: Text('Reconnecting...', style: TextStyle(color: neonPink, fontSize: 18)),
            ),
        ],
      ),
    );
  }
}

const headRed = Color(0xFFFF5A3C);

/// The centre ring. It tightens when it's on someone, and flashes a hit
/// marker (red for a headshot) with the damage when a shot lands.
class _Crosshair extends StatelessWidget {
  const _Crosshair({
    required this.color,
    required this.locked,
    required this.scoped,
    required this.hitAge,
    required this.headHit,
    required this.damage,
  });

  final Color color;
  final bool locked;

  /// Scoped in: the sight has its own reticle, so the ring steps aside.
  final bool scoped;
  final int hitAge;
  final bool headHit;
  final int damage;

  @override
  Widget build(BuildContext context) {
    final showHit = hitAge < 700;
    final hitFade = showHit ? (1 - hitAge / 700) : 0.0;
    return SizedBox(
      width: 160,
      height: 160,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          AnimatedOpacity(
            opacity: scoped ? 0 : 1,
            duration: const Duration(milliseconds: 150),
            child: CustomPaint(
              size: const Size(160, 160),
              painter: _RingPainter(color: color, tight: locked),
            ),
          ),
          if (showHit)
            CustomPaint(
              size: const Size(160, 160),
              painter: _HitMarkerPainter(color: headHit ? const Color(0xFFFF3B30) : Colors.white, fade: hitFade),
            ),
          if (showHit && damage > 0)
            Positioned(
              left: 96,
              top: 40 - hitAge / 25,
              child: Opacity(
                opacity: hitFade,
                child: Text(
                  '$damage',
                  style: TextStyle(
                    fontSize: headHit ? 24 : 18,
                    fontWeight: FontWeight.w900,
                    color: headHit ? headRed : Colors.white,
                    shadows: const [Shadow(blurRadius: 6)],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.color, required this.tight});
  final Color color;
  final bool tight;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final shadow = Paint()
      ..color = Colors.black54
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = tight ? 3 : 2
      ..strokeCap = StrokeCap.round;
    final r = tight ? 26.0 : 34.0;
    for (final p in [shadow, line]) {
      canvas.drawCircle(c, r, p);
      final gap = r + 6, len = tight ? 10.0 : 8.0;
      for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)]) {
        canvas.drawLine(c + d * gap, c + d * (gap + len), p);
      }
    }
    canvas.drawCircle(c, 2.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.color != color || old.tight != tight;
}

class _HitMarkerPainter extends CustomPainter {
  _HitMarkerPainter({required this.color, required this.fade});
  final Color color;
  final double fade;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final p = Paint()
      ..color = color.withValues(alpha: fade)
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    for (final d in const [Offset(1, 1), Offset(-1, 1), Offset(1, -1), Offset(-1, -1)]) {
      canvas.drawLine(c + d * 9, c + d * 20, p);
    }
  }

  @override
  bool shouldRepaint(_HitMarkerPainter old) => old.fade != fade || old.color != color;
}

class _Pill extends StatelessWidget {
  const _Pill({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    decoration: BoxDecoration(
      color: const Color(0xAA0B0F1A),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: Colors.white12),
    ),
    child: child,
  );
}

class _ShieldBar extends StatelessWidget {
  const _ShieldBar({required this.me, required this.max});
  final PlayerState me;
  final int max;

  @override
  Widget build(BuildContext context) {
    final share = (me.shield / max).clamp(0.0, 1.0);
    final color = share > 0.5
        ? teamColor(me.team)
        : share > 0.25
        ? const Color(0xFFFFB340)
        : teamRed;
    return _Pill(
      child: SizedBox(
        width: 170,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    me.name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
                Text(
                  '${me.shield}',
                  style: TextStyle(color: color, fontWeight: FontWeight.w900),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: share, minHeight: 8, color: color, backgroundColor: Colors.white12),
            ),
          ],
        ),
      ),
    );
  }
}

class _KillFeed extends StatelessWidget {
  const _KillFeed({required this.lines});
  final List<_FeedLine> lines;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: _Pill(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l.shooter?.name ?? '?',
                    style: TextStyle(
                      color: teamColor(l.shooter?.team ?? ''),
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                  Text('  ${l.weapon}  ', style: const TextStyle(color: Colors.white60, fontSize: 11)),
                  if (l.headshot) const Icon(Icons.gps_fixed, size: 13, color: headRed),
                  if (l.headshot) const SizedBox(width: 4),
                  Text(
                    l.target?.name ?? '?',
                    style: TextStyle(color: teamColor(l.target?.team ?? ''), fontWeight: FontWeight.w700, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// The four guns down the left edge. Tap one to change to it.
class _GunSlots extends StatelessWidget {
  const _GunSlots({required this.weapons, required this.me, required this.selected, required this.onPick});
  final List<WeaponSpec> weapons;
  final PlayerState me;
  final String selected;
  final void Function(WeaponSpec) onPick;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final w in weapons)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: GestureDetector(
              onTap: () => onPick(w),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 104,
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 3),
                decoration: BoxDecoration(
                  color: selected == w.id ? w.look.accent.withValues(alpha: 0.22) : const Color(0xAA0B0F1A),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: selected == w.id ? w.look.accent : Colors.white12,
                    width: selected == w.id ? 2 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 22,
                      child: Image.asset(w.look.asset, fit: BoxFit.contain, alignment: Alignment.centerLeft),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            w.name.split(' ').first.toUpperCase(),
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1),
                          ),
                        ),
                        Text(
                          '${me.mags[w.id] ?? 0}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: (me.mags[w.id] ?? 0) == 0 ? teamRed : Colors.white70,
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
    );
  }
}

/// Bottom right: the ammo count, a reload button and the trigger. Automatic
/// guns keep firing while the trigger is held.
class _TriggerPad extends StatelessWidget {
  const _TriggerPad({
    required this.gun,
    required this.mag,
    required this.spare,
    required this.reloading,
    required this.switching,
    required this.frozen,
    required this.onDown,
    required this.onUp,
    required this.onReload,
    required this.aiming,
    required this.onScope,
  });

  final WeaponSpec gun;
  final int mag;
  final int spare;
  final bool reloading;
  final bool switching;
  final bool frozen;
  final VoidCallback onDown;
  final VoidCallback onUp;
  final VoidCallback onReload;
  final bool aiming;
  final VoidCallback onScope;

  @override
  Widget build(BuildContext context) {
    final busy = frozen || reloading || switching;
    final accent = gun.look.accent;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _Pill(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${gun.name}  ·  ${gun.caliber}${gun.auto ? '  ·  AUTO' : ''}',
                style: TextStyle(color: accent, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    reloading ? '--' : '$mag',
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      color: mag <= gun.magSize ~/ 4 ? const Color(0xFFFFB340) : Colors.white,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    ' / $spare',
                    style: const TextStyle(fontSize: 15, color: Colors.white60, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              if (reloading)
                const Text('RELOADING', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 2)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _RoundButton(
                  size: 62,
                  color: aiming ? accent : Colors.white,
                  filled: aiming,
                  onTap: busy ? null : onScope,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(aiming ? Icons.zoom_out : Icons.center_focus_strong, size: 24),
                      Text(
                        aiming ? 'OUT' : 'SCOPE',
                        style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _RoundButton(
                  size: 50,
                  color: Colors.white,
                  onTap: busy || mag == gun.magSize || spare == 0 ? null : onReload,
                  child: const Icon(Icons.autorenew, size: 24),
                ),
              ],
            ),
            const SizedBox(width: 12),
            Listener(
              onPointerDown: busy ? null : (_) => onDown(),
              onPointerUp: (_) => onUp(),
              onPointerCancel: (_) => onUp(),
              child: Container(
                width: 104,
                height: 104,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      (busy ? Colors.white24 : accent).withValues(alpha: 0.55),
                      (busy ? Colors.white10 : accent).withValues(alpha: 0.18),
                    ],
                  ),
                  border: Border.all(color: busy ? Colors.white24 : accent, width: 3),
                  boxShadow: busy ? null : [BoxShadow(color: accent.withValues(alpha: 0.4), blurRadius: 18)],
                ),
                child: Center(
                  child: Text(
                    frozen
                        ? 'FROZEN'
                        : switching
                        ? '...'
                        : reloading
                        ? 'WAIT'
                        : 'FIRE',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: 2),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.size, required this.color, required this.child, this.onTap, this.filled = false});
  final double size;
  final Color color;
  final Widget child;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: filled ? color.withValues(alpha: 0.3) : const Color(0xAA0B0F1A),
          border: Border.all(color: color.withValues(alpha: filled ? 1 : 0.5), width: 2),
        ),
        child: Center(child: child),
      ),
    ),
  );
}

/// "Enemy nearby" as hot or cold. It is only a rough guess from Bluetooth
/// signal strength, so it never shows a distance or a direction.
class RadarChip extends StatelessWidget {
  const RadarChip({super.key, required this.heat});
  final Heat heat;

  @override
  Widget build(BuildContext context) {
    final (label, color, bars) = switch (heat) {
      Heat.close => ('Enemy very close', const Color(0xFFFF4D4D), 3),
      Heat.near => ('Enemy nearby', const Color(0xFFFFA53D), 2),
      Heat.far => ('Enemy in range', const Color(0xFFFFE14D), 1),
      Heat.none => ('No enemy close', Colors.white54, 0),
    };
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.7)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 4,
                height: 6.0 + i * 4,
                margin: const EdgeInsets.only(right: 2),
                decoration: BoxDecoration(
                  color: i < bars ? color : Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12),
            ),
            const SizedBox(width: 4),
            const Text('(approx.)', style: TextStyle(color: Colors.white54, fontSize: 10)),
          ],
        ),
      ),
    );
  }
}
