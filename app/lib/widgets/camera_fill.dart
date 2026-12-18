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
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          // previewSize is landscape; the app is portrait.
          child: SizedBox(width: size.height, height: size.width, child: CameraPreview(c)),
        ),
      ),
    );
  }
}
