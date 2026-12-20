import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../main.dart';

/// The app's look outside the camera: deep navy, soft cyan and pink glows,
/// a faint grid, and glassy panels on top.
const inkDeep = Color(0xFF060914);
const inkMid = Color(0xFF0C1230);
const neonViolet = Color(0xFF8B5CFF);

/// Dark backdrop with slowly drifting glows and a faint grid.
class NeonBackground extends StatefulWidget {
  const NeonBackground({super.key, required this.child, this.animate = true});
  final Widget child;
  final bool animate;

  @override
  State<NeonBackground> createState() => _NeonBackgroundState();
}

class _NeonBackgroundState extends State<NeonBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(vsync: this, duration: const Duration(seconds: 18));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _runIfAllowed(context, _t, widget.animate);
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _t,
            builder: (context, _) => CustomPaint(painter: _BackdropPainter(_t.value)),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [inkDeep, inkMid, inkDeep],
        ).createShader(rect),
    );
    final a = t * 2 * math.pi;
    void glow(Offset c, double r, Color color) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    final s = size.shortestSide;
    glow(
      Offset(size.width * (0.18 + 0.05 * math.cos(a)), size.height * (0.2 + 0.06 * math.sin(a))),
      s * 0.75,
      neonCyan.withValues(alpha: 0.16),
    );
    glow(
      Offset(size.width * (0.85 + 0.04 * math.sin(a)), size.height * (0.85 + 0.05 * math.cos(a))),
      s * 0.8,
      neonPink.withValues(alpha: 0.14),
    );
    glow(
      Offset(size.width * 0.55, size.height * (0.05 + 0.04 * math.sin(a * 2))),
      s * 0.5,
      neonViolet.withValues(alpha: 0.10),
    );

    // A faint grid, fading towards the top.
    final grid = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [Colors.white.withValues(alpha: 0.06), Colors.white.withValues(alpha: 0)],
      ).createShader(rect)
      ..strokeWidth = 1;
    const gap = 36.0;
    final shift = (t * gap * 4) % gap;
    for (var x = -gap + shift; x < size.width; x += gap) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var y = shift; y < size.height; y += gap) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.t != t;
}

/// A frosted panel with a thin bright edge.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = 24,
    this.glow,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  /// A coloured edge and shadow, for the panel that matters most on a screen.
  final Color? glow;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [if (glow != null) BoxShadow(color: glow!.withValues(alpha: 0.18), blurRadius: 40, spreadRadius: 2)],
      ),
      // No backdrop blur: the backdrop is soft glows anyway, and blurring an
      // animated background every frame costs slower phones a lot.
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: r,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [const Color(0xFF1A2348).withValues(alpha: 0.82), const Color(0xFF0E1430).withValues(alpha: 0.72)],
          ),
          border: Border.all(color: (glow ?? Colors.white).withValues(alpha: glow == null ? 0.10 : 0.35)),
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// The big call-to-action button: a bright gradient with a glow.
class NeonButton extends StatelessWidget {
  const NeonButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.colors = const [neonCyan, Color(0xFF3D8BFF)],
    this.height = 56,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  final List<Color> colors;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: enabled || busy ? 1 : 0.45,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(colors: colors),
          boxShadow: [
            if (enabled)
              BoxShadow(
                color: colors.first.withValues(alpha: 0.30),
                blurRadius: 24,
                spreadRadius: -4,
                offset: const Offset(0, 8),
              ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: enabled ? onPressed : null,
            child: SizedBox(
              height: height,
              child: Center(
                child: busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.6, color: inkDeep),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (icon != null) ...[Icon(icon, color: inkDeep, size: 22), const SizedBox(width: 10)],
                          Text(
                            label,
                            style: const TextStyle(
                              color: inkDeep,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A quiet outlined button for second choices.
class GhostButton extends StatelessWidget {
  const GhostButton({super.key, required this.label, required this.onPressed, this.icon, this.color = Colors.white});
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 20),
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        minimumSize: const Size.fromHeight(48),
        side: BorderSide(color: color.withValues(alpha: 0.28)),
        backgroundColor: Colors.white.withValues(alpha: 0.03),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}

/// Small spaced-out capitals that head a section.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          text.toUpperCase(),
          style: const TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.6),
        ),
        const Spacer(),
        ?trailing,
      ],
    );
  }
}

/// The LensTag mark: a lens ring with a crosshair, gently turning.
class LensTagMark extends StatefulWidget {
  const LensTagMark({super.key, this.size = 96, this.animate = true});
  final double size;
  final bool animate;

  @override
  State<LensTagMark> createState() => _LensTagMarkState();
}

