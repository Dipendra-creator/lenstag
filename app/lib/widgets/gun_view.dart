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

/// The gun you hold, seen from behind. At the hip it sits at the bottom
/// right with its barrel pointing at the centre ring. Scoped in, you look
/// down its sights at the ring; the sniper's scope fills the screen instead.
/// It sways a little, kicks with a muzzle flash and a spent case when it
/// fires, dips while reloading, and drops out of view when you change guns.
class GunView extends StatefulWidget {
  const GunView({
    super.key,
    required this.weapon,
    required this.controller,
    this.reloading = false,
    this.lowered = false,
    this.aiming = false,
    this.reticleColor,
  });

  final WeaponSpec weapon;
  final GunController controller;
  final bool reloading;

  /// Frozen or between rounds: the gun rests out of the way.
  final bool lowered;

  /// Scoped in (aiming down the sights).
  final bool aiming;

  /// Colour for the sight's reticle, such as the team colour of whoever is
  /// in it. Defaults to the gun's own glow colour.
  final Color? reticleColor;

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
  late final AnimationController _aim;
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
    _lower = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: widget.lowered ? 1 : 0,
    );
    _aim = AnimationController(vsync: this, duration: const Duration(milliseconds: 180), value: widget.aiming ? 1 : 0);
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
      c.vel += Offset(0, 2600 * dt);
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
      // Reference pixels per second: out to the right and up.
      _cases.add(
        _Case(
          Offset.zero,
          Offset(380 + _rng.nextDouble() * 240, -700 - _rng.nextDouble() * 260),
          (_rng.nextDouble() - 0.5) * 30,
        ),
      );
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
    if (widget.aiming != old.aiming) {
      widget.aiming ? _aim.forward() : _aim.reverse();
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
    _aim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final size = Size(box.maxWidth, box.maxHeight);
        final s = size.height / FpPose.frame.height;
        final centre = size.center(Offset.zero);
        Offset toScreen(Offset ref) => centre + (ref - FpPose.centre) * s;

        final look = _shown.look;
        final aim = Curves.easeOut.transform(_aim.value);
        final r = math.pow(1 - _recoil.value, 2).toDouble() * look.kick;
        final swap = math.sin(_swap.value * math.pi);
        final reload = Curves.easeInOut.transform(_reload.value);
        final lower = Curves.easeInOut.transform(_lower.value);
        final steady = 1 - 0.7 * aim;
        final sway = Offset(
          (math.sin(_time * 1.3) * 7 + math.sin(_time * 0.7) * 4) * steady,
          math.sin(_time * 2.6) * 5 * steady,
        );
        final bob = reload * math.sin(_time * 9) * 5;
        final flashing = _recoil.value < 0.4;
        final flashT = (_recoil.value / 0.4).clamp(0.0, 1.0);
        final reticle = widget.reticleColor ?? look.accent;

        // Shared drop for changing guns, reloading and resting (reference px).
        final drop = swap * 520 + reload * 170 + bob + lower * 600;

        final layers = <Widget>[];

        // Held at the hip: fades and slides toward the middle as you scope in.
        if (aim < 1) {
          final pose = look.hip;
          final pivot = toScreen(pose.pivot);
          final towardCentre = (FpPose.centre - pose.muzzle) * 0.35 * aim;
          final shift = (sway + Offset(r * 26, r * 30 + drop) + towardCentre) * s;
          final angle = r * 0.07 + reload * 0.22 + swap * 0.25 + lower * 0.15;
          final m = Matrix4.identity()
            ..translateByDouble(shift.dx, shift.dy, 0, 1)
            ..translateByDouble(pivot.dx, pivot.dy, 0, 1)
            ..rotateZ(angle)
            ..scaleByDouble(1 + r * 0.04, 1 + r * 0.04, 1, 1)
            ..translateByDouble(-pivot.dx, -pivot.dy, 0, 1);
          layers.add(
            _poseLayer(
              pose: pose,
              toScreen: toScreen,
              s: s,
              transform: m,
              opacity: 1 - aim,
              flash: flashing && aim < 0.5,
              flashT: flashT,
              frontal: false,
              look: look,
            ),
          );
        }

        // Looking down the sights.
        final ads = look.ads;
        if (aim > 0 && ads != null) {
          final pivot = toScreen(ads.pivot);
          final shift = (sway * 0.5 + Offset(0, r * 16 + drop + (1 - aim) * 140)) * s;
          final m = Matrix4.identity()
            ..translateByDouble(shift.dx, shift.dy, 0, 1)
            ..translateByDouble(pivot.dx, pivot.dy, 0, 1)
            ..rotateZ(r * 0.012)
            ..scaleByDouble(1 + r * 0.05, 1 + r * 0.05, 1, 1)
            ..translateByDouble(-pivot.dx, -pivot.dy, 0, 1);
          layers.add(
            _poseLayer(
              pose: ads,
              toScreen: toScreen,
              s: s,
              transform: m,
              opacity: aim,
              flash: flashing && aim >= 0.5,
              flashT: flashT,
              frontal: true,
              look: look,
            ),
          );
          if (look.sight != SightKind.iron) {
            layers.add(
              Positioned.fill(
                child: Opacity(
                  opacity: aim,
                  child: Transform.translate(
                    offset: Offset(sway.dx * 0.15, sway.dy * 0.15) * s,
                    child: CustomPaint(
                      painter: _DotSightPainter(kind: look.sight, color: reticle, scale: s),
                    ),
                  ),
                ),
              ),
            );
          }
        }

        // The sniper scope: the gun is out of view and the lens fills the screen.
        if (aim > 0 && ads == null) {
          final kick = Offset(0, r * 38 + drop * 0.3) * s + sway * 0.25 * s;
          layers.add(
            Positioned.fill(
              child: Opacity(
                opacity: aim,
                child: CustomPaint(
                  painter: _ScopePainter(color: reticle, offset: kick, flash: flashing ? 1 - flashT : 0, zoomIn: aim),
                ),
              ),
            ),
          );
        }

        return Stack(
          clipBehavior: Clip.none,
          children: [
            // A soft light from the flash across the screen.
            if (flashing)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: _alignmentOf(toScreen(aim > 0.5 && ads != null ? ads.muzzle : look.hip.muzzle), size),
                      radius: 0.7,
                      colors: [
                        const Color(0xFFFFC870).withValues(alpha: 0.24 * (1 - flashT)),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ...layers,
          ],
        );
      },
    );
  }

  Alignment _alignmentOf(Offset p, Size size) => Alignment(p.dx / size.width * 2 - 1, p.dy / size.height * 2 - 1);

  Widget _poseLayer({
    required FpPose pose,
    required Offset Function(Offset) toScreen,
    required double s,
    required Matrix4 transform,
    required double opacity,
    required bool flash,
    required double flashT,
    required bool frontal,
    required GunLook look,
  }) {
    final topLeft = toScreen(pose.rect.topLeft);
    final muzzle = toScreen(pose.muzzle);
    final port = toScreen(pose.port);
    // The barrel points from the muzzle at the centre ring.
    final aimDir = FpPose.centre - pose.muzzle;
    final flashAngle = math.atan2(aimDir.dy, aimDir.dx);
    final flashSize = look.flashSize * s * (frontal ? 1.5 : 1.1);
    final caseSize = (frontal ? 22.0 : 30.0) * s;

    return Positioned.fill(
      child: Opacity(
        opacity: opacity.clamp(0.0, 1.0),
        child: Transform(
          transform: transform,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Seen along the barrel, the flash is behind the gun; from the
              // hip it bursts out in front of the muzzle.
              if (flash && frontal) _flash(muzzle, flashSize, 0, flashT, look.accent, frontal: true),
              Positioned(
                left: topLeft.dx,
                top: topLeft.dy,
                width: pose.rect.width * s,
                height: pose.rect.height * s,
                child: Image.asset(
                  pose.asset,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                ),
              ),
              if (flash && !frontal) _flash(muzzle, flashSize, flashAngle, flashT, look.accent, frontal: false),
              for (final c in _cases)
                Positioned(
                  left: port.dx + c.pos.dx * s - caseSize / 2,
                  top: port.dy + c.pos.dy * s,
                  child: Transform.rotate(
                    angle: c.angle,
                    child: Opacity(
                      opacity: (1 - c.age / 0.7).clamp(0.0, 1.0),
                      child: Container(
                        width: caseSize,
                        height: caseSize * 0.36,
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
    );
  }

  Widget _flash(Offset at, double size, double angle, double t, Color tint, {required bool frontal}) {
    final w = frontal ? size : size * 1.8;
    return Positioned(
      left: at.dx - size / 2,
      top: at.dy - size / 2,
      width: w,
      height: size,
      child: Transform.rotate(
        angle: angle,
        alignment: Alignment(-1 + size / w, 0),
        child: CustomPaint(
          painter: _FlashPainter(progress: t, spin: _flashAngle, tint: tint, frontal: frontal),
        ),
      ),
    );
  }
}

/// A muzzle flash: a hot white core, a warm star of spikes and a ring of the
/// gun's own glow colour. From the side it throws a cone forward; seen down
/// the barrel it is a round burst. Its centre is at (height/2, height/2).
class _FlashPainter extends CustomPainter {
  _FlashPainter({required this.progress, required this.spin, required this.tint, required this.frontal});
  final double progress; // 0 at the shot, 1 when gone
  final double spin;
  final Color tint;
  final bool frontal;

  @override
  void paint(Canvas canvas, Size size) {
    final fade = (1 - progress).clamp(0.0, 1.0);
    final grow = 0.7 + 0.5 * progress;
    final c = Offset(size.height / 2, size.height / 2);
    final rad = size.height / 2 * grow;

    canvas.drawCircle(
      c,
      rad * 1.1,
      Paint()
        ..shader = RadialGradient(
          colors: [
            tint.withValues(alpha: 0.55 * fade),
            tint.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: rad * 1.1)),
    );

    final spikes = Path();
    const n = 7;
    for (var i = 0; i < n; i++) {
      final a = spin + i * 2 * math.pi / n;
      final forward = frontal ? 1.0 : math.cos(a).abs();
      final len = rad * (0.55 + 0.45 * forward) * (i.isEven ? 1 : 0.7);
      final stretch = frontal ? 1.0 : 1.5;
      final tip = c + Offset(math.cos(a) * len * stretch, math.sin(a) * len * (frontal ? 1 : 0.75));
      final l = c + Offset(math.cos(a + 0.35) * rad * 0.22, math.sin(a + 0.35) * rad * 0.22);
      final r = c + Offset(math.cos(a - 0.35) * rad * 0.22, math.sin(a - 0.35) * rad * 0.22);
      spikes
        ..moveTo(l.dx, l.dy)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(r.dx, r.dy)
        ..close();
    }
    canvas.drawPath(spikes, Paint()..color = const Color(0xFFFFB347).withValues(alpha: 0.9 * fade));

    if (!frontal) {
      final cone = Path()
        ..moveTo(c.dx, c.dy - rad * 0.25)
        ..lineTo(c.dx + rad * 1.9, c.dy)
        ..lineTo(c.dx, c.dy + rad * 0.25)
        ..close();
      canvas.drawPath(cone, Paint()..color = const Color(0xFFFFE6A8).withValues(alpha: 0.9 * fade));
    }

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

/// The glowing reticle in a red-dot or holographic sight, at the centre.
class _DotSightPainter extends CustomPainter {
  _DotSightPainter({required this.kind, required this.color, required this.scale});
  final SightKind kind;
  final Color color;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final glow = Paint()..color = color.withValues(alpha: 0.35);
    final core = Paint()..color = Color.lerp(color, Colors.white, 0.35)!;
    if (kind == SightKind.redDot) {
      canvas.drawCircle(c, 9 * scale, glow);
      canvas.drawCircle(c, 4.5 * scale, core);
      return;
    }
    // Holographic: a ring with a dot and four short ticks.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2 * scale
      ..color = color.withValues(alpha: 0.9);
    final halo = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9 * scale
      ..color = color.withValues(alpha: 0.22);
    final r = 46 * scale;
    canvas.drawCircle(c, r, halo);
    canvas.drawCircle(c, r, ring);
    for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)]) {
      canvas.drawLine(c + d * (r - 10 * scale), c + d * (r + 6 * scale), ring);
    }
    canvas.drawCircle(c, 7 * scale, glow);
    canvas.drawCircle(c, 3.6 * scale, core);
  }

  @override
  bool shouldRepaint(_DotSightPainter old) => old.color != color || old.kind != kind || old.scale != scale;
}

/// The sniper scope: black all round a round lens, with crosshairs, range
/// marks and a faint rim of light. [offset] moves the lens for recoil.
class _ScopePainter extends CustomPainter {
  _ScopePainter({required this.color, required this.offset, required this.flash, required this.zoomIn});
  final Color color;
  final Offset offset;
  final double flash;
  final double zoomIn;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero) + offset;
    final r = size.height * (0.40 + 0.06 * zoomIn);
    final lens = Rect.fromCircle(center: c, radius: r);

    // Everything outside the lens is the inside of the scope tube.
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(lens);
    canvas.drawPath(outside, Paint()..color = const Color(0xFF020306));

    // Dark rim fading into the lens, like looking through glass.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x00000000), Color(0x00000000), Color(0x99000000), Color(0xFF000000)],
          stops: [0, 0.82, 0.95, 1],
        ).createShader(lens),
    );
    canvas.drawCircle(
      c,
      r * 0.985,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.012
        ..color = const Color(0xFF6FD3FF).withValues(alpha: 0.25),
    );

    // Crosshair: thick posts from the edge, thin lines in the middle.
    final thick = Paint()
      ..color = Colors.black
      ..strokeWidth = r * 0.03;
    final thin = Paint()
      ..color = Colors.black
      ..strokeWidth = math.max(1.2, r * 0.006);
    final inner = r * 0.38;
    for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1)]) {
      canvas.drawLine(c + d * r, c + d * inner, thick);
    }
    canvas.drawLine(c + Offset(0, -r), c + Offset(0, -inner), thin);
    canvas.drawLine(c + Offset(-inner, 0), c + Offset(inner, 0), thin);
    canvas.drawLine(c + Offset(0, -inner), c + Offset(0, inner), thin);
    final dot = Paint()..color = Colors.black;
    for (var i = 1; i <= 4; i++) {
      final g = inner * i / 5;
      for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1)]) {
        canvas.drawCircle(c + d * g, r * 0.008, dot);
      }
    }
    canvas.drawCircle(c, r * 0.016, Paint()..color = color.withValues(alpha: 0.35));
    canvas.drawCircle(c, r * 0.007, Paint()..color = color);

    if (flash > 0) {
      final at = c + Offset(0, r * 0.55);
      canvas.drawCircle(
        at,
        r * 0.9,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFFD28A).withValues(alpha: 0.45 * flash),
              const Color(0x00FFD28A),
            ],
          ).createShader(Rect.fromCircle(center: at, radius: r * 0.9)),
      );
    }
  }

  @override
  bool shouldRepaint(_ScopePainter old) =>
      old.color != color || old.offset != offset || old.flash != flash || old.zoomIn != zoomIn;
}
