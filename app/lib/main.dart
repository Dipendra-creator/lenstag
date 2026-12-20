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
  const LensTagApp({super.key, this.home});

  /// The first screen; the home screen unless a preview or test sets another.
  final Widget? home;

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
          primary: neonCyan,
          secondary: neonPink,
          surface: const Color(0xFF0E1430),
        ),
        scaffoldBackgroundColor: const Color(0xFF060914),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.05),
          labelStyle: const TextStyle(color: Colors.white60),
          floatingLabelStyle: const TextStyle(color: neonCyan),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: neonCyan, width: 1.6),
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF151C40),
          contentTextStyle: const TextStyle(color: Colors.white),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: const Color(0xFF0E1430),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? neonCyan : Colors.white54,
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? neonCyan.withValues(alpha: 0.35) : Colors.white12,
          ),
        ),
      ),
      home: home ?? const HomeScreen(),
    );
  }
}
