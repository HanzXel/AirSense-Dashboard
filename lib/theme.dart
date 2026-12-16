import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'config.dart';

/// Colors that differ between dark and light mode.
class Palette {
  const Palette({
    required this.dark,
    required this.bgGradient,
    required this.surface,
    required this.surfaceDeep,
    required this.panelTop,
    required this.text,
    required this.muted,
    required this.line,
    required this.tooltip,
  });

  final bool dark;
  final List<Color> bgGradient; // page background, top to bottom
  final Color surface; // metric / status panels
  final Color surfaceDeep; // chart panel and inset panels
  final Color panelTop; // second gradient stop of a panel
  final Color text;
  final Color muted;
  final Color line; // dividers and chart grid
  final Color tooltip;

  static const night = Palette(
    dark: true,
    bgGradient: [Color(0xFF102C50), Color(0xFF0C2238), Color(0xFF071B2B)],
    surface: Color(0xFF16344A),
    surfaceDeep: Color(0xFF10283B),
    panelTop: Color(0xFF254B49),
    text: Color(0xFFF4FBFF),
    muted: Color(0xFFB6CBD2),
    line: Color(0x14FFFFFF),
    tooltip: Color(0xFF17334A),
  );

  static const day = Palette(
    dark: false,
    bgGradient: [Color(0xFFD5F1FA), Color(0xFFEAF8FB), Color(0xFFDDF3E5)],
    surface: Color(0xFFFFFFFF),
    surfaceDeep: Color(0xFFFFFFFF),
    panelTop: Color(0xFFDDF4E8),
    text: Color(0xFF10264A),
    muted: Color(0xFF536B7D),
    line: Color(0x2410264A),
    tooltip: Color(0xFF17334A),
  );

  static Palette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? night : day;
}

/// Corner radii: panels are [panel]; anything inside a panel is [inner], so
/// nested corners never look mismatched.
class AppRadius {
  static const panel = 16.0;
  static const inner = 12.0;
}

/// One type scale for the whole app. Use these instead of raw numbers so
/// the same kind of text is always the same size.
class AppType {
  static const caption = 12.0; // footnotes, units, axis labels, timestamps
  static const body = 14.0; // body text, chips, buttons, secondary labels
  static const lead = 15.0; // metric labels, outlook text, list titles
  static double title(bool compact) => compact ? 16 : 18; // panel titles
  static double brand(bool compact) => compact ? 20 : 22; // "AirSense AI"
  static double value(bool compact) => compact ? 32 : 40; // big readings
  static double status(bool compact) => compact ? 22 : 26; // status pill

  /// Equal-width digits so live numbers and clocks don't jiggle.
  static const tabular = [FontFeature.tabularFigures()];
}

/// App-wide theme. The font is set in one place: change
/// `GoogleFonts.ibmPlexSansTextTheme` below to try another family
/// (for example `interTextTheme`, `dmSansTextTheme`, `manropeTextTheme`).
ThemeData buildTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? Palette.night : Palette.day;
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme:
        ColorScheme.fromSeed(seedColor: AppColors.primary, brightness: brightness),
    scaffoldBackgroundColor: p.bgGradient[1],
  );
  return base.copyWith(
    textTheme: GoogleFonts.ibmPlexSansTextTheme(base.textTheme)
        .apply(bodyColor: p.text, displayColor: p.text),
    dividerTheme: DividerThemeData(color: p.line, thickness: 1),
    chipTheme: ChipThemeData(
      backgroundColor: p.dark ? const Color(0xFF14123A) : Colors.white,
      selectedColor: AppColors.primary,
      checkmarkColor: Colors.white,
      side: BorderSide(color: AppColors.violet.withValues(alpha: 0.45)),
      shape: const StadiumBorder(),
      // Same size and weight selected or not, so chips never change width
      // when they are tapped.
      labelStyle: TextStyle(
          color: p.dark ? const Color(0xFFE6E1FF) : p.text,
          fontSize: AppType.body,
          fontWeight: FontWeight.w600),
      secondaryLabelStyle: const TextStyle(
          color: Colors.white,
          fontSize: AppType.body,
          fontWeight: FontWeight.w600),
      elevation: 0,
      pressElevation: 0,
    ),
  );
}
