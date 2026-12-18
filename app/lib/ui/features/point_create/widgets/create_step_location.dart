import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:bananada/ui/core/widgets/point_category_icon.dart';
import 'package:bananada/ui/features/point_create/view_models/create_point_view_model.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';

/// Step 1 of point creation: interactive crosshair map, category selector,
/// live 25 m duplicate guard, and public/private visibility switch.
class CreateStepLocation extends StatelessWidget {
  const CreateStepLocation({
    required this.viewModel,
    required this.mapController,
    required this.tileUrl,
    required this.onSnapGps,
    required this.onOpenDuplicate,
    required this.onOpenCreateCache,
    this.tileProvider,
    super.key,
  });

  final CreatePointViewModel viewModel;
  final MapController mapController;
  final String tileUrl;
  final TileProvider? tileProvider;
  final VoidCallback onSnapGps;
  final ValueChanged<NearbyDuplicate> onOpenDuplicate;
  final VoidCallback onOpenCreateCache;

  Color get _pinAccent => viewModel.category == PointCategory.spring
      ? AppColors.springPrimary
      : AppColors.spotPrimary;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final coords = viewModel.coordinates;
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) > 18;

    return ListView(
      padding: AppSpacing.screenListPadding,
      children: <Widget>[
        Text('1. Укажите место на карте', style: textTheme.titleMedium),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          'Двигайте карту, чтобы навести маркер точно на точку.',
          style: textTheme.bodySmall,
        ),
        const SizedBox(height: AppSpacing.sm),

        // Interactive crosshair map
        ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.borderSubtle),
              borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
            ),
            child: SizedBox(
              height: 230,
              child: Stack(
                children: <Widget>[
                  Semantics(
                    label: 'Карта выбора координат новой точки',
                    child: FlutterMap(
                      mapController: mapController,
                      options: MapOptions(
                        initialCenter: coords,
                        initialZoom: 15.2,
                        minZoom: 4,
                        maxZoom: 18,
                        backgroundColor: AppColors.mapCanvasBg,
                        onPositionChanged: (camera, hasGesture) {
                          if (hasGesture) {
                            viewModel.setCoordinates(camera.center);
                          }
                        },
                      ),
                      children: <Widget>[
                        TileLayer(
                          urlTemplate: tileUrl,
                          userAgentPackageName: AppLinks.packageName,
                          tileProvider: tileProvider,
                        ),
                      ],
                    ),
                  ),
                  // Fixed center crosshair pin (decorative)
                  ExcludeSemantics(
                    child: IgnorePointer(
                      child: Center(
                      child: Transform.translate(
                        offset: const Offset(0, -18),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: _pinAccent,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.surfacePrimary,
                                  width: 3,
                                ),
                                boxShadow: <BoxShadow>[
                                  BoxShadow(
                                    color: AppColors.textPrimary
                                        .withValues(alpha: 0.28),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: PointCategoryIcon(
                                category: viewModel.category,
                                color: AppColors.surfacePrimary,
                                size: 20,
                              ),
                            ),
                            Container(
                              width: 3,
                              height: 10,
                              color: AppColors.textPrimary,
                            ),
                          ],
                        ),
                        ),
                      ),
                    ),
                  ),
                  // Coordinates pill (bottom-left)
                  Positioned(
                    left: AppSpacing.sm,
                    bottom: AppSpacing.sm,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: AppSpacing.xxs,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfacePrimary.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                        border: Border.all(color: AppColors.borderSubtle),
                      ),
                      child: Text(
                        '${coords.latitude.toStringAsFixed(5)}, '
                        '${coords.longitude.toStringAsFixed(5)}',
                        style: AppTypography.tabularLabel(
                          fontSize: 12,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  // Snap to GPS button (bottom-right)
                  Positioned(
                    right: AppSpacing.sm,
                    bottom: AppSpacing.sm,
                    child: Semantics(
                      container: true,
                      button: true,
                      enabled: !viewModel.isLocating,
                      label: viewModel.isLocating
                          ? 'Определяем GPS'
                          : 'Навести на моё местоположение GPS',
                      child: Material(
                        color: AppColors.surfacePrimary,
                        elevation: 3,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                          side: const BorderSide(color: AppColors.borderSubtle),
                        ),
                        child: InkWell(
                          onTap: viewModel.isLocating ? null : onSnapGps,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                          child: ExcludeSemantics(
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: viewModel.isLocating
                                  ? const Center(
                                      child: SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: AppColors.spotPrimary,
                                        ),
                                      ),
                                    )
                                  : const Tooltip(
                                      message: 'Моё GPS',
                                      child: Icon(
                                        Icons.my_location_rounded,
                                        color: AppColors.spotPrimary,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // Live 25 m duplicate guard banner
        if (viewModel.isCheckingDuplicates)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Row(
              children: <Widget>[
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  'Проверяем точки в радиусе 25 м...',
                  style: textTheme.bodySmall,
                ),
              ],
            ),
          )
        else if (viewModel.nearbyDuplicates.isNotEmpty)
          Semantics(
            container: true,
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: Container(
                padding: AppSpacing.cardPadding,
                decoration: BoxDecoration(
                  color: AppColors.warningSoft,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
                  border: Border.all(
                    color: AppColors.warning.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.warning_amber_rounded,
                          color: AppColors.eighthCupText,
                          size: 22,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            'В пределах 25 м уже есть похожая точка',
                            style: textTheme.titleSmall?.copyWith(
                              color: AppColors.eighthCupText,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    for (final dup in viewModel.nearbyDuplicates.take(2))
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                '${dup.title} (${dup.distanceMeters.round()} м)',
                                style: textTheme.bodyMedium?.copyWith(
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            Semantics(
                              container: true,
                              button: true,
                              label: 'Открыть ${dup.title}',
                              child: TextButton(
                                onPressed: () => onOpenDuplicate(dup),
                                child: const ExcludeSemantics(
                                  child: Text('Открыть'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),

        // Category selector
        Semantics(
          header: true,
          child: Text('2. Тип точки', style: textTheme.titleMedium),
        ),
        const SizedBox(height: AppSpacing.xs),
        if (isLargeText)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _CategoryChoiceCard(
                category: PointCategory.spot,
                title: 'Место для чая',
                subtitle: 'Поляна, берег, тихая скамейка',
                accent: AppColors.spotPrimary,
                textAccent: AppColors.spotDark,
                softBg: AppColors.spotSoft,
                isSelected: viewModel.category == PointCategory.spot,
                onTap: () => viewModel.setCategory(PointCategory.spot),
              ),
              const SizedBox(height: AppSpacing.xs),
              _CategoryChoiceCard(
                category: PointCategory.spring,
                title: 'Родник',
                subtitle: 'Выход воды, замеры и чай',
                accent: AppColors.springPrimary,
                textAccent: AppColors.springDark,
                softBg: AppColors.springSoft,
                isSelected: viewModel.category == PointCategory.spring,
                onTap: () => viewModel.setCategory(PointCategory.spring),
              ),
            ],
          )
        else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: _CategoryChoiceCard(
                    category: PointCategory.spot,
                    title: 'Место для чая',
                    subtitle: 'Поляна, берег, тихая скамейка',
                    accent: AppColors.spotPrimary,
                    textAccent: AppColors.spotDark,
                    softBg: AppColors.spotSoft,
                    isSelected: viewModel.category == PointCategory.spot,
                    onTap: () => viewModel.setCategory(PointCategory.spot),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _CategoryChoiceCard(
                    category: PointCategory.spring,
                    title: 'Родник',
                    subtitle: 'Выход воды, замеры и чай',
                    accent: AppColors.springPrimary,
                    textAccent: AppColors.springDark,
                    softBg: AppColors.springSoft,
                    isSelected: viewModel.category == PointCategory.spring,
                    onTap: () => viewModel.setCategory(PointCategory.spring),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.xs),
        MergeSemantics(
          child: Semantics(
            button: true,
            child: Material(
              color: AppColors.cacheSoft.withValues(alpha: 0.72),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
                side: const BorderSide(
                  color: AppColors.cachePrimary,
                  width: 1.2,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onOpenCreateCache,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.cachePrimary,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusSm),
                        ),
                        child: const Icon(
                          Icons.inventory_2_rounded,
                          size: 20,
                          color: AppColors.surfacePrimary,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Чайный тайник',
                              style: textTheme.titleSmall?.copyWith(
                                color: AppColors.cacheDark,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Оставить подарок или обменный сундучок (4 формата с проверкой)',
                              style: textTheme.bodySmall?.copyWith(
                                color: AppColors.cacheDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.cacheDark,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // Visibility selector
        Semantics(
          header: true,
          child: Text('3. Кто увидит точку', style: textTheme.titleMedium),
        ),
        const SizedBox(height: AppSpacing.xs),
        if (isLargeText)
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: <Widget>[
              ChoiceChip(
                label: const Text('Публичная'),
                selected: !viewModel.isPrivate,
                onSelected: (_) => viewModel.setPrivate(false),
              ),
              ChoiceChip(
                label: const Text('Только мне'),
                selected: viewModel.isPrivate,
                onSelected: (_) => viewModel.setPrivate(true),
              ),
            ],
          )
        else
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const <ButtonSegment<bool>>[
              ButtonSegment<bool>(
                value: false,
                icon: Icon(Icons.public_rounded, size: 18),
                label: Text('Публичная'),
              ),
              ButtonSegment<bool>(
                value: true,
                icon: Icon(Icons.lock_outline_rounded, size: 18),
                label: Text('Только мне'),
              ),
            ],
            selected: <bool>{viewModel.isPrivate},
            onSelectionChanged: (sel) => viewModel.setPrivate(sel.first),
          ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          viewModel.isPrivate
              ? 'Личная точка видна только вам в разделе «Офлайн» и на вашей карте.'
              : 'Публичная точка появится на карте для всех участников сообщества.',
          style: textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _CategoryChoiceCard extends StatelessWidget {
  const _CategoryChoiceCard({
    required this.category,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.textAccent,
    required this.softBg,
    required this.isSelected,
    required this.onTap,
  });

  final PointCategory category;
  final String title;
  final String subtitle;
  final Color accent;
  final Color textAccent;
  final Color softBg;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: isSelected,
        child: Material(
          color: isSelected ? softBg : AppColors.surfacePrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
            side: BorderSide(
              color: isSelected ? accent : AppColors.borderSubtle,
              width: isSelected ? 1.8 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 108),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isSelected ? accent : softBg,
                        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                      ),
                      child: PointCategoryIcon(
                        category: category,
                        color: isSelected ? AppColors.surfacePrimary : accent,
                        size: 22,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      title,
                      style: textTheme.titleSmall?.copyWith(
                        color: isSelected ? textAccent : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      subtitle,
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
