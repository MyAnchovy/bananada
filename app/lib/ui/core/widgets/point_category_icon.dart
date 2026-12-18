import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/ui/core/widgets/nav_icon.dart';
import 'package:material_ui/material_ui.dart';

/// Shared category icon renderer using our bespoke Chinese gongfu tea bowl SVG
/// for [PointCategory.spot] and crisp vector icons for springs, caches, and teahouses.
class PointCategoryIcon extends StatelessWidget {
  const PointCategoryIcon({
    required this.category,
    required this.color,
    this.size = 20,
    this.cacheFormat,
    this.isPrivatePin = false,
    super.key,
  });

  static const String teaSpotSvgAsset = 'assets/icons/pin_tea_spot.svg';

  final PointCategory category;
  final Color color;
  final double size;
  final CacheFormat? cacheFormat;
  final bool isPrivatePin;

  @override
  Widget build(BuildContext context) {
    if (isPrivatePin) {
      return Icon(Icons.lock_rounded, size: size, color: color);
    }

    return switch (category) {
      PointCategory.spot => NavSvgIcon(
          assetPath: teaSpotSvgAsset,
          size: size,
          color: color,
        ),
      PointCategory.spring => Icon(
          Icons.water_drop_rounded,
          size: size,
          color: color,
        ),
      PointCategory.cache => Icon(
          cacheFormat == CacheFormat.teaShelf
              ? Icons.shelves
              : Icons.inventory_2_rounded,
          size: size,
          color: color,
        ),
      PointCategory.teahouse => Icon(
          Icons.storefront_rounded,
          size: size,
          color: color,
        ),
    };
  }
}
