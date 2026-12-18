import 'dart:math' as math;

import 'package:bananada/data/services/hybrid_search_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/widgets/point_category_icon.dart';
import 'package:material_ui/material_ui.dart';

/// Floating dropdown card beneath the map search bar displaying hybrid results:
/// matching points from the full Russia/CIS database + Nominatim cities/places.
class HybridSearchDropdown extends StatelessWidget {
  const HybridSearchDropdown({
    required this.isSearching,
    required this.results,
    required this.onSelectPoint,
    required this.onSelectPlace,
    super.key,
  });

  final bool isSearching;
  final HybridSearchResults? results;
  final ValueChanged<MapPoint> onSelectPoint;
  final ValueChanged<PlaceSearchResult> onSelectPlace;

  Color _accentFor(PointCategory cat) => switch (cat) {
        PointCategory.spot => AppColors.spotPrimary,
        PointCategory.spring => AppColors.springPrimary,
        PointCategory.cache => AppColors.cachePrimary,
        PointCategory.teahouse => AppColors.eighthCupText,
      };

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final points = results?.points ?? const <MapPoint>[];
    final shownPoints = points.take(8).toList();
    final places = results?.places ?? const <PlaceSearchResult>[];
    final screenHeight = MediaQuery.sizeOf(context).height;
    final keyboardBottom = MediaQuery.viewInsetsOf(context).bottom;
    final dynamicMaxHeight = math.min(
      310.0,
      (screenHeight - keyboardBottom - 160.0).clamp(140.0, 310.0),
    );
    final pointsHeader = points.length > shownPoints.length
        ? 'Точки Бананады (показано ${shownPoints.length} из ${points.length})'
        : 'Точки Бананады (${points.length})';

    return Material(
      color: AppColors.surfacePrimary,
      elevation: 6,
      shadowColor: AppColors.textPrimary.withValues(alpha: 0.18),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
        side: const BorderSide(color: AppColors.borderStrong),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: dynamicMaxHeight),
        child: isSearching && (results == null || results!.isEmpty)
            ? Semantics(
                container: true,
                liveRegion: true,
                child: const Padding(
                  padding: EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: ExcludeSemantics(
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.spotPrimary,
                          ),
                        ),
                      ),
                      SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text('Ищем родники, места и города...'),
                      ),
                    ],
                  ),
                ),
              )
            : (points.isEmpty && places.isEmpty)
                ? Semantics(
                    container: true,
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Text(
                        'Ничего не найдено. Попробуйте название города, леса или родника.',
                        style: textTheme.bodySmall,
                      ),
                    ),
                  )
                : Semantics(
                    container: true,
                    liveRegion: true,
                    child: ListView(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xs,
                      ),
                      shrinkWrap: true,
                      children: <Widget>[
                        if (shownPoints.isNotEmpty) ...<Widget>[
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: AppSpacing.xxs,
                            ),
                            child: Semantics(
                              header: true,
                              child: Text(
                                pointsHeader,
                                style: textTheme.labelSmall?.copyWith(
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          for (final pt in shownPoints)
                            ListTile(
                              minTileHeight: 48,
                              minVerticalPadding: AppSpacing.xs,
                              leading: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: _accentFor(pt.category),
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusSm,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: PointCategoryIcon(
                                  category: pt.category,
                                  color: AppColors.surfacePrimary,
                                  size: 18,
                                ),
                              ),
                              title: Text(
                                pt.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall,
                              ),
                              subtitle: Text(
                                _pointMeta(pt),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodySmall,
                              ),
                              trailing: pt.isVerifiedBy8Cha
                                  ? const Icon(
                                      Icons.verified_rounded,
                                      size: 18,
                                      color: AppColors.eighthCupText,
                                      semanticLabel:
                                          'Одобрено Восьмой\u00A0чашей',
                                    )
                                  : const ExcludeSemantics(
                                      child: Icon(
                                        Icons.north_east_rounded,
                                        size: 18,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                              onTap: () => onSelectPoint(pt),
                            ),
                        ],
                        if (shownPoints.isNotEmpty && places.isNotEmpty)
                          const Divider(height: AppSpacing.sm),
                        if (places.isNotEmpty) ...<Widget>[
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: AppSpacing.xxs,
                            ),
                            child: Semantics(
                              header: true,
                              child: Text(
                                'Города и регионы',
                                style: textTheme.labelSmall?.copyWith(
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          for (final place in places)
                            ListTile(
                              minTileHeight: 48,
                              minVerticalPadding: AppSpacing.xs,
                              leading: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceSecondary,
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusSm,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: const ExcludeSemantics(
                                  child: Icon(
                                    Icons.location_city_rounded,
                                    size: 18,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                              title: Text(
                                place.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall,
                              ),
                              subtitle: place.subtitle.isNotEmpty
                                  ? Text(
                                      place.subtitle,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.bodySmall,
                                    )
                                  : null,
                              trailing: const ExcludeSemantics(
                                child: Icon(
                                  Icons.travel_explore_rounded,
                                  size: 18,
                                  color: AppColors.springPrimary,
                                ),
                              ),
                              onTap: () => onSelectPlace(place),
                            ),
                        ],
                      ],
                    ),
                  ),
      ),
    );
  }

  static String _pointMeta(MapPoint pt) {
    final parts = <String>[pt.category.label];
    if (pt.latestPpm != null) {
      parts.add('PPM ${pt.latestPpm}');
    }
    if (pt.isOsmRaw) {
      parts.add('OSM');
    }
    return parts.join(' • ');
  }
}
