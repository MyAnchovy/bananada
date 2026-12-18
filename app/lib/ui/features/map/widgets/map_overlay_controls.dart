import 'package:bananada/data/repositories/map_repository.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/widgets/nav_icon.dart';
import 'package:bananada/ui/core/widgets/point_category_icon.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:material_ui/material_ui.dart';

/// Top floating search bar (`52dp` pill) for filtering map points by name.
class MapSearchCapsule extends StatelessWidget {
  const MapSearchCapsule({
    required this.controller,
    required this.hasQuery,
    required this.isLoading,
    required this.onChanged,
    required this.onClear,
    required this.onRefresh,
    super.key,
  });

  final TextEditingController controller;
  final bool hasQuery;
  final bool isLoading;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfacePrimary,
      elevation: 3,
      shadowColor: AppColors.textPrimary.withValues(alpha: 0.14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: const BorderSide(color: AppColors.borderSubtle),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: <Widget>[
            const SizedBox(width: AppSpacing.md),
            const Icon(
              Icons.search_rounded,
              size: 22,
              color: AppColors.textSecondary,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Semantics(
                label: 'Поиск по карте',
                child: TextField(
                  controller: controller,
                  onChanged: onChanged,
                  textInputAction: TextInputAction.search,
                  style: Theme.of(context).textTheme.bodyLarge,
                  decoration: InputDecoration(
                    hintText: 'Родник, место или тайник...',
                    hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: AppColors.textMuted,
                        ),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.sm,
                    ),
                  ),
                ),
              ),
            ),
            if (hasQuery)
              IconButton(
                onPressed: onClear,
                tooltip: 'Очистить поиск',
                icon: const Icon(
                  Icons.close_rounded,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
              )
            else
              IconButton(
                onPressed: isLoading ? null : onRefresh,
                tooltip: isLoading ? 'Загрузка точек' : 'Обновить точки',
                icon: isLoading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: ExcludeSemantics(
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.spotPrimary,
                          ),
                        ),
                      )
                    : const Icon(
                        Icons.refresh_rounded,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
              ),
            const SizedBox(width: AppSpacing.xxs),
          ],
        ),
      ),
    );
  }
}

/// High-contrast outdoor category filter chip rendered below the search bar.
class MapFilterChipButton extends StatelessWidget {
  const MapFilterChipButton({
    required this.filter,
    required this.isSelected,
    required this.onTap,
    super.key,
  });

  final MapFilter filter;
  final bool isSelected;
  final VoidCallback onTap;

  Color get _activeBackground => switch (filter) {
        MapFilter.all => AppColors.textPrimary,
        MapFilter.only8Cha => AppColors.eighthCupText,
        MapFilter.springs => AppColors.springPrimary,
        MapFilter.spots => AppColors.spotPrimary,
        MapFilter.caches => AppColors.cachePrimary,
      };

  bool get _hasIcon => filter != MapFilter.all;

  Widget? _buildFilterIcon(Color color) {
    return switch (filter) {
      MapFilter.all => null,
      MapFilter.only8Cha => Icon(Icons.verified_rounded, size: 16, color: color),
      MapFilter.springs => Icon(Icons.water_drop_rounded, size: 16, color: color),
      MapFilter.spots => NavSvgIcon(
          assetPath: PointCategoryIcon.teaSpotSvgAsset,
          size: 17,
          color: color,
        ),
      MapFilter.caches => Icon(Icons.inventory_2_rounded, size: 16, color: color),
    };
  }

  Color get _inactiveIconColor => switch (filter) {
        MapFilter.all => AppColors.textSecondary,
        MapFilter.only8Cha => AppColors.eighthCupText,
        MapFilter.springs => AppColors.springPrimary,
        MapFilter.spots => AppColors.spotPrimary,
        MapFilter.caches => AppColors.cachePrimary,
      };

  String get _semanticLabel => switch (filter) {
        MapFilter.only8Cha => 'Фильтр: Одобрено Восьмой\u00A0чашей',
        _ => 'Фильтр: ${filter.label}',
      };

