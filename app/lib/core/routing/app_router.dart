import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/location_service.dart';
import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/data/services/telegram_notify_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/widgets/scaffold_with_nav_bar.dart';
import 'package:bananada/ui/features/about/views/about_screen.dart';
import 'package:bananada/ui/features/auth/view_models/auth_view_model.dart';
import 'package:bananada/ui/features/cache_create/views/create_cache_screen.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:bananada/ui/features/map/views/map_screen.dart';
import 'package:bananada/ui/features/moderation/views/moderation_screen.dart';
import 'package:bananada/ui/features/offline/views/offline_compass_screen.dart';
import 'package:bananada/ui/features/offline/views/offline_screen.dart';
import 'package:bananada/ui/features/point_create/views/create_point_screen.dart';
import 'package:bananada/ui/features/point_detail/views/point_detail_screen.dart';
import 'package:bananada/ui/features/point_edit/views/edit_point_screen.dart';
import 'package:bananada/ui/features/profile/views/profile_screen.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

/// Named route paths for persistent tabs and full-screen Stage 4 flows.
final class AppRoutes {
  const AppRoutes._();

  static const String map = '/map';
  static const String offline = '/offline';
  static const String about = '/about';
  static const String profile = '/profile';
  static const String createPoint = '/create-point';
  static const String createCache = '/create-cache';
  static const String moderation = '/moderation';
  static const String compass = '/compass';
  static const String pointDetail = '/point/:id';
  static const String editPoint = '/point/:id/edit';
}

/// Builds the declarative [GoRouter] tree with [StatefulShellRoute.indexedStack]
/// preserving state across all 4 tabs and full-screen modal routes on root.
GoRouter createAppRouter({
  required MapViewModel mapViewModel,
  required AuthViewModel authViewModel,
  required PointRepository pointRepository,
  required PhotoUploadService photoUploadService,
  required LocationService locationService,
  TelegramNotifyService? telegramNotifyService,
  TileProvider? tileProvider,
  GlobalKey<NavigatorState>? rootNavigatorKey,
}) {
  final tgNotify = telegramNotifyService ?? DefaultTelegramNotifyService();
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: AppRoutes.map,
    redirect: (context, state) {
      if (state.uri.scheme == AppLinks.packageName ||
          state.uri.host == 'login-callback' ||
          state.uri.path == '/login-callback') {
        return AppRoutes.profile;
      }
      return null;
    },
    errorBuilder: (context, state) => MapScreen(
      viewModel: mapViewModel,
      locationService: locationService,
      pointRepository: pointRepository,
      tileProvider: tileProvider,
    ),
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
                  locationService: locationService,
                  pointRepository: pointRepository,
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
                  authViewModel: authViewModel,
                  pointRepository: pointRepository,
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
                  authViewModel: authViewModel,
                  pointRepository: pointRepository,
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.createPoint,
        builder: (context, state) {
          final args =
              state.extra is CreatePointArgs ? state.extra as CreatePointArgs : null;
          return CreatePointScreen(
            mapViewModel: mapViewModel,
            authViewModel: authViewModel,
            pointRepository: pointRepository,
            photoUploadService: photoUploadService,
            locationService: locationService,
            initialArgs: args,
            tileProvider: tileProvider,
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.createCache,
        builder: (context, state) {
          final initialCenter =
              state.extra is LatLng ? state.extra as LatLng : null;
          return CreateCacheScreen(
            mapViewModel: mapViewModel,
            authViewModel: authViewModel,
            pointRepository: pointRepository,
            photoUploadService: photoUploadService,
            locationService: locationService,
            telegramNotifyService: tgNotify,
            initialCenter: initialCenter,
            tileProvider: tileProvider,
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.moderation,
        builder: (context, state) => ModerationScreen(
          mapViewModel: mapViewModel,
          authViewModel: authViewModel,
          pointRepository: pointRepository,
          telegramNotifyService: tgNotify,
        ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.compass,
        builder: (context, state) {
          final point = state.extra is MapPoint
              ? state.extra as MapPoint
              : (mapViewModel.savedOfflinePoints.isNotEmpty
                  ? mapViewModel.savedOfflinePoints.first
                  : null);
          if (point == null) {
            return OfflineScreen(
              mapViewModel: mapViewModel,
              authViewModel: authViewModel,
              pointRepository: pointRepository,
            );
          }
          return OfflineCompassScreen(
            point: point,
            mapViewModel: mapViewModel,
            tileProvider: tileProvider,
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.pointDetail,
        builder: (context, state) {
          final pointId = state.pathParameters['id'] ?? '';
          final initialPoint =
              state.extra is MapPoint ? state.extra as MapPoint : null;
          return PointDetailScreen(
            pointId: pointId,
            initialPoint: initialPoint,
            mapViewModel: mapViewModel,
            authViewModel: authViewModel,
            pointRepository: pointRepository,
            photoUploadService: photoUploadService,
            telegramNotifyService: tgNotify,
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.editPoint,
        builder: (context, state) {
          final detail = state.extra is PointDetail
              ? state.extra as PointDetail
              : null;
          if (detail == null) {
            return PointDetailScreen(
              pointId: state.pathParameters['id'] ?? '',
              mapViewModel: mapViewModel,
              authViewModel: authViewModel,
              pointRepository: pointRepository,
              photoUploadService: photoUploadService,
              telegramNotifyService: tgNotify,
            );
          }
          return EditPointScreen(
            initialDetail: detail,
            mapViewModel: mapViewModel,
            authViewModel: authViewModel,
            pointRepository: pointRepository,
            photoUploadService: photoUploadService,
          );
        },
      ),
    ],
  );
}
