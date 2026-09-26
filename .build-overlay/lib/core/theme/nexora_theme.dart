import 'package:flutter/material.dart';

class NexoraColors {
  static const Color background = Color(0xFF070B09);
  static const Color surface = Color(0xFF101613);
  static const Color surfaceHigh = Color(0xFF18211C);
  static const Color primary = Color(0xFF2EEA82);
  static const Color primaryDark = Color(0xFF0D9F55);
  static const Color text = Color(0xFFF3F7F4);
  static const Color mutedText = Color(0xFF96A69D);
  static const Color outline = Color(0xFF26332C);
  static const Color danger = Color(0xFFFF5D67);
}

class NexoraTheme {
  static ThemeData get dark {
    const scheme = ColorScheme.dark(
      primary: NexoraColors.primary,
      onPrimary: Color(0xFF032312),
      secondary: Color(0xFF75F0AA),
      onSecondary: Color(0xFF062515),
      surface: NexoraColors.surface,
      onSurface: NexoraColors.text,
      error: NexoraColors.danger,
      onError: Colors.black,
      outline: NexoraColors.outline,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: NexoraColors.background,
      fontFamily: 'Roboto',
      visualDensity: VisualDensity.standard,
    );

    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: NexoraColors.text,
        displayColor: NexoraColors.text,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: NexoraColors.background,
        foregroundColor: NexoraColors.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: NexoraColors.text,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: NexoraColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: NexoraColors.outline),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: NexoraColors.outline,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: NexoraColors.surfaceHigh,
        hintStyle: const TextStyle(color: NexoraColors.mutedText),
        labelStyle: const TextStyle(color: NexoraColors.mutedText),
        prefixIconColor: NexoraColors.mutedText,
        suffixIconColor: NexoraColors.mutedText,
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: NexoraColors.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: NexoraColors.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: NexoraColors.danger),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: NexoraColors.primary,
          foregroundColor: const Color(0xFF032312),
          minimumSize: const Size(48, 54),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 52),
          side: const BorderSide(color: NexoraColors.outline),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: NexoraColors.primary,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: NexoraColors.text,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 70,
        backgroundColor: NexoraColors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: const Color(0x332EEA82),
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
          color: states.contains(WidgetState.selected)
              ? NexoraColors.primary
              : NexoraColors.mutedText,
          fontSize: 11,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w600,
        )),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? NexoraColors.primary
              : NexoraColors.mutedText,
          size: 24,
        )),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: NexoraColors.surface,
        selectedItemColor: NexoraColors.primary,
        unselectedItemColor: NexoraColors.mutedText,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: NexoraColors.primary,
        foregroundColor: Color(0xFF032312),
        elevation: 3,
        shape: CircleBorder(),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: NexoraColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: NexoraColors.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: NexoraColors.outline,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xFF223029),
        contentTextStyle: const TextStyle(color: NexoraColors.text),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: NexoraColors.primary,
        linearTrackColor: NexoraColors.surfaceHigh,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? const Color(0xFF032312)
                : NexoraColors.mutedText),
        trackColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? NexoraColors.primary
                : NexoraColors.surfaceHigh),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: NexoraColors.mutedText,
        textColor: NexoraColors.text,
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      ),
    );
  }
}
