import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the camera full-screen, cropped (not stretched), so the centre of the
/// screen is the centre of the camera frame, which is where the aim is checked.
class CameraFill extends StatelessWidget {
  const CameraFill({super.key, required this.controller});
  final CameraController? controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c == null || !c.value.isInitialized) {
      return const ColoredBox(color: Colors.black, child: Center(child: CircularProgressIndicator()));
    }
    final size = c.value.previewSize!;
    // previewSize is always given wide; the preview widget turns itself to
    // match the screen, so size the box the same way round as the screen.
    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    final long = size.longestSide, short = size.shortestSide;
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(width: wide ? long : short, height: wide ? short : long, child: CameraPreview(c)),
        ),
      ),
    );
  }
}
