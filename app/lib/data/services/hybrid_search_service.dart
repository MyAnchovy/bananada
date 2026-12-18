import 'dart:async';
import 'dart:convert';

import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Geocoded city / region / locality result returned by OpenStreetMap Nominatim.
@immutable
final class PlaceSearchResult {
  const PlaceSearchResult({
    required this.title,
    required this.subtitle,
    required this.coordinates,
    this.suggestedZoom = 11.5,
  });

  final String title;
  final String subtitle;
  final LatLng coordinates;
  final double suggestedZoom;
}

/// Combined search results across the full Supabase database and CIS/Russia places.
@immutable
final class HybridSearchResults {
  const HybridSearchResults({
    required this.query,
    this.points = const <MapPoint>[],
    this.places = const <PlaceSearchResult>[],
  });

  final String query;
  final List<MapPoint> points;
  final List<PlaceSearchResult> places;

  bool get isEmpty => points.isEmpty && places.isEmpty;
}

/// Contract for full-database + city/place hybrid search.
abstract interface class HybridSearchService {
  Future<HybridSearchResults> search({
    required String query,
    LatLng? proximity,
    List<MapPoint> localFallbackPoints = const <MapPoint>[],
  });
}

/// Production implementation combining `public.search_points` RPC and
/// Russia/CIS Nominatim geocoding with offline local fallback.
class DefaultHybridSearchService implements HybridSearchService {
  DefaultHybridSearchService({
    SupabaseClient? client,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 6),
  })  : _explicitClient = client,
        _httpClient = httpClient ?? http.Client();

  final SupabaseClient? _explicitClient;
  final http.Client _httpClient;
  final Duration timeout;

  SupabaseClient? get _client {
    if (_explicitClient != null) return _explicitClient;
    if (!AppEnv.isSupabaseConfigured) return null;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<HybridSearchResults> search({
    required String query,
    LatLng? proximity,
    List<MapPoint> localFallbackPoints = const <MapPoint>[],
  }) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) {
      return HybridSearchResults(query: trimmed);
    }

    final pointsFuture = _searchRemotePoints(
      trimmed,
      proximity: proximity,
      localFallbackPoints: localFallbackPoints,
    );
    final placesFuture = _searchNominatimPlaces(trimmed);

    final results = await Future.wait<Object>(<Future<Object>>[
      pointsFuture,
      placesFuture,
    ]);

    return HybridSearchResults(
      query: trimmed,
      points: results[0] as List<MapPoint>,
      places: results[1] as List<PlaceSearchResult>,
    );
  }

  Future<List<MapPoint>> _searchRemotePoints(
    String query, {
    required LatLng? proximity,
    required List<MapPoint> localFallbackPoints,
  }) async {
    final client = _client;
    if (client == null) {
      return _localFilter(query, localFallbackPoints);
    }

    try {
      final dynamic raw = await client.rpc<dynamic>(
        'search_points',
        params: <String, dynamic>{
          'p_query': query,
          'p_lat': proximity?.latitude,
          'p_lng': proximity?.longitude,
          'p_limit': 25,
        },
      ).timeout(timeout);

      if (raw is! List<dynamic>) {
        return _localFilter(query, localFallbackPoints);
      }

      final out = <MapPoint>[];
      for (final item in raw) {
        if (item is Map<String, dynamic>) {
          try {
            out.add(MapPoint.fromRpcJson(item));
          } catch (_) {
            // Skip malformed row.
          }
        }
      }
      return List<MapPoint>.unmodifiable(out);
    } catch (_) {
      return _localFilter(query, localFallbackPoints);
    }
  }

  List<MapPoint> _localFilter(String query, List<MapPoint> source) {
    final lower = query.toLowerCase();
    return List<MapPoint>.unmodifiable(
      source
          .where(
            (p) =>
                p.title.toLowerCase().contains(lower) ||
                (p.description ?? '').toLowerCase().contains(lower) ||
                (p.subtitle ?? '').toLowerCase().contains(lower),
          )
          .take(20),
    );
  }

  Future<List<PlaceSearchResult>> _searchNominatimPlaces(String query) async {
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', <String, String>{
        'format': 'jsonv2',
        'accept-language': 'ru',
        'countrycodes': 'ru,by,kz,kg,am,ge,uz',
        'limit': '5',
        'q': query,
      });

      final response = await _httpClient.get(
        uri,
        headers: const <String, String>{
          'User-Agent': '${AppLinks.packageName}/1.0 (+https://t.me/eighthbowltea)',
        },
      ).timeout(timeout);

      if (response.statusCode != 200) {
        return const <PlaceSearchResult>[];
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! List<dynamic>) {
        return const <PlaceSearchResult>[];
      }

      final places = <PlaceSearchResult>[];
      for (final item in decoded) {
        if (item is! Map<String, dynamic>) continue;
        final lat = double.tryParse((item['lat'] ?? '').toString());
        final lng = double.tryParse((item['lon'] ?? '').toString());
        final display = (item['display_name'] as String?)?.trim() ?? '';
        if (lat == null || lng == null || display.isEmpty) continue;

        final parts = display.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
        final title = parts.isNotEmpty ? parts.first : display;
        final subtitle = parts.length > 1 ? parts.skip(1).take(2).join(', ') : '';

        final placeType = (item['addresstype'] as String? ?? item['type'] as String? ?? '').toLowerCase();
        final zoom = switch (placeType) {
          'country' => 5.5,
          'state' || 'region' || 'province' => 8.5,
          'city' || 'town' => 11.2,
          'village' || 'hamlet' || 'suburb' => 13.0,
          _ => 12.2,
        };

        places.add(
          PlaceSearchResult(
            title: title,
            subtitle: subtitle,
            coordinates: LatLng(lat, lng),
            suggestedZoom: zoom,
          ),
        );
      }
      return List<PlaceSearchResult>.unmodifiable(places);
    } catch (_) {
      return const <PlaceSearchResult>[];
    }
  }
}
