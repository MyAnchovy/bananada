import 'dart:async';

import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/data/repositories/map_repository.dart';
import 'package:bananada/data/services/location_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:bananada/ui/features/map/widgets/city_feed_sheet.dart';
import 'package:bananada/ui/features/map/widgets/map_marker_pin.dart';
import 'package:bananada/ui/features/map/widgets/map_overlay_controls.dart';
import 'package:bananada/ui/features/map/widgets/point_preview_sheet.dart';
import 'package:bananada/ui/features/point_create/views/create_point_screen.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

/// Main interactive map screen (`S01`) with live GPS dot, debounced viewport
/// loading, search, outdoor category filters, branded pins, cache search radius
/// circle, city feed, point creation FAB, and contextual preview.
class MapScreen extends StatefulWidget {
  const MapScreen({
    required this.viewModel,
    required this.locationService,
    this.tileProvider,
    super.key,
  });

  final MapViewModel viewModel;
  final LocationService locationService;

  /// Optional custom [TileProvider] (used in widget tests to stay offline).
  final TileProvider? tileProvider;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  bool _isMapReady = false;
  int _lastHandledCameraRevision = 0;
  Timer? _viewportDebounce;

  @override
  void initState() {
    super.initState();
    widget.viewModel.addListener(_onViewModelChanged);
    if (!widget.viewModel.hasLoadedOnce && !widget.viewModel.isLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.viewModel.loadPoints();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant MapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      oldWidget.viewModel.removeListener(_onViewModelChanged);
      widget.viewModel.addListener(_onViewModelChanged);
    }
  }

