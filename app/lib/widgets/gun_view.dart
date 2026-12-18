import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../game/weapons.dart';

/// Tells the gun on screen to kick. The game view calls [shoot] on each shot.
class GunController extends ChangeNotifier {
  int shots = 0;
  void shoot() {
    shots++;
    notifyListeners();
  }
}

/// The gun held at the bottom of the screen, pointing at the centre ring. It
/// sways a little while you hold it, kicks back with a muzzle flash and a
/// spent case when it fires, dips while reloading, and drops out of view and
/// comes back up when you change guns.
class GunView extends StatefulWidget {
  const GunView({
    super.key,
    required this.weapon,
    required this.controller,
    this.reloading = false,
    this.lowered = false,
  });

  final WeaponSpec weapon;
  final GunController controller;
  final bool reloading;

  /// Frozen or between rounds: the gun rests out of the way.
  final bool lowered;

  @override
  State<GunView> createState() => _GunViewState();
}

class _Case {
  _Case(this.pos, this.vel, this.spin);
  Offset pos;
  Offset vel;
  double angle = 0;
  final double spin;
  double age = 0;
}

class _GunViewState extends State<GunView> with TickerProviderStateMixin {
  late final Ticker _ticker;
  late final AnimationController _recoil;
  late final AnimationController _swap;
  late final AnimationController _reload;
  late final AnimationController _lower;
  final _cases = <_Case>[];
  final _rng = math.Random();
  Duration _last = Duration.zero;
  double _time = 0;
  double _flashAngle = 0;
  late WeaponSpec _shown;

