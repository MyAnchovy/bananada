import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// Monochrome vector icon tinted with [color] or the ambient [IconTheme] color.
class NavSvgIcon extends StatelessWidget {
  const NavSvgIcon({
    required this.assetPath,
    this.size = 24,
    this.color,
    super.key,
  });

  final String assetPath;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final resolvedColor =
        color ?? IconTheme.of(context).color ?? AppColors.textSecondary;
    return SvgPicture.asset(
      assetPath,
      width: size,
      height: size,
      excludeFromSemantics: true,
      colorFilter: ColorFilter.mode(resolvedColor, BlendMode.srcIn),
    );
  }
}
