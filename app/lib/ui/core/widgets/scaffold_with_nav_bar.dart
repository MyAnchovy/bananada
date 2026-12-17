import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/widgets/nav_icon.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Persistent Material 3 shell with 4 outdoor-friendly bottom navigation tabs
/// featuring bespoke tea-culture vector icons (shanshui scroll, luopan compass,
/// chawan with bajiao leaf, and bamboo-hat tea traveler).
class ScaffoldWithNavBar extends StatelessWidget {
  const ScaffoldWithNavBar({
    required this.navigationShell,
    super.key,
  });

  final StatefulNavigationShell navigationShell;

  void _onSelectBranch(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          color: AppColors.surfacePrimary,
          border: Border(
            top: BorderSide(color: AppColors.borderSubtle),
          ),
        ),
        child: NavigationBar(
          selectedIndex: navigationShell.currentIndex,
          onDestinationSelected: _onSelectBranch,
          destinations: const <NavigationDestination>[
            NavigationDestination(
              icon: NavSvgIcon(assetPath: 'assets/icons/nav_map_outline.svg'),
              selectedIcon: NavSvgIcon(
                assetPath: 'assets/icons/nav_map_filled.svg',
              ),
              label: 'Карта',
            ),
            NavigationDestination(
              icon: NavSvgIcon(
                assetPath: 'assets/icons/nav_offline_outline.svg',
              ),
              selectedIcon: NavSvgIcon(
                assetPath: 'assets/icons/nav_offline_filled.svg',
              ),
              label: 'Офлайн',
            ),
            NavigationDestination(
              icon: NavSvgIcon(assetPath: 'assets/icons/nav_about_outline.svg'),
              selectedIcon: NavSvgIcon(
                assetPath: 'assets/icons/nav_about_filled.svg',
              ),
              label: 'О проекте',
            ),
            NavigationDestination(
              icon: NavSvgIcon(
                assetPath: 'assets/icons/nav_profile_outline.svg',
              ),
              selectedIcon: NavSvgIcon(
                assetPath: 'assets/icons/nav_profile_filled.svg',
              ),
              label: 'Профиль',
            ),
          ],
        ),
      ),
    );
  }
}
