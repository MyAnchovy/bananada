import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Modal bottom sheet («Что нового») listing recent points, water readings,
/// and tea caches with one-tap navigation onto the map.
class CityFeedSheet extends StatelessWidget {
  const CityFeedSheet({
    required this.points,
    required this.onSelectPoint,
    super.key,
  });

  final List<MapPoint> points;
  final ValueChanged<MapPoint> onSelectPoint;

  static Future<void> show(
    BuildContext context, {
    required List<MapPoint> points,
    required ValueChanged<MapPoint> onSelectPoint,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => CityFeedSheet(
        points: points,
        onSelectPoint: (point) {
          Navigator.of(sheetContext).pop();
          onSelectPoint(point);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const SizedBox(height: AppSpacing.sm),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.borderStrong,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.xxs,
                AppSpacing.sm,
              ),
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.dynamic_feed_rounded,
                    color: AppColors.spotPrimary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Semantics(
                          header: true,
                          child: Text(
                            'Что нового рядом',
                            style: textTheme.titleLarge,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          'Свежие точки, замеры воды и чайные тайники',
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'Закрыть ленту',
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(),
            if (points.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Text(
                  'Пока нет обновлений в этом районе.',
                  textAlign: TextAlign.center,
                  style: textTheme.bodyMedium,
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.sm,
                    AppSpacing.md,
                    AppSpacing.xl,
                  ),
                  itemCount: points.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: AppSpacing.sm),
                  itemBuilder: (context, index) {
                    final point = points[index];
                    return _FeedPointTile(
                      point: point,
                      onTap: () => onSelectPoint(point),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FeedPointTile extends StatelessWidget {
  const _FeedPointTile({
    required this.point,
    required this.onTap,
  });

  final MapPoint point;
  final VoidCallback onTap;

  Color get _accent => switch (point.category) {
        PointCategory.spot => AppColors.spotPrimary,
        PointCategory.spring => AppColors.springPrimary,
        PointCategory.cache => AppColors.cachePrimary,
        PointCategory.teahouse => AppColors.eighthCupText,
      };

  Color get _softBg => switch (point.category) {
        PointCategory.spot => AppColors.spotSoft,
        PointCategory.spring => AppColors.springSoft,
        PointCategory.cache => AppColors.cacheSoft,
        PointCategory.teahouse => AppColors.eighthCupSoft,
      };

  IconData get _icon => switch (point.category) {
        PointCategory.spot => Icons.emoji_food_beverage_rounded,
        PointCategory.spring => Icons.water_drop_rounded,
        PointCategory.cache => Icons.inventory_2_rounded,
        PointCategory.teahouse => Icons.storefront_rounded,
      };

  String _summaryLine() {
    if (point.category == PointCategory.spring && point.latestPpm != null) {
      final ph = point.latestPh != null
          ? ' • pH ${point.latestPh!.toStringAsFixed(1)}'
          : '';
      return 'PPM ${point.latestPpm}$ph';
    }
    if (point.category == PointCategory.cache &&
        point.cacheRadiusMeters != null) {
      return 'Радиус ${point.cacheRadiusMeters} м • ${point.cacheMode?.label ?? 'Тайник'}';
    }
    if (point.subtitle != null && point.subtitle!.isNotEmpty) {
      return point.subtitle!;
    }
    return point.category.label;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: AppColors.bgCanvas,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
        side: BorderSide(
          color: point.isVerifiedBy8Cha
              ? AppColors.eighthCupGold.withValues(alpha: 0.7)
              : AppColors.borderSubtle,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: _softBg,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
                child: Icon(_icon, color: _accent, size: 20),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            point.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleSmall,
                          ),
                        ),
                        if (point.isVerifiedBy8Cha) ...<Widget>[
                          const SizedBox(width: AppSpacing.xs),
                          const Icon(
                            Icons.verified_rounded,
                            size: 16,
                            color: AppColors.eighthCupText,
                            semanticLabel: 'Одобрено Восьмой чашей',
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      _summaryLine(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.tabularLabel(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
