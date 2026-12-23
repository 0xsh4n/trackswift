// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// TrackSwift's Android theme. Astryx-inspired surface hierarchy and states,
/// expressed through Flutter's native Material components.
ThemeData buildTrackTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff176b58),
        brightness: brightness,
      ).copyWith(
        primary: dark ? const Color(0xff79dbb5) : const Color(0xff176b58),
        onPrimary: dark ? const Color(0xff00382a) : Colors.white,
        surface: dark ? const Color(0xff141c19) : const Color(0xfff8faf7),
        surfaceContainerLow: dark
            ? const Color(0xff1b2521)
            : const Color(0xffeff3ee),
        surfaceContainer: dark
            ? const Color(0xff222e28)
            : const Color(0xffe9eee8),
        outline: dark ? const Color(0xff88978f) : const Color(0xff68776f),
        outlineVariant: dark
            ? const Color(0xff36463e)
            : const Color(0xffd4ddd4),
      );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final type = base.textTheme;
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    textTheme: type.copyWith(
      headlineMedium: type.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
      ),
      titleLarge: type.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.35,
      ),
      titleMedium: type.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      displaySmall: type.displaySmall?.copyWith(
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 1,
      centerTitle: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLow,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: shape,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      indicatorColor: scheme.primaryContainer,
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: shape,
    ),
  );
}
