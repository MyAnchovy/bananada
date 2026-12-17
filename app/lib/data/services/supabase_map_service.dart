import 'dart:async';

import 'package:bananada/domain/models/app_remote_config.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Stateless wrapper over Supabase RPC and PostgREST calls for map data.
class SupabaseMapService {
  SupabaseMapService({
    this._client,
    this.requestTimeout = const Duration(seconds: 8),
  });

  final SupabaseClient? _client;
  final Duration requestTimeout;

  bool get isAvailable => _client != null;

  /// Calls `public.get_map_points(...)` RPC within the given geographic bounds.
  Future<List<MapPoint>> fetchMapPoints({
    required double minLng,
    required double minLat,
    required double maxLng,
    required double maxLat,
    PointCategory? category,
    bool only8Cha = false,
    bool includeOsm = true,
  }) async {
    final client = _client;
    if (client == null) {
      throw StateError('Supabase client is not initialized');
    }

    final dynamic response = await client
        .rpc<dynamic>(
          'get_map_points',
          params: <String, dynamic>{
            'min_lng': minLng,
            'min_lat': minLat,
            'max_lng': maxLng,
            'max_lat': maxLat,
            'p_type': category?.apiValue,
            'p_only_8cha': only8Cha,
            'p_include_osm': includeOsm,
          },
        )
        .timeout(requestTimeout);

    if (response is! List<dynamic>) {
      return const <MapPoint>[];
    }

    final points = <MapPoint>[];
    for (final item in response) {
      if (item is Map<String, dynamic>) {
        try {
          points.add(MapPoint.fromRpcJson(item));
        } on FormatException {
          // Skip malformed rows defensively without breaking the viewport.
        }
      }
    }
    return points;
  }

  /// Reads singleton row (`id = 1`) from `public.app_config`.
  Future<AppRemoteConfig?> fetchAppConfig() async {
    final client = _client;
    if (client == null) {
      return null;
    }

    final row = await client
        .from('app_config')
        .select(
          'min_app_version, latest_app_version, update_url, '
          'map_style_url, feature_flags, updated_at',
        )
        .eq('id', 1)
        .maybeSingle()
        .timeout(requestTimeout);

    if (row == null) {
      return null;
    }
    return AppRemoteConfig.fromJson(row);
  }

  /// Sends an emergency suspicious-object report for a tea cache.
  Future<bool> reportSuspiciousCache({
    required String cacheId,
    String? details,
  }) async {
    final client = _client;
    if (client == null) {
      return false;
    }

    final dynamic response = await client
        .rpc<dynamic>(
          'report_suspicious_cache',
          params: <String, dynamic>{
            'p_cache_id': cacheId,
            'p_details': details,
          },
        )
        .timeout(requestTimeout);

    if (response is Map<String, dynamic>) {
      return response['ok'] == true;
    }
    return false;
  }
}
