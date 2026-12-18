import 'dart:async';
import 'dart:math' as math;

import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:bananada/ui/core/widgets/navigator_chooser_sheet.dart';
import 'package:bananada/ui/core/widgets/point_category_icon.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

/// Pure navigation math for the offline GPS compass.
final class CompassNavigationMath {
  const CompassNavigationMath._();

  static const double _earthRadiusMeters = 6371000.0;

  /// Great-circle Haversine distance in meters between [from] and [to].
  static double distanceMeters(LatLng from, LatLng to) {
    final dLat = _toRad(to.latitude - from.latitude);
    final dLng = _toRad(to.longitude - from.longitude);
    final lat1 = _toRad(from.latitude);
    final lat2 = _toRad(to.latitude);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return _earthRadiusMeters * c;
  }

  /// Forward initial bearing in degrees `[0, 360)` from [from] to [to].
  static double bearingDegrees(LatLng from, LatLng to) {
    final lat1 = _toRad(from.latitude);
    final lat2 = _toRad(to.latitude);
    final dLng = _toRad(to.longitude - from.longitude);
    final y = math.sin(dLng) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
    final deg = math.atan2(y, x) * 180.0 / math.pi;
    return (deg + 360.0) % 360.0;
  }

  /// Formats distance in Russian outdoor notation (`45 м`, `1.4 км`).
  static String formatDistanceRu(double meters) {
    if (!meters.isFinite || meters < 0) return '...';
    if (meters < 1000) {
      return '${meters.round()} м';
    }
    if (meters < 10000) {
      return '${(meters / 1000).toStringAsFixed(1)} км';
    }
    return '${(meters / 1000).round()} км';
  }

  /// 8-point Russian cardinal direction label for a `[0, 360)` bearing.
  static String cardinalRu(double degrees) {
    const dirs = <String>['С', 'СВ', 'В', 'ЮВ', 'Ю', 'ЮЗ', 'З', 'СЗ'];
    final idx = (((degrees % 360) + 360) % 360 / 45.0).round() % 8;
    return dirs[idx];
  }

  /// Full spoken Russian cardinal direction for TalkBack / VoiceOver.
  static String cardinalFullRu(double degrees) {
    const dirs = <String>[
      'север',
      'северо-восток',
      'восток',
      'юго-восток',
      'юг',
      'юго-запад',
      'запад',
      'северо-запад',
    ];
    final idx = (((degrees % 360) + 360) % 360 / 45.0).round() % 8;
    return dirs[idx];
  }

  static double _toRad(double deg) => deg * math.pi / 180.0;
}

/// Live Offline GPS Compass & 2x2 km Micro-Map screen (`/compass`).
/// Works completely without cellular data using GPS satellites, device
/// magnetometer heading (with north-up fallback), and disk-cached map tiles.
class OfflineCompassScreen extends StatefulWidget {
  const OfflineCompassScreen({
    required this.point,
    required this.mapViewModel,
    this.tileProvider,
    this.enableSensors = true,
    super.key,
  });

  final MapPoint point;
  final MapViewModel mapViewModel;
  final TileProvider? tileProvider;
  final bool enableSensors;

  @override
  State<OfflineCompassScreen> createState() => _OfflineCompassScreenState();
}

class _OfflineCompassScreenState extends State<OfflineCompassScreen> {
  StreamSubscription<Position>? _posSub;
  StreamSubscription<CompassEvent>? _compassSub;

  LatLng? _currentPos;
  double? _accuracyMeters;
  double? _headingDegrees;
  bool _hasCompassSensor = false;
  String? _gpsNotice;

  Color get _accent => switch (widget.point.category) {
        PointCategory.spot => AppColors.spotPrimary,
        PointCategory.spring => AppColors.springPrimary,
        PointCategory.cache => AppColors.cachePrimary,
        PointCategory.teahouse => AppColors.eighthCupText,
      };

  @override
  void initState() {
    super.initState();
    _currentPos = widget.mapViewModel.userLocation;
    if (widget.enableSensors) {
      unawaited(_startSensors());
    }
  }

  @override
  void dispose() {
    unawaited(_posSub?.cancel());
    unawaited(_compassSub?.cancel());
    super.dispose();
  }

