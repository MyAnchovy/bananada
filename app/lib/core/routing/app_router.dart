import 'package:bananada/ui/core/widgets/scaffold_with_nav_bar.dart';
import 'package:bananada/ui/features/about/views/about_screen.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:bananada/ui/features/map/views/map_screen.dart';
import 'package:bananada/ui/features/offline/views/offline_screen.dart';
import 'package:bananada/ui/features/profile/views/profile_screen.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Named route paths for the 4 persistent navigation branches.
final class AppRoutes {
  const AppRoutes._();

  static const String map = '/map';
  static const String offline = '/offline';
  static const String about = '/about';
  static const String profile = '/profile';
}

/// Builds the declarative [GoRouter] tree with [StatefulShellRoute.indexedStack]
/// preserving state across all 4 tabs.
GoRouter createAppRouter({
  required MapViewModel mapViewModel,
  TileProvider? tileProvider,
  GlobalKey<NavigatorState>? rootNavigatorKey,
}) {
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: AppRoutes.map,
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return ScaffoldWithNavBar(navigationShell: navigationShell);
        },
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.map,
                builder: (context, state) => MapScreen(
                  viewModel: mapViewModel,
                  tileProvider: tileProvider,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.offline,
                builder: (context, state) => OfflineScreen(
                  mapViewModel: mapViewModel,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.about,
                builder: (context, state) => AboutScreen(
                  mapViewModel: mapViewModel,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.profile,
                builder: (context, state) => ProfileScreen(
                  mapViewModel: mapViewModel,
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}