  @override
  void initState() {
    super.initState();
    _shown = widget.weapon;
    _recoil = AnimationController(vsync: this, duration: const Duration(milliseconds: 170), value: 1);
    _swap = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), value: 1);
    _reload = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
    _lower = AnimationController(vsync: this, duration: const Duration(milliseconds: 300), value: widget.lowered ? 1 : 0);
    if (widget.reloading) _reload.value = 1;
    widget.controller.addListener(_onShot);
    _ticker = createTicker(_tick)..start();
  }

  void _tick(Duration now) {
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = now;
    _time += dt;
    for (final c in _cases) {
      c.age += dt;
      c.vel += Offset(0, 1400 * dt);
      c.pos += c.vel * dt;
      c.angle += c.spin * dt;
    }
    _cases.removeWhere((c) => c.age > 0.7);
    setState(() {});
  }

  void _onShot() {
    _recoil.forward(from: 0);
    _flashAngle = _rng.nextDouble() * math.pi;
    if (_cases.length < 12) {
      _cases.add(_Case(
        Offset.zero,
        Offset(180 + _rng.nextDouble() * 140, -420 - _rng.nextDouble() * 160),
        (_rng.nextDouble() - 0.5) * 30,
      ));
    }
  }

  @override
  void didUpdateWidget(GunView old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onShot);
      widget.controller.addListener(_onShot);
    }
    if (widget.weapon.id != _shown.id) {
      // Drop the old gun, swap the picture at the bottom, bring the new one up.
      _swap.forward(from: 0);
      Future<void>.delayed(const Duration(milliseconds: 160), () {
        if (mounted) setState(() => _shown = widget.weapon);
      });
    }
    if (widget.reloading != old.reloading) {
      widget.reloading ? _reload.forward() : _reload.reverse();
    }
    if (widget.lowered != old.lowered) {
      widget.lowered ? _lower.forward() : _lower.reverse();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onShot);
    _ticker.dispose();
    _recoil.dispose();
    _swap.dispose();
    _reload.dispose();
    _lower.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth, h = box.maxHeight;
      final look = _shown.look;
      final gunW = math.min(look.widthShare * w, look.widthShare * h * 2.1);
      final gunH = gunW * look.pixels.height / look.pixels.width;
      // Put the muzzle just below and left of the centre ring.
      final muzzleAt = Offset(w * 0.63, h * 0.70);
      final left = muzzleAt.dx - look.muzzle.dx * gunW;
      final top = muzzleAt.dy - look.muzzle.dy * gunH;

      // Recoil: a sharp kick that eases off.
      final r = math.pow(1 - _recoil.value, 2).toDouble() * look.kick;
      // Changing guns: down and back up.
      final s = math.sin(_swap.value * math.pi);
      final reload = Curves.easeInOut.transform(_reload.value);
      final lower = Curves.easeInOut.transform(_lower.value);
      final swayX = math.sin(_time * 1.3) * 4 + math.sin(_time * 0.7) * 2;
      final swayY = math.sin(_time * 2.6) * 3;
      final bob = reload * math.sin(_time * 9) * 3;

      final dx = swayX - r * 30;
      final dy = swayY + r * 6 + s * gunH * 1.4 + reload * gunH * 0.35 + bob + lower * gunH * 0.9;
      final angle = -0.10 - r * 0.10 + reload * 0.32 + lower * 0.2;
      final flashing = _recoil.value < 0.4;

      return Stack(
        clipBehavior: Clip.none,
        children: [
          // A soft light from the flash across the bottom of the screen.
          if (flashing)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(muzzleAt.dx / w * 2 - 1, muzzleAt.dy / h * 2 - 1),
                      radius: 0.6,
                      colors: [
                        const Color(0xFFFFC870).withValues(alpha: 0.22 * (1 - _recoil.value / 0.4)),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: left + dx,
            top: top + dy,
            width: gunW,
            height: gunH,
            child: Transform.rotate(
              angle: angle,
              alignment: const Alignment(-0.3, 0.4),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: Image.asset(look.asset, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                  ),
                  if (flashing)
                    Positioned(
                      left: look.muzzle.dx * gunW - look.flashSize * 0.15,
                      top: look.muzzle.dy * gunH - look.flashSize / 2,
                      width: look.flashSize * 1.6,
                      height: look.flashSize,
                      child: CustomPaint(
                        painter: _FlashPainter(
                          progress: _recoil.value / 0.4,
                          spin: _flashAngle,
                          tint: look.accent,
                        ),
                      ),
                    ),
                  for (final c in _cases)
                    Positioned(
                      left: gunW * 0.52 + c.pos.dx,
                      top: gunH * 0.3 + c.pos.dy,
                      child: Transform.rotate(
                        angle: c.angle,
                        child: Opacity(
                          opacity: (1 - c.age / 0.7).clamp(0.0, 1.0),
                          child: Container(
                            width: gunW * 0.035,
                            height: gunW * 0.012,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFFFE29A), Color(0xFFC08A2E)],
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                              ),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    });
  }
}

/// A muzzle flash: a hot white core, a warm star of spikes and a ring of the
/// gun's own glow colour. Drawn fresh each shot at a random twist.
class _FlashPainter extends CustomPainter {
  _FlashPainter({required this.progress, required this.spin, required this.tint});
  final double progress; // 0 at the shot, 1 when gone
  final double spin;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final fade = (1 - progress).clamp(0.0, 1.0);
    final grow = 0.7 + 0.5 * progress;
    final c = Offset(size.height * 0.15 + size.height * 0.35, size.height / 2);
    final rad = size.height / 2 * grow;

    // Outer glow.
    canvas.drawCircle(
      c,
      rad * 1.1,
      Paint()
        ..shader = RadialGradient(colors: [
          tint.withValues(alpha: 0.55 * fade),
          tint.withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: c, radius: rad * 1.1)),
    );

    // Spikes, longest forward along the barrel.
    final spikes = Path();
    const n = 7;
    for (var i = 0; i < n; i++) {
      final a = spin + i * 2 * math.pi / n;
      final forward = math.cos(a).abs();
      final len = rad * (0.55 + 0.45 * forward) * (i.isEven ? 1 : 0.7);
      final tip = c + Offset(math.cos(a) * len * 1.5, math.sin(a) * len * 0.75);
      final l = c + Offset(math.cos(a + 0.35) * rad * 0.22, math.sin(a + 0.35) * rad * 0.22);
      final r = c + Offset(math.cos(a - 0.35) * rad * 0.22, math.sin(a - 0.35) * rad * 0.22);
      spikes
        ..moveTo(l.dx, l.dy)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(r.dx, r.dy)
        ..close();
    }
    canvas.drawPath(spikes, Paint()..color = const Color(0xFFFFB347).withValues(alpha: 0.9 * fade));

    // Forward cone.
    final cone = Path()
      ..moveTo(c.dx, c.dy - rad * 0.25)
      ..lineTo(c.dx + rad * 1.9, c.dy)
      ..lineTo(c.dx, c.dy + rad * 0.25)
      ..close();
    canvas.drawPath(cone, Paint()..color = const Color(0xFFFFE6A8).withValues(alpha: 0.9 * fade));

    // White-hot core.
    canvas.drawCircle(
      c,
      rad * 0.42,
      Paint()
        ..shader = const RadialGradient(colors: [Colors.white, Color(0x00FFF2C8)])
            .createShader(Rect.fromCircle(center: c, radius: rad * 0.42)),
    );
  }

  @override
  bool shouldRepaint(_FlashPainter old) => old.progress != progress || old.spin != spin;
}
