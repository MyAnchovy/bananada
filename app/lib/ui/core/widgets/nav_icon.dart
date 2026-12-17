import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// Monochrome vector navigation icon tinted with the ambient [IconTheme] color.
class NavSvgIcon extends StatelessWidget {
  const NavSvgIcon({
    required this.assetPath,
    this.size = 24,
    super.key,
  });

  final String assetPath;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color ?? AppColors.textSecondary;
    return SvgPicture.asset(
      assetPath,
      width: size,
      height: size,
      excludeFromSemantics: true,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }
}
