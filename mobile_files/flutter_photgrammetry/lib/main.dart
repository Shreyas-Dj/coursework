import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'services/app_preferences.dart';

const _background = Color(0xFF101110);
const _surface = Color(0xFF191B18);
const _border = Color(0xFF343832);
const _accent = Color(0xFFC6F36A);
const _text = Color(0xFFF1F3EC);
const _muted = Color(0xFF92978C);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppPreferences.initialize();
  runApp(const PhotogrammetryApp());
}

class PhotogrammetryApp extends StatelessWidget {
  const PhotogrammetryApp({super.key});

  static final ThemeData appTheme = ThemeData(
    brightness: Brightness.dark,
    fontFamily: 'monospace',
    scaffoldBackgroundColor: _background,
    colorScheme: const ColorScheme.dark(
      surface: _background,
      primary: _accent,
      onPrimary: _background,
      onSurface: _text,
      error: Color(0xFFFF7770),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: _background,
      foregroundColor: _text,
      elevation: 0,
      centerTitle: false,
    ),
    cardTheme: const CardThemeData(
      color: _surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: BorderSide(color: _border),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: _accent,
        foregroundColor: _background,
        disabledBackgroundColor: _border,
        disabledForegroundColor: _muted,
        elevation: 0,
        minimumSize: const Size(0, 48),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: _surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      border: const OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: _border),
      ),
      enabledBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: _border),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: _accent, width: 1.5),
      ),
    ),
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      backgroundColor: _surface,
      selectedItemColor: _accent,
      unselectedItemColor: _muted,
      elevation: 0,
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: _surface,
      contentTextStyle: TextStyle(color: _text),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: _accent),
    dividerTheme: const DividerThemeData(color: _border, thickness: 1),
    useMaterial3: true,
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Photogrammetry',
      debugShowCheckedModeBanner: false,
      theme: appTheme,
      home: const HomeScreen(),
    );
  }
}