  @override
  void dispose() {
    _viewportDebounce?.cancel();
    widget.viewModel.removeListener(_onViewModelChanged);
    _searchController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _onViewModelChanged() {
    if (_searchController.text != widget.viewModel.searchQuery) {
      _searchController.value = TextEditingValue(
        text: widget.viewModel.searchQuery,
        selection: TextSelection.collapsed(
          offset: widget.viewModel.searchQuery.length,
        ),
      );
    }

    final target = widget.viewModel.cameraTarget;
    if (target != null &&
        _isMapReady &&
        target.revision != _lastHandledCameraRevision) {
      _lastHandledCameraRevision = target.revision;
      _mapController.move(target.center, target.zoom);
    }
  }

  void _handleToggleOffline(MapPoint point) {
    final result = widget.viewModel.toggleOfflineSave(point);
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    if (result == true) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Карточка «${point.title}» добавлена в раздел «Офлайн» '
            '(${widget.viewModel.offlineSavedCount}/${widget.viewModel.offlineLimit}).',
          ),
        ),
      );
    } else if (result == false) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Карточка «${point.title}» убрана из «Офлайн».'),
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Достигнут лимит офлайн-карточек (${widget.viewModel.offlineLimit}). '
            'Удалите одну на вкладке «Офлайн», чтобы освободить место.',
          ),
        ),
      );
    }
  }

  void _refreshCurrentViewport() {
    _viewportDebounce?.cancel();
    if (!_isMapReady) {
      widget.viewModel.loadPoints();
      return;
    }
    try {
      final bounds = _mapController.camera.visibleBounds;
      final minLng = bounds.west.clamp(-180.0, 180.0);
      final maxLng = bounds.east.clamp(-180.0, 180.0);
      final minLat = bounds.south.clamp(-85.0, 85.0);
      final maxLat = bounds.north.clamp(-85.0, 85.0);
      if (minLat < maxLat) {
        widget.viewModel.loadPoints(
          minLng: minLng,
          minLat: minLat,
          maxLng: maxLng,
          maxLat: maxLat,
        );
        return;
      }
    } catch (_) {
      // Fall back to default Moscow bounds if camera bounds are unavailable.
    }
    widget.viewModel.loadPoints();
  }

  void _onMapEvent(MapEvent event) {
    if (event is! MapEventMoveEnd) {
      return;
    }
    if (!AppEnv.isSupabaseConfigured ||
        widget.viewModel.connectionStatus ==
            MapConnectionStatus.offlineFallback) {
      return;
    }
    _viewportDebounce?.cancel();
    _viewportDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) {
        _refreshCurrentViewport();
      }
    });
  }

  Future<void> _handleLocateUser() async {
    final result = await widget.viewModel.locateUser(widget.locationService);
    if (!mounted) {
      return;
    }
    if (result.isSuccess && result.coordinates != null) {
      if (AppEnv.isSupabaseConfigured) {
        _refreshCurrentViewport();
      }
    } else {
      widget.viewModel.recenterMap();
      final msg = result.errorMessage;
      if (msg != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(msg)));
      }
    }
  }

  void _openCreatePointWizard() {
    LatLng initialCenter =
        widget.viewModel.userLocation ?? MapViewModel.defaultCenter;
    if (_isMapReady) {
      try {
        initialCenter = _mapController.camera.center;
      } catch (_) {
        // Keep fallback center.
      }
    }
    context.push(
      '/create-point',
      extra: CreatePointArgs(initialCenter: initialCenter),
    );
  }

  void _openPointDetail(MapPoint point) {
    context.push('/point/${point.id}', extra: point);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final vm = widget.viewModel;
        final visiblePoints = vm.visiblePoints;
        final selected = vm.selectedPoint;
        final userLocation = vm.userLocation;
        final showCacheCircle = selected != null &&
            selected.category == PointCategory.cache &&
            selected.cacheRadiusMeters != null &&
            selected.cacheRadiusMeters! > 0;

        return FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Stack(
            children: <Widget>[
              // Fullscreen interactive map
              FocusTraversalOrder(
                order: const NumericFocusOrder(4),
                child: Semantics(
                  label: 'Интерактивная карта «Бананада»',
                  child: FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: MapViewModel.defaultCenter,
                      initialZoom: MapViewModel.defaultZoom,
                      minZoom: 4,
                      maxZoom: 18,
                      backgroundColor: AppColors.mapCanvasBg,
                      onMapReady: () {
                        _isMapReady = true;
                        final pending = vm.cameraTarget;
                        if (pending != null &&
                            pending.revision != _lastHandledCameraRevision) {
                          _lastHandledCameraRevision = pending.revision;
                          _mapController.move(pending.center, pending.zoom);
                        }
                      },
                      onMapEvent: _onMapEvent,
                      onTap: (_, _) => vm.selectPoint(null),
                    ),
                    children: <Widget>[
                      TileLayer(
                        urlTemplate: vm.safeTileUrl,
                        userAgentPackageName: AppLinks.packageName,
                        tileProvider: widget.tileProvider,
                      ),
                      if (showCacheCircle)
                        CircleLayer(
                          circles: <CircleMarker>[
                            CircleMarker(
                              point: selected.coordinates,
                              radius: selected.cacheRadiusMeters!.toDouble(),
                              useRadiusInMeter: true,
                              color:
                                  AppColors.cachePrimary.withValues(alpha: 0.14),
                              borderColor: AppColors.cachePrimary,
                              borderStrokeWidth: 2,
                            ),
                          ],
                        ),
                      if (userLocation != null)
                        MarkerLayer(
                          markers: <Marker>[
                            Marker(
                              key: const ValueKey<String>('user_gps_dot'),
                              point: userLocation,
                              width: 36,
                              height: 36,
                              child: const _UserLocationDot(),
                            ),
                          ],
                        ),
                      MarkerLayer(
                        markers: visiblePoints.map((point) {
                          final size = MapMarkerPin.markerCanvasSize(point);
                          return Marker(
                            key: ValueKey<String>('marker_${point.id}'),
                            point: point.coordinates,
                            width: size.width,
                            height: size.height,
                            alignment: Alignment.topCenter,
                            child: MapMarkerPin(
                              point: point,
                              isSelected: selected?.id == point.id,
                              onTap: () => vm.focusOnPoint(point),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),

              // Top floating search capsule + horizontal filter chips + status pill
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: FocusTraversalOrder(
                  order: const NumericFocusOrder(1),
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: MapSearchCapsule(
                              controller: _searchController,
                              hasQuery: vm.searchQuery.isNotEmpty,
                              isLoading: vm.isLoading,
                              onChanged: vm.setSearchQuery,
                              onClear: () => vm.setSearchQuery(''),
                              onRefresh: _refreshCurrentViewport,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              children: <Widget>[
                                for (final (index, filter)
                                    in MapFilter.values.indexed) ...<Widget>[
                                  if (index > 0) const SizedBox(width: 8),
                                  MapFilterChipButton(
                                    filter: filter,
                                    isSelected: vm.activeFilter == filter,
                                    onTap: () => vm.setFilter(filter),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: MapStatusBanner(
                              connectionStatus: vm.connectionStatus,
                              isEmptyAfterFilter:
                                  vm.hasLoadedOnce && visiblePoints.isEmpty,
                              onResetFilter: vm.resetFilters,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Bottom floating controls: left (attribution + «Лента») and
              // right (OSM + GPS Recenter + 56dp terracotta FAB).
              if (selected == null)
                Positioned(
                  left: AppSpacing.md,
                  right: AppSpacing.md,
                  bottom: AppSpacing.md,
                  child: FocusTraversalOrder(
                    order: const NumericFocusOrder(3),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Flexible(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.xs,
                                  vertical: AppSpacing.xxs,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.surfacePrimary
                                      .withValues(alpha: 0.92),
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusSm,
                                  ),
                                  border: Border.all(
                                    color: AppColors.borderSubtle,
                                  ),
                                ),
                                child: Text(
                                  AppLinks.mapAttributionText,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        fontSize: 11,
                                        color: AppColors.textSecondary,
                                      ),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Semantics(
                                button: true,
                                child: Material(
                                  color: AppColors.surfacePrimary,
                                  elevation: 3,
                                  shadowColor: AppColors.textPrimary
                                      .withValues(alpha: 0.16),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(24),
                                    side: const BorderSide(
                                      color: AppColors.borderSubtle,
                                    ),
                                  ),
                                  child: InkWell(
                                    onTap: () => CityFeedSheet.show(
                                      context,
                                      points: vm.recentFeedPoints,
                                      onSelectPoint: vm.focusOnPoint,
                                    ),
                                    borderRadius: BorderRadius.circular(24),
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minHeight: 48,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: AppSpacing.md,
                                          vertical: AppSpacing.sm,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: <Widget>[
                                            const Icon(
                                              Icons.dynamic_feed_rounded,
                                              size: 20,
                                              color: AppColors.spotPrimary,
                                            ),
                                            const SizedBox(width: AppSpacing.xs),
                                            Flexible(
                                              child: Text(
                                                'Лента',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .labelLarge,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            MapControlButton(
                              tooltip: vm.showOsmSprings
                                  ? 'Скрыть родники OSM без замеров'
                                  : 'Показать родники OSM без замеров',
                              icon: vm.showOsmSprings
                                  ? Icons.layers_rounded
                                  : Icons.layers_outlined,
                              isActive: vm.showOsmSprings,
                              isToggle: true,
                              activeColor: AppColors.springPrimary,
                              onPressed: () {
                                vm.toggleOsmSprings();
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    SnackBar(
                                      duration: const Duration(seconds: 2),
                                      content: Text(
                                        vm.showOsmSprings
                                            ? 'Слой родников OSM включён'
                                            : 'Сырые родники OSM скрыты',
                                      ),
                                    ),
                                  );
                              },
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            MapControlButton(
                              tooltip: vm.isLocating
                                  ? 'Определяем GPS...'
                                  : 'Моё местоположение GPS',
                              icon: vm.isLocating
                                  ? Icons.gps_not_fixed_rounded
                                  : Icons.my_location_rounded,
                              isActive: vm.userLocation != null,
                              activeColor: AppColors.springPrimary,
                              onPressed:
                                  vm.isLocating ? null : _handleLocateUser,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            SizedBox(
                              width: 56,
                              height: 56,
                              child: FloatingActionButton(
                                heroTag: 'map_add_point_fab',
                                onPressed: _openCreatePointWizard,
                                tooltip: 'Добавить точку',
                                backgroundColor: AppColors.spotPrimary,
                                foregroundColor: AppColors.surfacePrimary,
                                elevation: 4,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusCard,
                                  ),
                                ),
                                child: const Icon(Icons.add_rounded, size: 28),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

              // Contextual bottom preview card when a marker is selected
              if (selected != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: FocusTraversalOrder(
                    order: const NumericFocusOrder(2),
                    child: PointPreviewSheet(
                      point: selected,
                      isSavedOffline: vm.isSavedOffline(selected.id),
                      onClose: () => vm.selectPoint(null),
                      onToggleOffline: () => _handleToggleOffline(selected),
                      onOpenDetail: () => _openPointDetail(selected),
                      onReportSuspiciousCache: (cachePoint, details) =>
                          vm.reportSuspiciousCache(cachePoint, details: details),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _UserLocationDot extends StatelessWidget {
  const _UserLocationDot();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: AppColors.springPrimary.withValues(alpha: 0.22),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: AppColors.springPrimary,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.surfacePrimary, width: 2.5),
          ),
        ),
      ),
    );
  }
}
