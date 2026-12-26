import 'package:material_ui/material_ui.dart';

import '../vision/people.dart';
import '../vision/target_scanner.dart';

/// Shows the camera full-screen, cropped (not stretched), so the centre of the
/// screen is the centre of the camera picture, which is where the aim is checked.
class CameraFill extends StatelessWidget {
  const CameraFill({super.key, required this.scanner});
  final TargetScanner scanner;

  @override
  Widget build(BuildContext context) {
    final picture = scanner.feed.picture;
    if (picture == null) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(fit: BoxFit.cover, child: picture),
      ),
    );
  }
}

/// Where a box in the camera picture lands on a screen of [size] that shows
/// it with [CameraFill]. [mirrored] for the selfie camera.
Rect onScreen(Box b, Size size, double aspect, {bool mirrored = false}) {
  final w = size.width / size.height > aspect ? size.width : size.height * aspect;
  final h = w / aspect;
  final dx = (size.width - w) / 2, dy = (size.height - h) / 2;
  final l = mirrored ? 1 - b.right : b.left, r = mirrored ? 1 - b.left : b.right;
  return Rect.fromLTRB(dx + l * w, dy + b.top * h, dx + r * w, dy + b.bottom * h);
}
