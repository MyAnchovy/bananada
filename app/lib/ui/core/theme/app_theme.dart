import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Light Material 3 Outdoor UX theme for «Бананада».
final class AppTheme {
  const AppTheme._();

  static ThemeData light({bool useGoogleFonts = true}) {
    AppTypography.globalAllowGoogleFonts = useGoogleFonts;
    final textTheme = AppTypography.buildTextTheme(
      useGoogleFonts: useGoogleFonts,
    );

    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.spotPrimary,
      onPrimary: AppColors.surfacePrimary,
      primaryContainer: AppColors.spotSoft,
      onPrimaryContainer: AppColors.spotDark,
      secondary: AppColors.springPrimary,
      onSecondary: AppColors.surfacePrimary,
      secondaryContainer: AppColors.springSoft,
      onSecondaryContainer: AppColors.springDark,
      tertiary: AppColors.cachePrimary,
      onTertiary: AppColors.surfacePrimary,
      tertiaryContainer: AppColors.cacheSoft,
      onTertiaryContainer: AppColors.cacheDark,
      error: AppColors.dangerDark,
      onError: AppColors.surfacePrimary,
      errorContainer: AppColors.dangerSoft,
      onErrorContainer: AppColors.dangerDark,
      surface: AppColors.surfacePrimary,
      onSurface: AppColors.textPrimary,
      surfaceContainerLowest: AppColors.surfacePrimary,
      surfaceContainerLow: AppColors.bgCanvas,
      surfaceContainer: AppColors.surfaceSecondary,
      surfaceContainerHigh: AppColors.surfaceSecondary,
      surfaceContainerHighest: AppColors.borderSubtle,
      onSurfaceVariant: AppColors.textSecondary,
      outline: AppColors.borderInteractive,
      outlineVariant: AppColors.borderSubtle,
      shadow: Color(0x1F1C1917),
      scrim: Color(0x661C1917),
      inverseSurface: AppColors.offlineBarBg,
      onInverseSurface: AppColors.surfacePrimary,
      inversePrimary: AppColors.eighthCupGold,
    );

    return ThemeData(
      useMaterial3: true,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.bgCanvas,
      textTheme: textTheme,
      dividerTheme: const DividerThemeData(
        color: AppColors.borderSubtle,
        thickness: 1,
        space: 1,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith<Color>((states) {
          if (states.contains(WidgetState.disabled)) {
            return AppColors.textMuted.withValues(alpha: 0.38);
          }
          if (states.contains(WidgetState.selected)) {
            return AppColors.surfacePrimary;
          }
          return AppColors.textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith<Color>((states) {
          if (states.contains(WidgetState.selected)) {
            return AppColors.springPrimary;
          }
          return AppColors.surfaceSecondary;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith<Color>((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return AppColors.textSecondary;
        }),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.bgCanvas,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleSpacing: AppSpacing.md,
        titleTextStyle: textTheme.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: AppColors.surfacePrimary,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
          side: const BorderSide(color: AppColors.borderSubtle),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.spotPrimary,
          foregroundColor: AppColors.surfacePrimary,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          backgroundColor: AppColors.surfacePrimary,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          side: const BorderSide(color: AppColors.borderInteractive),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.spotPrimary,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.bgCanvas,
        selectedColor: AppColors.spotSoft,
        side: const BorderSide(color: AppColors.borderInteractive),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        labelStyle: textTheme.labelMedium,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surfacePrimary,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surfacePrimary,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.borderSubtle),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.offlineBarBg,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: AppColors.surfacePrimary,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.surfacePrimary,
        surfaceTintColor: Colors.transparent,
        indicatorColor: AppColors.spotSoft,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith<IconThemeData>((states) {
          final isSelected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: isSelected
                ? AppColors.spotPrimary
                : AppColors.textSecondary,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>((states) {
          final isSelected = states.contains(WidgetState.selected);
          return (textTheme.labelSmall ?? const TextStyle(fontSize: 12))
              .copyWith(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected
                ? AppColors.spotPrimary
                : AppColors.textSecondary,
          );
        }),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll<Size>(Size(48, 48)),
          side: const WidgetStatePropertyAll<BorderSide>(
            BorderSide(color: AppColors.borderInteractive),
          ),
          backgroundColor: WidgetStateProperty.resolveWith<Color>((states) {
            if (states.contains(WidgetState.selected)) {
              return AppColors.spotSoft;
            }
            return AppColors.surfacePrimary;
          }),
          foregroundColor: WidgetStateProperty.resolveWith<Color>((states) {
            if (states.contains(WidgetState.selected)) {
              return AppColors.spotDark;
            }
            return AppColors.textSecondary;
          }),
        ),
      ),
    );
  }
}
