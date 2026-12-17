import 'package:material_ui/material_ui.dart';

/// High-contrast warm outdoor palette from `docs/05-UX-Architecture.md`.
///
/// Designed for comfortable legibility under direct sunlight on trails and near
/// water while staying calm and paper-like indoors.
final class AppColors {
  const AppColors._();

  // Warm paper canvas & surfaces
  static const Color bgCanvas = Color(0xFFF6F3EC);
  static const Color surfacePrimary = Color(0xFFFFFDF9);
  static const Color surfaceSecondary = Color(0xFFEFEAE0);

  // 1dp crisp borders (legible under sunlight)
  static const Color borderSubtle = Color(0xFFE2DACB);
  static const Color borderStrong = Color(0xFFC5BAA7);
  static const Color borderInteractive = Color(0xFF8A8073);

  // Typography colors (WCAG AAA/AA on warm paper)
  static const Color textPrimary = Color(0xFF1C1917);
  static const Color textSecondary = Color(0xFF57534E);
  static const Color textMuted = Color(0xFF625C57);

  // Tea spot (Terracotta)
  static const Color spotPrimary = Color(0xFFB44C2E);
  static const Color spotDark = Color(0xFF8F3920);
  static const Color spotSoft = Color(0xFFFBECE6);

  // Spring (Deep Teal)
  static const Color springPrimary = Color(0xFF0E7490);
  static const Color springDark = Color(0xFF0B556A);
  static const Color springSoft = Color(0xFFE0F2F7);

  // Tea cache (Plum)
  static const Color cachePrimary = Color(0xFF6D28D9);
  static const Color cacheDark = Color(0xFF5B21B6);
  static const Color cacheSoft = Color(0xFFF3E8FF);

  // Editorial verification («Проверено Восьмой чашей», Gold)
  static const Color eighthCupGold = Color(0xFFD97706);
  static const Color eighthCupText = Color(0xFF92400E);
  static const Color eighthCupSoft = Color(0xFFFEF3C7);

  // Private personal point (Slate)
  static const Color privatePrimary = Color(0xFF334155);
  static const Color privateSoft = Color(0xFFE2E8F0);

  // Semantic statuses & emergency
  static const Color success = Color(0xFF15803D);
  static const Color successSoft = Color(0xFFDCFCE7);
  static const Color warning = Color(0xFFB45309);
  static const Color warningSoft = Color(0xFFFEF3C7);
  static const Color danger = Color(0xFFDC2626);
  static const Color dangerDark = Color(0xFFB91C1C);
  static const Color dangerSoft = Color(0xFFFEE2E2);

  // Offline status bar & map canvas fallback
  static const Color offlineBarBg = Color(0xFF292524);
  static const Color mapCanvasBg = Color(0xFFF4F1EA);

  // Brand deep pine accent from SVG logo
  static const Color brandDeep = Color(0xFF1A353C);
}
