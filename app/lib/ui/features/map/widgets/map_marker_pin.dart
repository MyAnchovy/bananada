import 'dart:math' as math;

import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Branded outdoor map pin following the exact shapes, colors, z-hierarchy,
/// and «Проверено Восьмой чашей» double gold frame from `05-UX-Architecture.md`.
class MapMarkerPin extends StatelessWidget {
  const MapMarkerPin({
    required this.point,
    required this.isSelected,
    required this.onTap,
    super.key,
  });

  final MapPoint point;
  final bool isSelected;
  final VoidCallback onTap;

  /// Returns outer hit-target dimensions (`>= 48x48dp`) for `Marker`.
  static Size markerCanvasSize(MapPoint point) {
    if (point.isVerifiedBy8Cha) {
      return const Size(62, 68);
    }
    return const Size(52, 56);
  }

  Color get _fillColor {
    if (point.isOsmRaw) {
      return AppColors.surfacePrimary;
    }
    if (point.isPrivate) {
      return AppColors.privatePrimary;
    }
    return switch (point.category) {
      PointCategory.spot => AppColors.spotPrimary,
      PointCategory.spring => AppColors.springPrimary,
      PointCategory.cache => AppColors.cachePrimary,
      PointCategory.teahouse => AppColors.eighthCupText,
    };
  }

  Color get _iconColor {
    if (point.isOsmRaw) {
      return AppColors.springPrimary;
    }
    return AppColors.surfacePrimary;
  }