  @override
  Widget build(BuildContext context) {
    final bgColor = isSelected ? _activeBackground : AppColors.surfacePrimary;
    final fgColor = isSelected
        ? AppColors.surfacePrimary
        : AppColors.textPrimary;

    return Semantics(
      button: true,
      selected: isSelected,
      excludeSemantics: true,
      label: _semanticLabel,
      child: Material(
        color: bgColor,
        elevation: isSelected ? 2 : 1,
        shadowColor: AppColors.textPrimary.withValues(alpha: 0.14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: isSelected ? _activeBackground : AppColors.borderSubtle,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                _hasIcon ? AppSpacing.sm : AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  if (_hasIcon) ...<Widget>[
                    _buildFilterIcon(
                      isSelected
                          ? AppColors.surfacePrimary
                          : _inactiveIconColor,
                    )!,
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  Text(
                    filter.label,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: fgColor,
                        ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact status banner for empty filter results or demo/cloud preview notice.
class MapStatusBanner extends StatelessWidget {
  const MapStatusBanner({
    required this.connectionStatus,
    required this.isEmptyAfterFilter,
    required this.onResetFilter,
    super.key,
  });

  final MapConnectionStatus connectionStatus;
  final bool isEmptyAfterFilter;
  final VoidCallback onResetFilter;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    if (isEmptyAfterFilter) {
      return Semantics(
        container: true,
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.sm,
            AppSpacing.xxs,
            AppSpacing.xxs,
            AppSpacing.xxs,
          ),
          decoration: BoxDecoration(
            color: AppColors.surfacePrimary,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.search_off_rounded,
                size: 18,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                child: Text(
                  'По фильтру точек не найдено',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xxs),
              TextButton(
                onPressed: onResetFilter,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                child: const Text('Сбросить'),
              ),
            ],
          ),
        ),
      );
    }

    if (connectionStatus == MapConnectionStatus.live) {
      return const SizedBox.shrink();
    }

    final isEmptyCloud = connectionStatus == MapConnectionStatus.demoEmptyDb;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: AppColors.offlineBarBg.withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            isEmptyCloud
                ? Icons.cloud_done_rounded
                : Icons.offline_bolt_rounded,
            size: 16,
            color: AppColors.eighthCupSoft,
          ),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              isEmptyCloud
                  ? 'Облако подключено • Показаны демо-точки Москвы'
                  : 'Демо-превью • Показаны точки Москвы',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.surfacePrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Square `48x48dp` floating control button on the right side of the map.
class MapControlButton extends StatelessWidget {
  const MapControlButton({
    required this.tooltip,
    required this.icon,
    required this.isActive,
    required this.activeColor,
    required this.onPressed,
    this.isToggle = false,
    super.key,
  });

  final String tooltip;
  final IconData icon;
  final bool isActive;
  final Color activeColor;
  final VoidCallback? onPressed;
  final bool isToggle;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onPressed != null,
      toggled: isToggle ? isActive : null,
      excludeSemantics: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: isActive ? AppColors.springSoft : AppColors.surfacePrimary,
          elevation: 3,
          shadowColor: AppColors.textPrimary.withValues(alpha: 0.16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: isActive
                  ? activeColor.withValues(alpha: 0.5)
                  : AppColors.borderSubtle,
            ),
          ),
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(
                icon,
                size: 22,
                color: isActive ? activeColor : AppColors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Informational row used inside the Stage 4 «Add point» preview modal.
class AddCategoryPreviewRow extends StatelessWidget {
  const AddCategoryPreviewRow({
    required this.icon,
    required this.accent,
    required this.softBg,
    required this.title,
    required this.subtitle,
    super.key,
  });

  final IconData icon;
  final Color accent;
  final Color softBg;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.bgCanvas,
        borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: softBg,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
            child: Icon(icon, color: accent, size: 20),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: textTheme.titleSmall),
                const SizedBox(height: AppSpacing.xxs),
                Text(subtitle, style: textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