  Future<void> _startSensors() async {
    // 1. Magnetometer compass stream (optional on devices/emulators)
    try {
      final events = FlutterCompass.events;
      if (events != null) {
        _compassSub = events.listen(
          (event) {
            final h = event.heading;
            if (h != null && h.isFinite && mounted) {
              setState(() {
                _hasCompassSensor = true;
                _headingDegrees = (h + 360.0) % 360.0;
              });
            }
          },
          onError: (_) {
            // Device lacks compass sensor; stay in north-up GPS bearing mode.
          },
        );
      }
    } catch (_) {
      // Ignore sensor init errors on unsupported platforms.
    }

    // 2. Live GPS satellite stream (works 100% offline without cellular data)
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          setState(() {
            _gpsNotice = 'Включите GPS в настройках телефона для живой стрелки.';
          });
        }
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          setState(() {
            _gpsNotice = 'Разрешите доступ к геолокации, чтобы компас показал дистанцию и курс.';
          });
        }
        return;
      }

      _posSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 3,
        ),
      ).listen(
        (pos) {
          if (!mounted) return;
          setState(() {
            _currentPos = LatLng(pos.latitude, pos.longitude);
            _accuracyMeters = pos.accuracy;
            _gpsNotice = null;
          });
        },
        onError: (_) {
          if (mounted) {
            setState(() {
              _gpsNotice = 'Ищем спутники GPS (на открытом месте сигнал быстрее)...';
            });
          }
        },
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _gpsNotice = 'Не удалось запустить GPS. Доступны координаты и микро-карта 2×2\u00A0км.';
        });
      }
    }
  }

  Future<void> _copyCoords() async {
    final text =
        '${widget.point.lat.toStringAsFixed(5)}, ${widget.point.lng.toStringAsFixed(5)}';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Координаты скопированы: $text')));
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final target = widget.point.coordinates;
    final current = _currentPos;
    final distance = current != null
        ? CompassNavigationMath.distanceMeters(current, target)
        : null;
    final bearing = current != null
        ? CompassNavigationMath.bearingDegrees(current, target)
        : null;

    // Relative angle to rotate the arrow: (bearing - heading) if magnetometer
    // is active, otherwise true bearing relative to North.
    final arrowDegrees = bearing == null
        ? 0.0
        : _hasCompassSensor && _headingDegrees != null
            ? (bearing - _headingDegrees! + 360.0) % 360.0
            : bearing;
    final arrowRadians = arrowDegrees * math.pi / 180.0;

    final isRadiusCache = widget.point.category == PointCategory.cache &&
        (widget.point.cacheRadiusMeters ?? 0) > 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('GPS\u2011компас'),
        actions: <Widget>[
          IconButton(
            onPressed: _copyCoords,
            tooltip: 'Скопировать координаты',
            icon: const Icon(Icons.copy_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: AppSpacing.screenListPadding,
        children: <Widget>[
          // Header card
          Card(
            child: Padding(
              padding: AppSpacing.cardPadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  MergeSemantics(
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: _accent,
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusSm),
                          ),
                          alignment: Alignment.center,
                          child: PointCategoryIcon(
                            category: widget.point.category,
                            color: AppColors.surfacePrimary,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                widget.point.category.label,
                                style: textTheme.labelSmall?.copyWith(
                                  color: _accent,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Semantics(
                                header: true,
                                child: Text(
                                  widget.point.title,
                                  style: textTheme.titleMedium,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Rotating outdoor compass dial
                  Center(
                    child: Builder(
                      builder: (context) {
                        final isLargeText =
                            MediaQuery.textScalerOf(context).scale(14) > 18;
                        final dialSize = isLargeText ? 192.0 : 172.0;
                        return Semantics(
                          image: true,
                          excludeSemantics: true,
                          label: distance != null && bearing != null
                              ? 'До цели ${CompassNavigationMath.formatDistanceRu(distance)}, '
                                  'азимут ${bearing.round()} градусов, '
                                  'направление ${CompassNavigationMath.cardinalFullRu(bearing)}'
                              : 'Ожидание сигнала GPS для определения направления',
                          child: Container(
                            width: dialSize,
                            height: dialSize,
                            decoration: BoxDecoration(
                              color: AppColors.bgCanvas,
                              shape: BoxShape.circle,
                              border: Border.all(color: _accent, width: 3),
                            ),
                            child: Stack(
                              alignment: Alignment.center,
                              children: <Widget>[
                                Positioned(
                                  top: 8,
                                  child: Text(
                                    _hasCompassSensor ? 'Курс' : 'С',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: AppColors.textSecondary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: AnimatedRotation(
                                    turns: arrowRadians / (2 * math.pi),
                                    duration: const Duration(milliseconds: 220),
                                    child: Icon(
                                      Icons.navigation_rounded,
                                      size: 62,
                                      color: bearing != null
                                          ? _accent
                                          : AppColors.textMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Distance & Bearing readouts
                  MergeSemantics(
                    child: Column(
                      children: <Widget>[
                        Text(
                          distance != null
                              ? CompassNavigationMath.formatDistanceRu(distance)
                              : 'Ожидаем GPS...',
                          textAlign: TextAlign.center,
                          style: AppTypography.tabularLabel(
                            fontSize: 28,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          bearing != null
                              ? 'Азимут ${bearing.round()}° (${CompassNavigationMath.cardinalRu(bearing)})'
                                  '${_accuracyMeters != null ? ' • GPS ±${_accuracyMeters!.round()} м' : ''}'
                              : 'Работает в авиарежиме напрямую от спутников GPS',
                          textAlign: TextAlign.center,
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),

                  if (!_hasCompassSensor && bearing != null) ...<Widget>[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      'Магнитометр не обнаружен: стрелка показывает азимут относительно севера.',
                      textAlign: TextAlign.center,
                      style: textTheme.labelSmall?.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],

                  if (_gpsNotice != null) ...<Widget>[
                    const SizedBox(height: AppSpacing.sm),
                    Semantics(
                      container: true,
                      liveRegion: true,
                      child: Container(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        decoration: BoxDecoration(
                          color: AppColors.warningSoft,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                          border: Border.all(color: AppColors.eighthCupText),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Padding(
                              padding: EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.gps_off_rounded,
                                size: 18,
                                color: AppColors.eighthCupText,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Text(
                                _gpsNotice!,
                                style: textTheme.bodySmall?.copyWith(
                                  color: AppColors.eighthCupText,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),

          // Offline 2x2 km micro-map card
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.sm,
                    AppSpacing.md,
                    AppSpacing.xs,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(
                            Icons.map_outlined,
                            size: 18,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                'Микро-карта 2×2\u00A0км (офлайн)',
                                style: textTheme.titleSmall,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.point.lat.toStringAsFixed(4)}, ${widget.point.lng.toStringAsFixed(4)}',
                        style: AppTypography.tabularLabel(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 240,
                  child: Semantics(
                    container: true,
                    excludeSemantics: true,
                    label:
                        'Офлайн микро-карта 2 на 2 километра вокруг точки «${widget.point.title}»',
                    child: FlutterMap(
                      options: MapOptions(
                        initialCenter: target,
                        initialZoom: 14.5,
                        minZoom: 12.5,
                        maxZoom: 16.5,
                        backgroundColor: AppColors.mapCanvasBg,
                      ),
                      children: <Widget>[
                        TileLayer(
                          urlTemplate: widget.mapViewModel.safeTileUrl,
                          userAgentPackageName: AppLinks.packageName,
                          tileProvider: widget.tileProvider,
                        ),
                        if (isRadiusCache)
                          CircleLayer(
                            circles: <CircleMarker>[
                              CircleMarker(
                                point: target,
                                radius: widget.point.cacheRadiusMeters!
                                    .toDouble(),
                                useRadiusInMeter: true,
                                color: AppColors.cachePrimary
                                    .withValues(alpha: 0.16),
                                borderColor: AppColors.cachePrimary,
                                borderStrokeWidth: 2,
                              ),
                            ],
                          ),
                        if (current != null)
                          PolylineLayer(
                            polylines: <Polyline>[
                              Polyline(
                                points: <LatLng>[current, target],
                                strokeWidth: 3,
                                color: _accent.withValues(alpha: 0.75),
                              ),
                            ],
                          ),
                        MarkerLayer(
                          markers: <Marker>[
                            Marker(
                              point: target,
                              width: 40,
                              height: 40,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: _accent,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppColors.surfacePrimary,
                                    width: 3,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: PointCategoryIcon(
                                  category: widget.point.category,
                                  color: AppColors.surfacePrimary,
                                  size: 20,
                                ),
                              ),
                            ),
                            if (current != null)
                              Marker(
                                point: current,
                                width: 22,
                                height: 22,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: AppColors.springPrimary,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: AppColors.surfacePrimary,
                                      width: 3,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Quick actions below micro-map
          FilledButton.icon(
            onPressed: () =>
                context.push('/point/${widget.point.id}', extra: widget.point),
            style: FilledButton.styleFrom(backgroundColor: _accent),
            icon: const Icon(Icons.description_outlined, size: 20),
            label: const Text('Открыть сохранённую карточку'),
          ),
          const SizedBox(height: AppSpacing.xs),
          OutlinedButton.icon(
            onPressed: () => NavigatorChooserSheet.show(
              context,
              title: widget.point.title,
              lat: widget.point.lat,
              lng: widget.point.lng,
            ),
            icon: const Icon(Icons.directions_rounded, size: 20),
            label: const Text('Построить маршрут в навигаторе'),
          ),
          const SizedBox(height: AppSpacing.xl),
        ],
      ),
    );
  }
}
