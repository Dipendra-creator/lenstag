// The app's look outside the camera: a dark tactical style. Gunmetal panels
// with cut corners, amber for what matters, condensed capitals (Teko) for
// titles and numbers, and Rajdhani for the rest. The backdrop, crest and
// wordmark are pictures made by tool/art/render_art_test.dart.
//
// No live blur, shader masks or sweep gradients: those crashed the graphics
// of Android emulators, and plain fills are lighter on phones too.

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';

const tacInk = Color(0xFF0A0D0C);
const tacPanel = Color(0xFF161B19);
const tacPanelHi = Color(0xFF1F2623);
const tacLine = Color(0xFF2F3833);
const tacText = Color(0xFFEDEFEA);
const tacMuted = Color(0xFF8E9891);
const tacGood = Color(0xFF7BD66B);

/// Titles and numbers: Teko, condensed capitals.
TextStyle tekoStyle(double size, {Color color = tacText, double weight = 600, double spacing = 1}) => TextStyle(
  fontFamily: 'Teko',
  fontSize: size,
  color: color,
  height: 1,
  letterSpacing: spacing,
  fontVariations: [FontVariation.weight(weight)],
);

/// Small spaced capitals for labels.
TextStyle labelStyle({Color color = tacMuted, double size = 12}) =>
    TextStyle(fontFamily: 'Rajdhani', fontSize: size, color: color, fontWeight: FontWeight.w700, letterSpacing: 1.8);

/// A border with the corners cut off, the shape of every panel and button.
BeveledRectangleBorder cutCorners([double cut = 10, BorderSide side = BorderSide.none]) =>
    BeveledRectangleBorder(borderRadius: BorderRadius.circular(cut), side: side);

/// The terrain-map backdrop behind every screen that isn't the camera.
class TacBackground extends StatelessWidget {
  const TacBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: tacInk),
        Image.asset('assets/ui/backdrop.png', fit: BoxFit.cover, gaplessPlayback: true),
        child,
      ],
    );
  }
}

/// A gunmetal panel with cut corners and an optional amber tab on its edge.
class TacPanel extends StatelessWidget {
  const TacPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.accent,
    this.title,
    this.trailing,
    this.opacity = 0.92,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Colours the edge and the tab, for the panel that matters most.
  final Color? accent;
  final String? title;
  final Widget? trailing;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final edge = accent ?? tacLine;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: cutCorners(12, BorderSide(color: edge.withValues(alpha: accent == null ? 1 : 0.75))),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            tacPanelHi.withValues(alpha: opacity),
            tacPanel.withValues(alpha: opacity),
          ],
        ),
      ),
      child: Stack(
        children: [
          if (accent != null) Positioned(left: 18, top: 0, child: Container(width: 34, height: 3, color: accent)),
          Padding(
            padding: padding,
            child: title == null
                ? child
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionLabel(title!, trailing: trailing),
                      const SizedBox(height: 10),
                      child,
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// The main action: a solid amber slab with cut corners and big capitals.
class TacButton extends StatelessWidget {
  const TacButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.color = tacAmber,
    this.height = 54,
    this.fontSize = 26,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  final Color color;
  final double height;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final fg = color.computeLuminance() > 0.4 ? tacInk : Colors.white;
    return Opacity(
      opacity: enabled || busy ? 1 : 0.4,
      child: Material(
        color: color,
        shape: cutCorners(12),
        child: InkWell(
          customBorder: cutCorners(12),
          onTap: enabled
              ? () {
                  HapticFeedback.selectionClick();
                  onPressed!();
                }
              : null,
          child: SizedBox(
            height: height,
            child: Stack(
              children: [
                // Hazard stripes in the corner.
                Positioned(right: 10, top: 0, bottom: 0, child: _Stripes(color: fg.withValues(alpha: 0.18))),
                Center(
                  child: busy
                      ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.6, color: fg))
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (icon != null) ...[
                              Icon(icon, color: fg, size: fontSize * 0.85),
                              const SizedBox(width: 8),
                            ],
                            Padding(
                              padding: EdgeInsets.only(top: fontSize * 0.14),
                              child: Text(label.toUpperCase(), style: tekoStyle(fontSize, color: fg, spacing: 2)),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Stripes extends StatelessWidget {
  const _Stripes({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(26, 0), painter: _StripePainter(color));
}

class _StripePainter extends CustomPainter {
  _StripePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 4;
    for (var x = -size.height; x < size.width; x += 9) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), p);
    }
  }

  @override
  bool shouldRepaint(_StripePainter old) => old.color != color;
}

/// A quieter outlined button with cut corners.
class TacOutlineButton extends StatelessWidget {
  const TacOutlineButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color = tacText,
    this.height = 46,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onPressed == null ? 0.4 : 1,
      child: Material(
        color: tacInk.withValues(alpha: 0.5),
        shape: cutCorners(10, BorderSide(color: color.withValues(alpha: 0.45))),
        child: InkWell(
          customBorder: cutCorners(10),
          onTap: onPressed,
          child: SizedBox(
            height: height,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[Icon(icon, color: color, size: 19), const SizedBox(width: 8)],
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(label.toUpperCase(), style: tekoStyle(21, color: color, spacing: 1.5)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An amber tick and spaced capitals that head a section.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing, this.color = tacAmber});
  final String text;
  final Widget? trailing;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(width: 3, height: 12, color: color),
        const SizedBox(width: 8),
        Text(text.toUpperCase(), style: labelStyle()),
        const Spacer(),
        ?trailing,
      ],
    );
  }
}

/// The LensTag crest.
class LensTagMark extends StatelessWidget {
  const LensTagMark({super.key, this.size = 96});
  final double size;

  @override
  Widget build(BuildContext context) =>
      Image.asset('assets/ui/mark.png', width: size, height: size, filterQuality: FilterQuality.medium);
}

/// "LENSTAG" in condensed capitals, "TAG" in amber.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.height = 48});
  final double height;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/ui/wordmark.png',
    height: height,
    filterQuality: FilterQuality.medium,
    semanticLabel: 'LensTag',
  );
}

/// A dot that blinks, for live things like searching or "ready".
class BlinkDot extends StatefulWidget {
  const BlinkDot({super.key, this.color = tacAmber, this.size = 8});
  final Color color;
  final double size;

  @override
  State<BlinkDot> createState() => _BlinkDotState();
}

class _BlinkDotState extends State<BlinkDot> with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      _t
        ..stop()
        ..value = 1;
    } else if (!_t.isAnimating) {
      _t.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 0.25, end: 1.0).animate(_t),
      child: Container(
        width: widget.size,
        height: widget.size,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        decoration: ShapeDecoration(color: widget.color, shape: cutCorners(widget.size * 0.3)),
      ),
    );
  }
}