class _LensTagMarkState extends State<LensTagMark> with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(vsync: this, duration: const Duration(seconds: 6));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _runIfAllowed(context, _t, widget.animate);
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _t,
          builder: (context, _) => CustomPaint(painter: _MarkPainter(_t.value)),
        ),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final sweep = SweepGradient(
      colors: const [neonCyan, neonViolet, neonPink, neonCyan],
      transform: GradientRotation(t * 2 * math.pi),
    ).createShader(Rect.fromCircle(center: c, radius: r));

    // Soft glow behind.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(colors: [neonCyan.withValues(alpha: 0.25), neonCyan.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // Outer ring in segments, turning.
    final outer = Paint()
      ..shader = sweep
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.07
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 4; i++) {
      final start = t * 2 * math.pi + i * math.pi / 2 + 0.18;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.86), start, math.pi / 2 - 0.36, false, outer);
    }

    // Inner lens.
    canvas.drawCircle(
      c,
      r * 0.52,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.05
        ..color = Colors.white.withValues(alpha: 0.9),
    );
    canvas.drawCircle(
      c,
      r * 0.36,
      Paint()
        ..shader = const RadialGradient(colors: [Color(0xFF2A3A7A), inkDeep])
            .createShader(Rect.fromCircle(center: c, radius: r * 0.36)),
    );

    // Crosshair ticks.
    final tick = Paint()
      ..color = neonCyan
      ..strokeWidth = r * 0.06
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 4; i++) {
      final ang = i * math.pi / 2;
      final d = Offset(math.cos(ang), math.sin(ang));
      canvas.drawLine(c + d * (r * 0.62), c + d * (r * 0.74), tick);
    }

    // Pulsing centre dot.
    final pulse = 0.5 + 0.5 * math.sin(t * 2 * math.pi * 3);
    canvas.drawCircle(c, r * (0.08 + 0.03 * pulse), Paint()..color = neonPink);
    canvas.drawCircle(c, r * (0.16 + 0.06 * pulse), Paint()..color = neonPink.withValues(alpha: 0.25 * (1 - pulse)));
    // Lens glint.
    canvas.drawCircle(c + Offset(-r * 0.14, -r * 0.14), r * 0.06, Paint()..color = Colors.white.withValues(alpha: 0.7));
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.t != t;
}

/// "LENSTAG" with the second half in the neon gradient.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 44});
  final double size;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: size, fontWeight: FontWeight.w900, letterSpacing: size * 0.06, height: 1);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('LENS', style: style.copyWith(color: Colors.white)),
        ShaderMask(
          shaderCallback: (b) => const LinearGradient(colors: [neonCyan, neonPink]).createShader(b),
          child: Text('TAG', style: style.copyWith(color: Colors.white)),
        ),
      ],
    );
  }
}

/// A dot that softly pulses, for "live" things like searching.
class PulseDot extends StatefulWidget {
  const PulseDot({super.key, this.color = neonCyan, this.size = 10});
  final Color color;
  final double size;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _runIfAllowed(context, _t, true);
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox.square(
      dimension: s * 2.4,
      child: AnimatedBuilder(
        animation: _t,
        builder: (context, _) => Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: s * (1 + 1.4 * _t.value),
              height: s * (1 + 1.4 * _t.value),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.color.withValues(alpha: 0.35 * (1 - _t.value)),
              ),
            ),
            Container(
              width: s,
              height: s,
              decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small rounded tag, like "Host" or "Scanned".
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color = neonCyan, this.icon});
  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: color), const SizedBox(width: 4)],
          Text(
            text,
            style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

/// A round avatar: the player's scanned colour, or their initial on glass.
class PlayerAvatar extends StatelessWidget {
  const PlayerAvatar({super.key, required this.name, this.color, this.ring, this.size = 40});
  final String name;
  final Color? color;
  final Color? ring;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
    final fill = color;
    final light = fill != null && fill.computeLuminance() > 0.45;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill ?? Colors.white.withValues(alpha: 0.06),
        border: Border.all(color: (ring ?? Colors.white).withValues(alpha: ring == null ? 0.2 : 0.9), width: 2),
        boxShadow: [if (ring != null) BoxShadow(color: ring!.withValues(alpha: 0.35), blurRadius: 12)],
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          fontWeight: FontWeight.w900,
          fontSize: size * 0.42,
          color: fill == null ? Colors.white70 : (light ? inkDeep : Colors.white),
        ),
      ),
    );
  }
}

/// Whether the screen is wide enough for two columns side by side.
bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 720;

/// Loops [t] unless the phone asks for fewer animations (or [want] is off),
/// in which case it rests at a still frame.
void _runIfAllowed(BuildContext context, AnimationController t, bool want) {
  final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  if (want && !still) {
    if (!t.isAnimating) t.repeat();
  } else {
    t.stop();
    t.value = 0.3;
  }
}
