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
import '../local/practice.dart';
import '../widgets/practice_field.dart';
import '../widgets/tac.dart';
import '../vision/people.dart';
import '../vision/target_scanner.dart';
import '../vision/tracker.dart';
import '../widgets/camera_fill.dart';
import '../widgets/color_swatch.dart';
import '../widgets/gun_view.dart';
import '../widgets/people_marks.dart';

/// The round itself, in landscape: camera, centre ring, the gun in hand, gun
/// slots on the left, ammo, reload and the trigger on the right.
class GameView extends StatefulWidget {
  const GameView({super.key, required this.client, this.practice, this.scanner, this.backdrop, this.look});
  final GameClient client;

  /// Set when playing against bots on this phone.
  final PracticeSession? practice;

  /// For previews and tests of practice: where the phone points.
  @visibleForTesting
  final LookTracker? look;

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
  late final TargetScanner _scanner = widget.scanner ?? TargetScanner(detect: widget.practice == null);

  /// "Enemy nearby", from Bluetooth. Off in previews, tests and practice.
  EnemyRadar? _radar;

  /// Where the phone points, in practice.
  LookTracker? _look;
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
    _syncRivals();
    _scanner.addListener(_refresh);
    _scanner.start();
    if (widget.practice != null) {
      _look = widget.look ?? (LookTracker()..start());
      _look!.addListener(_refresh);
    }
    final room = client.room, myId = client.playerId;
    if (widget.practice == null && widget.scanner == null && room != null && myId != null) {
      _radar = EnemyRadar(
        roomCode: room.code,
        myId: myId,
        others: [
          for (final p in room.players)
            if (p.id != myId) p.id,
        ],
      )..addListener(_refresh);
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
    _syncRivals();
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

  /// Tells the person tracker who is in the game and how they look.
  void _syncRivals() {
    final room = client.room, me = client.me;
    if (room == null || me == null) return;
    _scanner.tracker.rivals = [
      for (final p in room.players)
        if (p.id != me.id)
          Rival(p.id, enemy: p.team != me.team, looks: client.looksOf(p), color: p.color, frozen: p.frozen),
    ];
  }

  /// Who is under the ring right now, if it is an opponent who isn't frozen.
  ({PlayerState player, double confidence, bool head})? _currentTarget() {
    final practice = widget.practice;
    if (practice != null) return _practiceTarget(practice);
    final frame = _scanner.frame;
    final tracker = _scanner.tracker;
    if (frame == null) return null;
    final age = DateTime.now().difference(frame.takenAt).inMilliseconds;
    if (age > math.max(500, tracker.gap.inMilliseconds * 3)) return null;
    return _asTarget(tracker.onRing);
  }

  ({PlayerState player, double confidence, bool head})? _asTarget(RingTarget? hit) {
    final room = client.room, me = client.me;
    if (hit == null || room == null || me == null) return null;
    final target = room.player(hit.playerId);
    if (target == null || target.team == me.team || target.frozen) return null;
    return (player: target, confidence: math.max(room.minConfidence, hit.confidence), head: hit.part == AimPart.head);
  }

  /// In practice: the bot under the crosshair, if any.
  ({PlayerState player, double confidence, bool head})? _practiceTarget(PracticeSession practice) {
    final room = client.room, me = client.me, look = _look;
    if (room == null || me == null || look == null) return null;
    final size = MediaQuery.sizeOf(context);
    final frozen = {
      for (final p in room.players)
        if (p.frozen) p.id,
    };
    final aimed = botUnderCrosshair(
      placeBots(
        practice.bots,
        t: practice.t,
        pace: practice.difficulty.pace,
        yaw: look.yaw,
        pitch: look.pitch,
        size: size,
        zoom: _scanner.zoom,
      ),
      size,
      skip: frozen,
    );
    if (aimed == null) return null;
    final target = room.player(aimed.bot.id);
    if (target == null || target.team == me.team) return null;
    return (player: target, confidence: 0.95, head: aimed.head);
  }

  /// What to write on a person the camera sees.
  PersonMark _markFor(Track t) {
    final p = t.playerId == null ? null : client.room?.player(t.playerId!);
    if (p == null) return (name: null, color: Colors.white54, locked: false);
    return (name: p.name, color: p.frozen ? const Color(0xFF9BE7FF) : teamColor(p.team), locked: true);
  }

  void _restartCamera() {
    _show('Camera restarting');
    _scanner.feed.restart().catchError((Object _) {});
  }

  /// Puts the camera's log on the clipboard, for a player who wants to send
  /// it. Nothing is sent by itself, and there are no pictures in it.
  Future<void> _copyLog() async {
    final text = await _scanner.feed.log().catchError((Object e) => '$e');
    await Clipboard.setData(ClipboardData(text: text));
    _show('Camera log copied');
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
    // Judge the aim at the moment of the shot. The camera picture of that
    // moment may still be on its way, so this can take a blink.
    final aimed = widget.practice != null
        ? Future.value(_currentTarget())
        : _scanner.tracker.judge(now).then(_asTarget);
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
    final locked = await aimed;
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
    _look?.removeListener(_refresh);
    if (widget.look == null) _look?.dispose();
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
          widget.backdrop ?? CameraFill(scanner: _scanner),
          if (widget.practice == null)
            IgnorePointer(
              child: PeopleMarks(scanner: _scanner, nameOf: _markFor),
            ),
          if (widget.practice != null && _look != null) ...[
            // Drag anywhere to look around (on top of turning the phone).
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (d) => _look!.drag(d.delta, MediaQuery.sizeOf(context).width / fieldOfView * _scanner.zoom),
            ),
            IgnorePointer(
              child: PracticeField(
                session: widget.practice!,
                look: _look!,
                zoom: _scanner.zoom,
                frozenIds: {
                  for (final p in room.players)
                    if (p.frozen) p.id,
                },
                shields: {for (final p in room.players) p.id: p.shield},
                shieldMax: room.shieldMax,
              ),
            ),
          ],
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
                    : _scanner.tracker.personOnRing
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
                  edge: target.head ? headRed : teamColor(target.player.team),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (target.player.color != null) ...[
                        ColorDot(color: target.player.color, size: 12),
                        const SizedBox(width: 6),
                      ],
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(target.player.name.toUpperCase(), style: tekoStyle(20, spacing: 1.2)),
                      ),
                      if (target.head) ...[const SizedBox(width: 8), const TacTag('Head', color: headRed, solid: true)],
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
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _ShieldBar(me: me, max: room.shieldMax),
                              const SizedBox(width: 6),
                              _CameraButton(onTap: _restartCamera, onLongPress: _copyLog),
                            ],
                          ),
                          if (widget.practice != null) ...[
                            const SizedBox(height: 6),
                            RadarChip(heat: widget.practice!.heat, practice: true),
                          ] else if (_radar?.available ?? false) ...[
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
                    child: _ScorePlate(red: room.scoreRed, blue: room.scoreBlue, secs: secs, myTeam: me?.team),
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
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 2),
                  decoration: ShapeDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    shape: cutCorners(8, const BorderSide(color: tacAmber)),
                  ),
                  child: Text(_banner.toUpperCase(), style: tekoStyle(28, color: tacAmber, spacing: 2)),
                ),
              ),
            ),
          if (_scanner.error != null || _scanner.stopped)
            Align(
              alignment: const Alignment(0, -0.35),
              child: _Pill(
                edge: tacAlert,
                child: Text(
                  _scanner.error ?? 'Camera stopped. Starting it again...',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          if (frozen)
            IgnorePointer(
              child: ColoredBox(
                color: const Color(0x6640B8E8),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('FROZEN', style: tekoStyle(64, spacing: 6)),
                      Text(
                        'BACK IN ${(me!.frozenMs / 1000).ceil()}',
                        style: tekoStyle(30, color: const Color(0xFFDFF7FF), spacing: 3),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (!client.connected)
            const Align(
              alignment: Alignment(0, -0.75),
              child: Text(
                'Reconnecting...',
                style: TextStyle(color: tacAlert, fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }
}

const headRed = Color(0xFFFF5A3C);

/// Tap: start the camera again. Hold: copy its log.
class _CameraButton extends StatelessWidget {
  const _CameraButton({required this.onTap, required this.onLongPress});
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Restart camera',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: const _Pill(child: Icon(Icons.sync, size: 20, color: tacMuted)),
    ),
  );
}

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
  const _Pill({required this.child, this.edge});
  final Widget child;
  final Color? edge;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    decoration: ShapeDecoration(
      color: const Color(0xB00A0D0C),
      shape: cutCorners(7, BorderSide(color: (edge ?? Colors.white).withValues(alpha: edge == null ? 0.14 : 0.8))),
    ),
    child: child,
  );
}

/// Top middle: red score, clock, blue score, in a cut-corner plate.
class _ScorePlate extends StatelessWidget {
  const _ScorePlate({required this.red, required this.blue, required this.secs, this.myTeam});
  final int red;
  final int blue;
  final int secs;
  final String? myTeam;

  @override
  Widget build(BuildContext context) {
    Widget side(int score, String team) => Container(
      width: 52,
      height: 38,
      alignment: Alignment.center,
      padding: const EdgeInsets.only(top: 4),
      decoration: ShapeDecoration(
        color: teamColor(team).withValues(alpha: 0.85),
        shape: cutCorners(7, myTeam == team ? const BorderSide(color: Colors.white, width: 1.5) : BorderSide.none),
      ),
      child: Text('$score', style: tekoStyle(30, color: Colors.white)),
    );
    final low = secs <= 30;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        side(red, 'red'),
        Container(
          height: 38,
          padding: const EdgeInsets.fromLTRB(14, 5, 14, 0),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          decoration: ShapeDecoration(
            color: const Color(0xC00A0D0C),
            shape: cutCorners(7, const BorderSide(color: tacLine)),
          ),
          child: Text(
            '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}',
            style: tekoStyle(30, color: low ? tacAlert : tacText, spacing: 2),
          ),
        ),
        side(blue, 'blue'),
      ],
    );
  }
}

class _ShieldBar extends StatelessWidget {
  const _ShieldBar({required this.me, required this.max});
  final PlayerState me;
  final int max;

  @override
  Widget build(BuildContext context) {
    final share = (me.shield / max).clamp(0.0, 1.0);
    final color = share > 0.5
        ? tacText
        : share > 0.25
        ? tacAmber
        : tacAlert;
    return _Pill(
      child: SizedBox(
        width: 190,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(width: 4, height: 16, color: teamColor(me.team)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    me.name.toUpperCase(),
                    overflow: TextOverflow.ellipsis,
                    style: tekoStyle(18, spacing: 1.2),
                  ),
                ),
                const Icon(Icons.shield_outlined, size: 14, color: tacMuted),
                const SizedBox(width: 3),
                Text('${me.shield}', style: tekoStyle(22, color: color)),
              ],
            ),
            const SizedBox(height: 3),
            SegmentBar(value: share, segments: 10, color: color, height: 7),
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
                    (l.shooter?.name ?? '?').toUpperCase(),
                    style: tekoStyle(17, color: teamColor(l.shooter?.team ?? ''), spacing: 0.8),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(l.weapon.toUpperCase(), style: tekoStyle(14, color: tacMuted, spacing: 1)),
                  ),
                  if (l.headshot) const Icon(Icons.gps_fixed, size: 13, color: headRed),
                  if (l.headshot) const SizedBox(width: 6),
                  Text(
                    (l.target?.name ?? '?').toUpperCase(),
                    style: tekoStyle(17, color: teamColor(l.target?.team ?? ''), spacing: 0.8),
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
        for (var i = 0; i < weapons.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: GestureDetector(
              onTap: () => onPick(weapons[i]),
              child: _GunCard(weapon: weapons[i], index: i, me: me, on: selected == weapons[i].id),
            ),
          ),
      ],
    );
  }
}

