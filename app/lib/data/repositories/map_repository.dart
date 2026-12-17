import 'package:bananada/data/services/demo_seed_points.dart';
import 'package:bananada/data/services/supabase_map_service.dart';
import 'package:bananada/domain/models/app_remote_config.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:flutter/foundation.dart';

/// Describes the active data source behind the map points.
enum MapConnectionStatus {
  /// Connected to Supabase and rendering live cloud points.
  live,

  /// Connected to Supabase, cloud DB has no points yet, showing preview points.
  demoEmptyDb,

  /// Running without Supabase keys or network unavailable, showing demo points.
  offlineFallback,
}

/// Immutable result snapshot returned by [MapRepository.loadViewportPoints].
@immutable
final class MapFetchResult {
  const MapFetchResult({
    required this.points,
    required this.status,
    this.remoteConfig = AppRemoteConfig.defaults,
    this.errorMessage,
  });

  final List<MapPoint> points;
  final MapConnectionStatus status;
  final AppRemoteConfig remoteConfig;
  final String? errorMessage;
}

/// Contract for loading map points, remote config, and emergency cache alerts.
abstract interface class MapRepository {
  Future<MapFetchResult> loadViewportPoints({
    double minLng = 36.5,
    double minLat = 55.2,
    double maxLng = 38.5,
    double maxLat = 56.2,
    bool includeOsm = true,
  });

  Future<bool> reportSuspiciousCache({
    required MapPoint cachePoint,
    String? details,
  });
}

/// Default repository combining [SupabaseMapService] with [DemoSeedPoints].
class DefaultMapRepository implements MapRepository {
  DefaultMapRepository({
    required this._remoteService,
    List<MapPoint>? demoPoints,
  }) : _demoPoints = demoPoints ?? DemoSeedPoints.moscowPreview;

  final SupabaseMapService _remoteService;
  final List<MapPoint> _demoPoints;

  AppRemoteConfig _cachedConfig = AppRemoteConfig.defaults;

  @override
  Future<MapFetchResult> loadViewportPoints({
    double minLng = 36.5,
    double minLat = 55.2,
    double maxLng = 38.5,
    double maxLat = 56.2,
    bool includeOsm = true,
  }) async {
    final fallbackPoints = _filterOsm(_demoPoints, includeOsm: includeOsm);

    if (!_remoteService.isAvailable) {
      return MapFetchResult(
        points: fallbackPoints,
        status: MapConnectionStatus.offlineFallback,
        remoteConfig: _cachedConfig,
      );
    }

    try {
      final configFuture = _remoteService.fetchAppConfig().catchError(
            (Object _) => null,
          );
      final pointsFuture = _remoteService.fetchMapPoints(
        minLng: minLng,
        minLat: minLat,
        maxLng: maxLng,
        maxLat: maxLat,
        includeOsm: includeOsm,
      );

      final remoteConfig = await configFuture;
      if (remoteConfig != null) {
        _cachedConfig = remoteConfig;
      }

      final livePoints = await pointsFuture;
      if (livePoints.isEmpty) {
        return MapFetchResult(
          points: fallbackPoints,
          status: MapConnectionStatus.demoEmptyDb,
          remoteConfig: _cachedConfig,
        );
      }

      return MapFetchResult(
        points: livePoints,
        status: MapConnectionStatus.live,
        remoteConfig: _cachedConfig,
      );
    } catch (error) {
      return MapFetchResult(
        points: fallbackPoints,
        status: MapConnectionStatus.offlineFallback,
        remoteConfig: _cachedConfig,
        errorMessage: error.toString(),
      );
    }
  }

  @override
  Future<bool> reportSuspiciousCache({
    required MapPoint cachePoint,
    String? details,
  }) async {
    if (cachePoint.isDemo || !_remoteService.isAvailable) {
      return true;
    }

    try {
      return await _remoteService.reportSuspiciousCache(
        cacheId: cachePoint.id,
        details: details,
      );
    } catch (_) {
      return false;
    }
  }

  List<MapPoint> _filterOsm(
    List<MapPoint> source, {
    required bool includeOsm,
  }) {
    if (includeOsm) {
      return List<MapPoint>.unmodifiable(source);
    }
    return List<MapPoint>.unmodifiable(
      source.where((point) => !point.isOsmRaw),
    );
  }
}
