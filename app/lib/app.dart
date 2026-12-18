import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/core/routing/app_router.dart';
import 'package:bananada/data/repositories/map_repository.dart';
import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/app_update_service.dart';
import 'package:bananada/data/services/auth_service.dart';
import 'package:bananada/data/services/hybrid_search_service.dart';
import 'package:bananada/data/services/location_service.dart';
import 'package:bananada/data/services/offline_store.dart';
import 'package:bananada/data/services/offline_tile_service.dart';
import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/data/services/supabase_map_service.dart';
import 'package:bananada/data/services/supabase_point_service.dart';
import 'package:bananada/data/services/telegram_notify_service.dart';
import 'package:bananada/ui/core/theme/app_theme.dart';
import 'package:bananada/ui/core/widgets/welcome_legend_dialog.dart';
import 'package:bananada/ui/features/auth/view_models/auth_view_model.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Root widget for «Бананада» managing shared MVVM dependencies and routing.
class BananadaApp extends StatefulWidget {
  const BananadaApp({
    this.mapRepository,
    this.pointRepository,
    this.authService,
    this.photoUploadService,
    this.locationService,
    this.telegramNotifyService,
    this.offlineStore,
    this.offlineTileService,
    this.hybridSearchService,
    this.appUpdateService,
    this.tileProvider,
    this.useGoogleFonts = true,
    this.showWelcomeOnStart = true,
    super.key,
  });

  final MapRepository? mapRepository;
  final PointRepository? pointRepository;
  final AuthService? authService;
  final PhotoUploadService? photoUploadService;
  final LocationService? locationService;
  final TelegramNotifyService? telegramNotifyService;
  final OfflineStore? offlineStore;
  final OfflineTileService? offlineTileService;
  final HybridSearchService? hybridSearchService;
  final AppUpdateService? appUpdateService;
  final TileProvider? tileProvider;
  final bool useGoogleFonts;
  final bool showWelcomeOnStart;

  @override
  State<BananadaApp> createState() => _BananadaAppState();
}

class _BananadaAppState extends State<BananadaApp> {
  final GlobalKey<NavigatorState> _rootNavigatorKey =
      GlobalKey<NavigatorState>();

  late final MapViewModel _mapViewModel;
  late final AuthViewModel _authViewModel;
  late final PointRepository _pointRepository;
  late final PhotoUploadService _photoUploadService;
  late final LocationService _locationService;
  late final TelegramNotifyService _telegramNotifyService;
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    final isTestMode = widget.tileProvider != null;
    final offlineStore = widget.offlineStore ??
        (isTestMode ? InMemoryOfflineStore() : SqfliteOfflineStore());
    final offlineTileService =
        widget.offlineTileService ?? OfflineTileService();
    final effectiveTileProvider = widget.tileProvider ??
        OfflineFirstTileProvider(tileService: offlineTileService);

    final mapRepository = widget.mapRepository ??
        DefaultMapRepository(
          remoteService: SupabaseMapService(),
          offlineStore: offlineStore,
        );
    _pointRepository = widget.pointRepository ??
        DefaultPointRepository(
          service: SupabasePointService(),
          offlineStore: offlineStore,
        );
    _photoUploadService =
        widget.photoUploadService ?? DefaultPhotoUploadService();
    _locationService =
        widget.locationService ?? const GeolocatorLocationService();
    _telegramNotifyService =
        widget.telegramNotifyService ?? DefaultTelegramNotifyService();

    _mapViewModel = MapViewModel(
      repository: mapRepository,
      telegramNotifyService: _telegramNotifyService,
      offlineStore: offlineStore,
      offlineTileService: offlineTileService,
      hybridSearchService: widget.hybridSearchService,
      appUpdateService: widget.appUpdateService,
      enableBackgroundTileDownload: !isTestMode,
    );
    _authViewModel = AuthViewModel(
      authService: widget.authService ?? SupabaseAuthService(),
    );

    _router = createAppRouter(
      mapViewModel: _mapViewModel,
      authViewModel: _authViewModel,
      pointRepository: _pointRepository,
      photoUploadService: _photoUploadService,
      locationService: _locationService,
      telegramNotifyService: _telegramNotifyService,
      tileProvider: effectiveTileProvider,
      rootNavigatorKey: _rootNavigatorKey,
    );

    if (widget.showWelcomeOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final navContext = _rootNavigatorKey.currentContext;
        if (mounted && navContext != null) {
          WelcomeLegendDialog.showIfFirstLaunch(navContext);
        }
      });
    }
  }

  @override
  void dispose() {
    _router.dispose();
    _authViewModel.dispose();
    _mapViewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: AppLinks.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(useGoogleFonts: widget.useGoogleFonts),
      routerConfig: _router,
    );
  }
}
