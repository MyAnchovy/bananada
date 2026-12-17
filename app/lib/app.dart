import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/core/routing/app_router.dart';
import 'package:bananada/data/repositories/map_repository.dart';
import 'package:bananada/data/services/supabase_map_service.dart';
import 'package:bananada/ui/core/theme/app_theme.dart';
import 'package:bananada/ui/core/widgets/welcome_legend_dialog.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Root widget for «Бананада» managing shared MVVM dependencies and routing.
class BananadaApp extends StatefulWidget {
  const BananadaApp({
    this.mapRepository,
    this.tileProvider,
    this.useGoogleFonts = true,
    this.showWelcomeOnStart = true,
    super.key,
  });

  final MapRepository? mapRepository;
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
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    final repository = widget.mapRepository ??
        DefaultMapRepository(
          remoteService: SupabaseMapService(),
        );
    _mapViewModel = MapViewModel(repository: repository);
    _router = createAppRouter(
      mapViewModel: _mapViewModel,
      tileProvider: widget.tileProvider,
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