class _GunCard extends StatelessWidget {
  const _GunCard({required this.weapon, required this.index, required this.me, required this.on});
  final WeaponSpec weapon;
  final int index;
  final PlayerState me;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final w = weapon;
    final rounds = me.mags[w.id] ?? 0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: 112,
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
      decoration: ShapeDecoration(
        color: on ? tacAmber.withValues(alpha: 0.20) : const Color(0xB00A0D0C),
        shape: cutCorners(
          7,
          BorderSide(color: on ? tacAmber : Colors.white.withValues(alpha: 0.14), width: on ? 1.6 : 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('${index + 1}', style: tekoStyle(14, color: on ? tacAmber : tacMuted)),
              const SizedBox(width: 6),
              Expanded(
                child: SizedBox(
                  height: 20,
                  child: Image.asset(w.look.asset, fit: BoxFit.contain, alignment: Alignment.centerLeft),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  w.name.split(' ').first.toUpperCase(),
                  style: tekoStyle(15, color: on ? tacText : tacMuted, spacing: 1),
                ),
              ),
              Text('$rounds', style: tekoStyle(16, color: rounds == 0 ? tacAlert : tacText)),
            ],
          ),
        ],
      ),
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
    final low = mag <= gun.magSize ~/ 4;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _Pill(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${gun.name}  ·  ${gun.caliber}${gun.auto ? '  ·  AUTO' : ''}'.toUpperCase(),
                style: tekoStyle(14, color: tacAmber, spacing: 1.2),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(reloading ? '--' : '$mag', style: tekoStyle(42, color: low ? tacAlert : tacText)),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5, left: 4),
                    child: Text('/ $spare', style: tekoStyle(20, color: tacMuted)),
                  ),
                ],
              ),
              if (reloading) Text('RELOADING', style: tekoStyle(15, color: tacAmber, spacing: 3)),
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
                  color: aiming ? tacAmber : Colors.white,
                  filled: aiming,
                  onTap: busy ? null : onScope,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(aiming ? Icons.zoom_out : Icons.center_focus_strong, size: 22),
                      Text(aiming ? 'OUT' : 'SCOPE', style: tekoStyle(13, spacing: 1)),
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
                width: 108,
                height: 108,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (busy ? Colors.white24 : tacAmber).withValues(alpha: busy ? 0.15 : 0.28),
                  border: Border.all(color: busy ? Colors.white24 : tacAmber, width: 3),
                ),
                child: Container(
                  margin: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: (busy ? Colors.white24 : tacAmber).withValues(alpha: 0.6), width: 1.5),
                  ),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        frozen
                            ? 'FROZEN'
                            : switching
                            ? '...'
                            : reloading
                            ? 'WAIT'
                            : 'FIRE',
                        style: tekoStyle(28, spacing: 3),
                      ),
                    ),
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
          color: filled ? color.withValues(alpha: 0.3) : const Color(0xB00A0D0C),
          border: Border.all(color: color.withValues(alpha: filled ? 1 : 0.5), width: 2),
        ),
        child: Center(child: child),
      ),
    ),
  );
}