/// A small tag with cut corners, like "HOST" or "READY".
class TacTag extends StatelessWidget {
  const TacTag(this.text, {super.key, this.color = tacAmber, this.icon, this.solid = false});
  final String text;
  final Color color;
  final IconData? icon;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final fg = solid ? tacInk : color;
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 2, 7, 1),
      decoration: ShapeDecoration(
        color: solid ? color : color.withValues(alpha: 0.12),
        shape: cutCorners(4, BorderSide(color: color.withValues(alpha: 0.6))),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 11, color: fg), const SizedBox(width: 3)],
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(text.toUpperCase(), style: tekoStyle(14, color: fg, spacing: 1.2)),
          ),
        ],
      ),
    );
  }
}

/// A player's badge: a cut-corner square in their scanned colour (or dark),
/// with their initial, edged in their team colour.
class PlayerBadge extends StatelessWidget {
  const PlayerBadge({super.key, required this.name, this.color, this.edge, this.size = 40});
  final String name;
  final Color? color;
  final Color? edge;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
    final fill = color;
    final light = fill != null && fill.computeLuminance() > 0.45;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: fill ?? tacPanelHi,
        shape: cutCorners(size * 0.22, BorderSide(color: edge ?? tacLine, width: 2)),
      ),
      child: Padding(
        padding: EdgeInsets.only(top: size * 0.1),
        child: Text(
          initial,
          style: tekoStyle(size * 0.62, color: fill == null ? tacText : (light ? tacInk : Colors.white)),
        ),
      ),
    );
  }
}

/// A thin bar made of segments, for shields and progress.
class SegmentBar extends StatelessWidget {
  const SegmentBar({super.key, required this.value, this.segments = 10, this.color = tacAmber, this.height = 8});
  final double value;
  final int segments;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final lit = (value.clamp(0.0, 1.0) * segments).ceil();
    return Row(
      children: [
        for (var i = 0; i < segments; i++)
          Expanded(
            child: Container(
              height: height,
              margin: EdgeInsets.only(right: i == segments - 1 ? 0 : 2),
              color: i < lit ? color : Colors.white.withValues(alpha: 0.10),
            ),
          ),
      ],
    );
  }
}

/// Whether the screen is wide enough for side-by-side columns.
bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 720;