  IconData get _iconData {
    if (point.isPrivate) {
      return Icons.lock_rounded;
    }
    return switch (point.category) {
      PointCategory.spot => Icons.emoji_food_beverage_rounded,
      PointCategory.spring => Icons.water_drop_rounded,
      PointCategory.cache => point.cacheFormat == CacheFormat.teaShelf
          ? Icons.shelves
          : Icons.inventory_2_rounded,
      PointCategory.teahouse => Icons.storefront_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final isVerified = point.isVerifiedBy8Cha;
    final bodyWidth = isVerified
        ? 46.0
        : (point.isOsmRaw ? 28.0 : 36.0);
    final bodyHeight = isVerified
        ? 52.0
        : (point.isOsmRaw ? 32.0 : 42.0);

    final statusParts = <String>[
      '${point.category.label}: ${point.title}',
      if (isVerified) 'Проверено Восьмой чашей',
      if (point.hasAlert) 'Внимание: предупреждение о безопасности',
      if (point.cacheStatus?.needsAttention ?? false) point.cacheStatus!.label,
      if (point.isOsmRaw) 'OSM без замеров',
      if (point.isPrivate) 'Личная точка',
    ];

    return Semantics(
      button: true,
      selected: isSelected,
      excludeSemantics: true,
      label: statusParts.join(', '),
      child: FocusableActionDetector(
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
          child: AnimatedScale(
            scale: isSelected ? 1.16 : 1.0,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutBack,
            child: SizedBox(
              width: bodyWidth + 10,
              height: bodyHeight + 8,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: <Widget>[
                  // Soft ground contact shadow
                  Positioned(
                    bottom: 2,
                    child: Container(
                      width: bodyWidth * 0.56,
                      height: 6,
                      decoration: BoxDecoration(
                        color: AppColors.textPrimary.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  // Category-specific vector pin silhouette
                  Positioned(
                    top: 4,
                    child: SizedBox(
                      width: bodyWidth,
                      height: bodyHeight,
                      child: CustomPaint(
                        painter: _PinShapePainter(
                          category: point.category,
                          fillColor: _fillColor,
                          isVerifiedBy8Cha: isVerified,
                          isOsmRaw: point.isOsmRaw,
                          isSelected: isSelected,
                        ),
                        child: Align(
                          alignment: const Alignment(0, -0.22),
                          child: Icon(
                            _iconData,
                            size: isVerified
                                ? 20
                                : (point.isOsmRaw ? 14 : 17),
                            color: _iconColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Gold stamp «8» for «Проверено Восьмой чашей»
                  if (isVerified)
                    Positioned(
                      top: 0,
                      right: 1,
                      child: MediaQuery.withNoTextScaling(
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: AppColors.eighthCupText,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColors.surfacePrimary,
                              width: 2,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: const Text(
                            '8',
                            style: TextStyle(
                              color: AppColors.surfacePrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Alert indicator for contaminated spring
                  if (point.hasAlert)
                    const Positioned(
                      top: 0,
                      left: 1,
                      child: _StatusCornerDot(
                        color: AppColors.dangerDark,
                        symbol: '!',
                      ),
                    ),
                  // Amber attention indicator for stale / needs_check cache
                  if (!point.hasAlert &&
                      point.category == PointCategory.cache &&
                      (point.cacheStatus?.needsAttention ?? false))
                    const Positioned(
                      top: 0,
                      right: 1,
                      child: _StatusCornerDot(
                        color: AppColors.warning,
                        symbol: '?',
                      ),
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

class _StatusCornerDot extends StatelessWidget {
  const _StatusCornerDot({
    required this.color,
    required this.symbol,
  });

  final Color color;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    return MediaQuery.withNoTextScaling(
      child: Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.surfacePrimary, width: 1.8),
        ),
        alignment: Alignment.center,
        child: Text(
          symbol,
          style: const TextStyle(
            color: AppColors.surfacePrimary,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
      ),
    );
  }
}

class _PinShapePainter extends CustomPainter {
  const _PinShapePainter({
    required this.category,
    required this.fillColor,
    required this.isVerifiedBy8Cha,
    required this.isOsmRaw,
    required this.isSelected,
  });

  final PointCategory category;
  final Color fillColor;
  final bool isVerifiedBy8Cha;
  final bool isOsmRaw;
  final bool isSelected;

  @override
  void paint(Canvas canvas, Size size) {
    final path = _buildPath(size);

    if (isVerifiedBy8Cha) {
      // Outer white halo -> gold ring -> inner white border
      canvas.drawPath(
        path,
        Paint()
          ..color = AppColors.surfacePrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9.0
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = AppColors.eighthCupGold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5.5
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = AppColors.surfacePrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeJoin = StrokeJoin.round,
      );
    } else if (isOsmRaw) {
      canvas.drawPath(
        path,
        Paint()
          ..color = AppColors.surfacePrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.5
          ..strokeJoin = StrokeJoin.round,
      );
    } else {
      canvas.drawPath(
        path,
        Paint()
          ..color = isSelected
              ? AppColors.textPrimary
              : AppColors.surfacePrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSelected ? 5.5 : 4.5
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // Core fill
    canvas.drawPath(
      path,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );

    // Subtle teal outline for OSM raw spring drop
    if (isOsmRaw) {
      canvas.drawPath(
        path,
        Paint()
          ..color = AppColors.springPrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  Path _buildPath(Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;

    return switch (category) {
      PointCategory.spring => _buildTeardrop(w, h, cx),
      PointCategory.cache => _buildDiamondPin(w, h, cx),
      PointCategory.spot || PointCategory.teahouse => _buildRoundPin(w, h, cx),
    };
  }

  Path _buildRoundPin(double w, double h, double cx) {
    final radius = math.min(w * 0.44, h * 0.36);
    final circleCenterY = radius + 2;
    return Path()
      ..moveTo(cx, h - 2)
      ..quadraticBezierTo(
        cx - radius * 0.95,
        circleCenterY + radius * 0.85,
        cx - radius,
        circleCenterY,
      )
      ..arcToPoint(
        Offset(cx + radius, circleCenterY),
        radius: Radius.circular(radius),
      )
      ..quadraticBezierTo(
        cx + radius * 0.95,
        circleCenterY + radius * 0.85,
        cx,
        h - 2,
      )
      ..close();
  }

  Path _buildTeardrop(double w, double h, double cx) {
    final radius = math.min(w * 0.42, h * 0.34);
    final centerY = radius + 3;
    return Path()
      ..moveTo(cx, h - 2)
      ..cubicTo(
        cx - radius * 1.15,
        centerY + radius * 0.9,
        cx - radius * 1.05,
        centerY - radius * 0.2,
        cx,
        2,
      )
      ..cubicTo(
        cx + radius * 1.05,
        centerY - radius * 0.2,
        cx + radius * 1.15,
        centerY + radius * 0.9,
        cx,
        h - 2,
      )
      ..close();
  }

  Path _buildDiamondPin(double w, double h, double cx) {
    final top = 3.0;
    final midY = h * 0.41;
    final halfW = w * 0.44;
    final corner = 6.0;
    return Path()
      ..moveTo(cx, top)
      ..quadraticBezierTo(
        cx + halfW - corner,
        midY - corner,
        cx + halfW,
        midY,
      )
      ..lineTo(cx, h - 2)
      ..lineTo(cx - halfW, midY)
      ..quadraticBezierTo(
        cx - halfW + corner,
        midY - corner,
        cx,
        top,
      )
      ..close();
  }

  @override
  bool shouldRepaint(covariant _PinShapePainter oldDelegate) {
    return oldDelegate.category != category ||
        oldDelegate.fillColor != fillColor ||
        oldDelegate.isVerifiedBy8Cha != isVerifiedBy8Cha ||
        oldDelegate.isOsmRaw != isOsmRaw ||
        oldDelegate.isSelected != isSelected;
  }
}
