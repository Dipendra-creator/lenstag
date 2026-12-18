import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';

const neonCyan = Color(0xFF22E4FF);
const neonPink = Color(0xFFFF3D9A);
const teamRed = Color(0xFFFF4D4D);
const teamBlue = Color(0xFF3D8BFF);

Color teamColor(String team) => team == 'red' ? teamRed : teamBlue;

/// Side padding that keeps forms and lists at a readable width on a wide,
/// sideways screen.
double wideGutter(BuildContext context, double min) {
  final w = MediaQuery.sizeOf(context).width;
  return w > 640 + 2 * min ? (w - 640) / 2 : min;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // LensTag is played sideways. Either way up works, and the picture flips
  // when you turn the phone over, but it never goes upright.
  SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const LensTagApp());
}

class LensTagApp extends StatelessWidget {
  const LensTagApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LensTag',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: neonCyan,
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0B0F1A),
      ),
      home: const HomeScreen(),
    );
  }
}