/// "Enemy nearby" as hot or cold. In a real game it is only a rough guess
/// from Bluetooth signal strength, so it never shows a distance or direction.
class RadarChip extends StatelessWidget {
  const RadarChip({super.key, required this.heat, this.practice = false});
  final Heat heat;

  /// In practice the heat comes from the bots' made-up distances.
  final bool practice;

  @override
  Widget build(BuildContext context) {
    final (label, color, bars) = switch (heat) {
      Heat.close => ('Enemy very close', tacAlert, 3),
      Heat.near => ('Enemy nearby', const Color(0xFFFF9A3C), 2),
      Heat.far => ('Enemy in range', tacAmber, 1),
      Heat.none => ('No enemy close', tacMuted, 0),
    };
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 3),
        decoration: ShapeDecoration(
          color: const Color(0xB00A0D0C),
          shape: cutCorners(6, BorderSide(color: color.withValues(alpha: 0.7))),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Icon(Icons.radar, size: 15, color: tacMuted),
            const SizedBox(width: 6),
            for (var i = 0; i < 3; i++)
              Container(
                width: 4,
                height: 6.0 + i * 4,
                margin: const EdgeInsets.only(right: 2, bottom: 3),
                color: i < bars ? color : Colors.white24,
              ),
            const SizedBox(width: 6),
            Text(label.toUpperCase(), style: tekoStyle(16, color: color, spacing: 1)),
            const SizedBox(width: 4),
            Text(practice ? '(BOTS)' : '(APPROX.)', style: tekoStyle(13, color: tacMuted)),
          ],
        ),
      ),
    );
  }
}
