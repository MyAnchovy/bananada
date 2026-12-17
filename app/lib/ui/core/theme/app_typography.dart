import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Typography scale based on `Golos Text` with graceful offline fallback and
/// tabular numerals for PPM, pH, distances, and coordinates.
final class AppTypography {
  const AppTypography._();

  /// Global switch synchronized by [AppTheme.light] so tests stay 100% offline.
  static bool globalAllowGoogleFonts = true;

  static const List<String> _fallbackFamilies = <String>[
    'Inter',
    'SF Pro Text',
    'Roboto',
    'sans-serif',
  ];

  static const List<FontFeature> tabularFeatures = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static bool _shouldUseGoogleFonts(bool useGoogleFonts) =>
      useGoogleFonts &&
      globalAllowGoogleFonts &&
      GoogleFonts.config.allowRuntimeFetching;

  static TextStyle _uiFont(
    TextStyle base, {
    required bool useGoogleFonts,
  }) {
    if (!_shouldUseGoogleFonts(useGoogleFonts)) {
      return base.copyWith(fontFamilyFallback: _fallbackFamilies);
    }
    return GoogleFonts.golosText(textStyle: base).copyWith(
      fontFamilyFallback: _fallbackFamilies,
    );
  }

  /// Hand-crafted accent display style (`>= 20sp`) for brand headers and cards.
  static TextStyle brandDisplay({
    double fontSize = 26,
    Color color = AppColors.textPrimary,
    bool useGoogleFonts = true,
  }) {
    final base = TextStyle(
      fontSize: fontSize,
      height: 1.23,
      fontWeight: FontWeight.w600,
      color: color,
    );
    if (!_shouldUseGoogleFonts(useGoogleFonts)) {
      return base.copyWith(fontFamilyFallback: _fallbackFamilies);
    }
    return GoogleFonts.shantellSans(textStyle: base).copyWith(
      fontFamilyFallback: _fallbackFamilies,
    );
  }

  /// Tabular numeric readout for PPM / pH metric cards (`24/28 Bold`).
  static TextStyle metricCard({
    Color color = AppColors.textPrimary,
    bool useGoogleFonts = true,
  }) {
    return _uiFont(
      TextStyle(
        fontSize: 24,
        height: 28 / 24,
        fontWeight: FontWeight.w700,
        color: color,
        fontFeatures: tabularFeatures,
      ),
      useGoogleFonts: useGoogleFonts,
    );
  }

  /// Tabular compact numeric text for coordinates, distances, and radii.
  static TextStyle tabularLabel({
    double fontSize = 13,
    FontWeight fontWeight = FontWeight.w600,
    Color color = AppColors.textSecondary,
    bool useGoogleFonts = true,
  }) {
    return _uiFont(
      TextStyle(
        fontSize: fontSize,
        height: 1.35,
        fontWeight: fontWeight,
        color: color,
        fontFeatures: tabularFeatures,
      ),
      useGoogleFonts: useGoogleFonts,
    );
  }

  static TextTheme buildTextTheme({bool useGoogleFonts = true}) {
    TextStyle style(
      double size,
      double lineHeight,
      FontWeight weight,
      Color color, {
      List<FontFeature>? features,
    }) {
      return _uiFont(
        TextStyle(
          fontSize: size,
          height: lineHeight / size,
          fontWeight: weight,
          color: color,
          fontFeatures: features,
        ),
        useGoogleFonts: useGoogleFonts,
      );
    }

    return TextTheme(
      displayLarge: style(36, 40, FontWeight.w700, AppColors.textPrimary,
          features: tabularFeatures),
      headlineMedium: style(24, 30, FontWeight.w700, AppColors.textPrimary),
      titleLarge: style(20, 26, FontWeight.w700, AppColors.textPrimary),
      titleMedium: style(16, 22, FontWeight.w600, AppColors.textPrimary),
      titleSmall: style(14, 20, FontWeight.w600, AppColors.textPrimary),
      bodyLarge: style(15, 22, FontWeight.w400, AppColors.textPrimary),
      bodyMedium: style(14, 20, FontWeight.w400, AppColors.textSecondary),
      bodySmall: style(12, 16, FontWeight.w400, AppColors.textMuted),
      labelLarge: style(14, 18, FontWeight.w600, AppColors.textPrimary),
      labelMedium: style(13, 18, FontWeight.w600, AppColors.textPrimary),
      labelSmall: style(11, 14, FontWeight.w500, AppColors.textSecondary),
    );
  }
}
