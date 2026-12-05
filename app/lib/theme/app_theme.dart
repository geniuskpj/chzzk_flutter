import 'package:flutter/material.dart';

abstract final class AppTheme {
  static ThemeData get dark {
    const background = Color(0xFF151515);
    const surface = Color(0xFF1D1D1D);
    const border = Color(0xFF464646);
    final colors = ColorScheme.fromSeed(
      seedColor: const Color(0xFF03C75A),
      brightness: Brightness.dark,
    ).copyWith(
      surface: surface,
      primary: const Color(0xFF32D77D),
      outline: border,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colors,
      scaffoldBackgroundColor: background,
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: Color(0xFFFAFAFA),
        elevation: 0,
        centerTitle: false,
      ),
      dividerTheme: const DividerThemeData(color: border, thickness: 0.7),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: border),
          borderRadius: BorderRadius.all(Radius.circular(10)),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }
}
