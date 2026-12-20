import 'package:material_ui/material_ui.dart';

import '../main.dart';

/// The app's look outside the camera: deep navy, soft cyan and pink glows,
/// a faint grid, and glassy panels on top.
const inkDeep = Color(0xFF060914);
const inkMid = Color(0xFF0C1230);
const neonViolet = Color(0xFF8B5CFF);

/// Dark backdrop with soft cyan, pink and violet glows and a faint grid. It
/// is a picture drawn ahead of time (see tool/art/), so it costs the phone
/// nothing to show.
class NeonBackground extends StatelessWidget {
  const NeonBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: inkDeep),
        Image.asset('assets/ui/backdrop.png', fit: BoxFit.cover, gaplessPlayback: true),
        child,
      ],
    );
  }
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
      decoration: BoxDecoration(borderRadius: r),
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

/// The LensTag mark: a lens ring with a crosshair.
class LensTagMark extends StatelessWidget {
  const LensTagMark({super.key, this.size = 96});
  final double size;

  @override
  Widget build(BuildContext context) =>
      Image.asset('assets/ui/mark.png', width: size, height: size, filterQuality: FilterQuality.medium);
}

/// "LENSTAG", with "TAG" in the neon gradient (a picture, see tool/art/).
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 44});
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/ui/wordmark.png',
    height: size * 64 / 60,
    filterQuality: FilterQuality.medium,
    semanticLabel: 'LensTag',
  );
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
