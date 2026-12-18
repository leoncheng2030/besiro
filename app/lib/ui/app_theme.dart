import 'package:flutter/material.dart';

import '../settings/app_settings.dart';

abstract final class AppPalette {
  static const background = Color(0xFF080D12);
  static const backgroundElevated = Color(0xFF0C131A);
  static const sidebar = Color(0xFF090F15);
  static const sidebarSelected = Color(0xFF15232D);
  static const surface = Color(0xFF101821);
  static const surfaceSubtle = Color(0xFF0C141C);
  static const surfaceRaised = Color(0xFF17222C);
  static const input = Color(0xFF0B131B);
  static const border = Color(0xFF202E39);
  static const borderStrong = Color(0xFF30414E);
  static const ink = Color(0xFF0B1118);
  static const inkRaised = Color(0xFF131D27);
  static const primary = Color(0xFF2F7897);
  static const primaryBright = Color(0xFF44B1D0);
  static const primaryContainer = Color(0xFF112A35);
  static const textPrimary = Color(0xFFEAF2F7);
  static const textSecondary = Color(0xFFA1B1BD);
  static const textMuted = Color(0xFF6F818E);
  static const textOnDark = Color(0xFFF2F8FB);
  static const textOnDarkMuted = Color(0xFF91A6B2);
  static const success = Color(0xFF32C692);
  static const warning = Color(0xFFF0B44D);
  static const danger = Color(0xFFFF6B78);
}

extension AppAccentInfo on AppAccent {
  String get label => switch (this) {
    AppAccent.blue => '海蓝',
    AppAccent.teal => '青绿',
    AppAccent.green => '松绿',
    AppAccent.violet => '暮紫',
  };

  Color get color => switch (this) {
    AppAccent.blue => const Color(0xFF2F7897),
    AppAccent.teal => const Color(0xFF257D75),
    AppAccent.green => const Color(0xFF2D7A55),
    AppAccent.violet => const Color(0xFF6A5AB2),
  };

  Color get brightColor => switch (this) {
    AppAccent.blue => const Color(0xFF44B1D0),
    AppAccent.teal => const Color(0xFF3DCFC1),
    AppAccent.green => const Color(0xFF4DD38F),
    AppAccent.violet => const Color(0xFF9A87FF),
  };

  Color get containerColor => switch (this) {
    AppAccent.blue => const Color(0xFF102936),
    AppAccent.teal => const Color(0xFF0F2A29),
    AppAccent.green => const Color(0xFF10291F),
    AppAccent.violet => const Color(0xFF211C3A),
  };
}

ThemeData buildAppTheme([AppAccent accent = AppAccent.blue]) {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: accent.color,
        brightness: Brightness.dark,
        surface: AppPalette.surface,
      ).copyWith(
        primary: accent.color,
        onPrimary: AppPalette.textOnDark,
        primaryContainer: accent.containerColor,
        onPrimaryContainer: AppPalette.textPrimary,
        secondary: accent.brightColor,
        onSecondary: AppPalette.ink,
        secondaryContainer: accent.containerColor,
        onSecondaryContainer: AppPalette.textPrimary,
        surface: AppPalette.surface,
        onSurface: AppPalette.textPrimary,
        onSurfaceVariant: AppPalette.textSecondary,
        surfaceContainerLowest: AppPalette.background,
        surfaceContainerLow: AppPalette.surfaceSubtle,
        surfaceContainer: AppPalette.surface,
        surfaceContainerHigh: AppPalette.surfaceRaised,
        surfaceContainerHighest: AppPalette.border,
        error: AppPalette.danger,
        onError: AppPalette.textOnDark,
        outline: AppPalette.borderStrong,
        outlineVariant: AppPalette.border,
      );

  final base = ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: AppPalette.background,
    canvasColor: AppPalette.background,
    cardColor: AppPalette.surface,
    dividerColor: AppPalette.border,
    shadowColor: Colors.black,
    useMaterial3: true,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
  );

  return base.copyWith(
    textTheme: base.textTheme
        .apply(
          bodyColor: AppPalette.textPrimary,
          displayColor: AppPalette.textPrimary,
        )
        .copyWith(
          headlineMedium: const TextStyle(
            fontSize: 28,
            height: 1.2,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.7,
          ),
          titleLarge: const TextStyle(
            fontSize: 20,
            height: 1.25,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.25,
          ),
          titleMedium: const TextStyle(
            fontSize: 16,
            height: 1.35,
            fontWeight: FontWeight.w600,
          ),
          bodyLarge: const TextStyle(fontSize: 15, height: 1.55),
          bodyMedium: const TextStyle(fontSize: 14, height: 1.5),
          labelLarge: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppPalette.input,
      labelStyle: const TextStyle(color: AppPalette.textSecondary),
      helperStyle: const TextStyle(color: AppPalette.textMuted),
      hintStyle: const TextStyle(color: AppPalette.textMuted),
      prefixIconColor: AppPalette.textMuted,
      suffixIconColor: AppPalette.textSecondary,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppPalette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: accent.brightColor, width: 1.5),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppPalette.border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        backgroundColor: accent.color,
        foregroundColor: AppPalette.textOnDark,
        disabledBackgroundColor: AppPalette.surfaceRaised,
        disabledForegroundColor: AppPalette.textMuted,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        foregroundColor: AppPalette.textPrimary,
        side: const BorderSide(color: AppPalette.borderStrong),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: accent.color,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: AppPalette.border,
      thickness: 1,
      space: 1,
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      elevation: 0,
      backgroundColor: AppPalette.surface,
      indicatorColor: accent.containerColor,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        return TextStyle(
          color: states.contains(WidgetState.selected)
              ? accent.color
              : AppPalette.textSecondary,
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        return IconThemeData(
          color: states.contains(WidgetState.selected)
              ? accent.color
              : AppPalette.textMuted,
          size: 23,
        );
      }),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppPalette.surfaceRaised,
      contentTextStyle: const TextStyle(color: AppPalette.textOnDark),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      behavior: SnackBarBehavior.floating,
      insetPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppPalette.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: const TextStyle(
        color: AppPalette.textPrimary,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? AppPalette.textPrimary
              : AppPalette.textSecondary;
        }),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? accent.containerColor
              : AppPalette.surfaceSubtle;
        }),
        side: const WidgetStatePropertyAll(
          BorderSide(color: AppPalette.border),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    ),
  );
}
