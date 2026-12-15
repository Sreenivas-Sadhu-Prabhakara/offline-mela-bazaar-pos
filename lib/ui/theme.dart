import 'package:flutter/material.dart';

/// The look of the till, built for one specific situation: a stallholder
/// standing at a trestle table in the sun, a queue of three, a phone or a
/// cheap tablet propped against a box of stock.
///
/// That drives every choice here — large tap targets, large numbers, strong
/// contrast, and nothing decorative that costs legibility. No font is loaded
/// from anywhere: the app uses whatever the phone already has, so it starts
/// instantly and works with no network.
class AppTheme {
  AppTheme._();

  /// The one brand colour: a terracotta that reads as craft and keeps its
  /// contrast in daylight.
  static const Color accent = Color(0xFFB45309);

  /// Money going out — refunds, shortfalls, oversold stock.
  static const Color outInk = Color(0xFFB42318);

  /// Money in, and a tally that reconciles.
  static const Color inInk = Color(0xFF15803D);

  /// Nothing smaller than this is ever tapped.
  static const double tapTarget = 56;

  /// The pay button must never be missed by a thumb holding change.
  static const double payButtonHeight = 72;

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
    );
    final base = ThemeData(colorScheme: scheme, useMaterial3: true);

    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      // Every size the till leans on is written out here, a step above the
      // Material default, so the result does not depend on which typography
      // the platform happens to supply.
      textTheme: base.textTheme.copyWith(
        headlineMedium: base.textTheme.headlineMedium?.copyWith(
          fontSize: 30,
          fontWeight: FontWeight.w700,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: 17),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: 16),
        labelLarge: base.textTheme.labelLarge?.copyWith(fontSize: 17),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
      ),
      // A minimum *width* rather than an infinite one: a button inside a Row
      // must be able to size itself to its label. `Size.fromHeight` asks for
      // infinite width, which lays out fine in a stretched column and crashes
      // in a row.
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(88, tapTarget),
          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(88, tapTarget),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),
        border: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          borderSide: BorderSide.none,
        ),
        labelStyle: TextStyle(fontSize: 16, color: scheme.onSurfaceVariant),
      ),
      listTileTheme: const ListTileThemeData(
        minVerticalPadding: 12,
        horizontalTitleGap: 12,
      ),
      dividerTheme: const DividerThemeData(space: 1, thickness: 1),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// The colour a variance should be shown in: short is red, over is red too
  /// (an unexplained surplus is also a mistake), exact is green.
  static Color varianceInk(int variance, ColorScheme scheme) {
    if (variance == 0) {
      return scheme.brightness == Brightness.dark
          ? const Color(0xFF7BDCA0)
          : inInk;
    }
    return scheme.brightness == Brightness.dark
        ? const Color(0xFFFF8A80)
        : outInk;
  }
}

/// The monospaced style the receipt and the tally are shown in, so the columns
/// line up on screen exactly as they will on the paper roll.
const TextStyle receiptTextStyle = TextStyle(
  fontFamily: 'monospace',
  fontFamilyFallback: <String>['Courier', 'RobotoMono'],
  fontSize: 13,
  height: 1.35,
);
