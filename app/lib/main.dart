import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';

/// Amber: the colour of what matters on screen (main buttons, your aim).
const tacAmber = Color(0xFFFFB21E);

/// For warnings and errors.
const tacAlert = Color(0xFFFF5A3C);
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
        fontFamily: 'Rajdhani',
        colorScheme: ColorScheme.fromSeed(
          seedColor: tacAmber,
          brightness: Brightness.dark,
          primary: tacAmber,
          onPrimary: const Color(0xFF0A0D0C),
          secondary: tacAmber,
          error: tacAlert,
          surface: const Color(0xFF161B19),
        ),
        scaffoldBackgroundColor: const Color(0xFF0A0D0C),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          bodyLarge: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
          titleMedium: TextStyle(fontWeight: FontWeight.w700),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF0A0D0C).withValues(alpha: 0.6),
          labelStyle: const TextStyle(color: Color(0xFF8E9891)),
          floatingLabelStyle: const TextStyle(color: tacAmber),
          hintStyle: const TextStyle(color: Color(0xFF5E6762)),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(4),
            borderSide: const BorderSide(color: Color(0xFF2F3833)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(4),
            borderSide: const BorderSide(color: tacAmber, width: 1.6),
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF1F2623),
          contentTextStyle: const TextStyle(color: Colors.white, fontFamily: 'Rajdhani', fontWeight: FontWeight.w600),
          shape: BeveledRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: const Color(0xFF161B19),
          shape: BeveledRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFF2F3833)),
          ),
        ),
        checkboxTheme: CheckboxThemeData(
          fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? tacAmber : null),
          checkColor: const WidgetStatePropertyAll(Color(0xFF0A0D0C)),
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? tacAmber : Colors.white54,
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? tacAmber.withValues(alpha: 0.35) : Colors.white12,
          ),
        ),
        textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: tacAmber)),
      ),
      home: home ?? const HomeScreen(),
    );
  }
}
