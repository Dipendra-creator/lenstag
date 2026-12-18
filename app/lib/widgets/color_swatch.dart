import 'package:material_ui/material_ui.dart';

import '../vision/color_math.dart';

Color toColor(Hsv c) {
  final (r, g, b) = c.toRgb();
  return Color.fromARGB(255, r, g, b);
}

/// A round swatch of a player's calibrated colour.
class ColorDot extends StatelessWidget {
  const ColorDot({super.key, required this.color, this.size = 28});
  final Hsv? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = color;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: c == null ? Colors.transparent : toColor(c),
        border: Border.all(color: Colors.white54, width: 2),
      ),
    );
  }
}
