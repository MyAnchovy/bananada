import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:bananada/core/config/app_env.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Immutable Web Mercator tile index `(z, x, y)`.
@immutable
final class SlippyTileCoord {
  const SlippyTileCoord({required this.z, required this.x, required this.y});

  final int z;
  final int x;
  final int y;

  @override
  bool operator ==(Object other) =>
      other is SlippyTileCoord && other.z == z && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(z, x, y);
}

/// Summary returned after downloading a 2x2 km micro-map tile pack.
@immutable
final class TileDownloadSummary {
  const TileDownloadSummary({
    required this.tileCount,
    required this.sizeBytes,
  });

  final int tileCount;
  final int sizeBytes;
}

/// Downloads and serves offline 2x2 km micro-map raster tiles for «Бананада».
class OfflineTileService {
  OfflineTileService({
    http.Client? httpClient,
    this._cacheRootResolver,
  }) : _httpClient = httpClient ?? http.Client();

  static const List<int> defaultMicroMapZooms = <int>[13, 14, 15];
  static const int maxTilesPerPack = 64;

  final http.Client _httpClient;
  final Future<Directory> Function()? _cacheRootResolver;
  Directory? _tilesRoot;

  /// Pure Web Mercator math: computes every tile overlapping a square of
  /// `(2 * halfSizeMeters) x (2 * halfSizeMeters)` centered at [center].
  static List<SlippyTileCoord> computeMicroMapTiles(
    LatLng center, {
    double halfSizeMeters = 1000.0,
    List<int> zooms = defaultMicroMapZooms,
  }) {
    final latRad = center.latitude * math.pi / 180.0;
    final cosLat = math.cos(latRad).abs().clamp(0.15, 1.0);
    final deltaLat = halfSizeMeters / 111320.0;
    final deltaLng = halfSizeMeters / (111320.0 * cosLat);

    final south = (center.latitude - deltaLat).clamp(-85.0, 85.0);
    final north = (center.latitude + deltaLat).clamp(-85.0, 85.0);
    final west = (center.longitude - deltaLng).clamp(-180.0, 180.0);
    final east = (center.longitude + deltaLng).clamp(-180.0, 180.0);

    final tiles = <SlippyTileCoord>[];
    for (final z in zooms) {
      final n = 1 << z;
      final minX = _lngToTileX(west, n);
      final maxX = _lngToTileX(east, n);
      final minY = _latToTileY(north, n);
      final maxY = _latToTileY(south, n);

      for (var x = minX; x <= maxX; x++) {
        for (var y = minY; y <= maxY; y++) {
          tiles.add(SlippyTileCoord(z: z, x: x, y: y));
          if (tiles.length >= maxTilesPerPack) {
            return List<SlippyTileCoord>.unmodifiable(tiles);
          }
        }
      }
    }
    return List<SlippyTileCoord>.unmodifiable(tiles);
  }

  static int _lngToTileX(double lng, int n) {
    final x = ((lng + 180.0) / 360.0 * n).floor();
    return x.clamp(0, n - 1);
  }

  static int _latToTileY(double lat, int n) {
    final latRad = lat * math.pi / 180.0;
    final y = ((1.0 -
                math.log(math.tan(latRad) + 1.0 / math.cos(latRad)) / math.pi) /
            2.0 *
            n)
        .floor();
    return y.clamp(0, n - 1);
  }

  Future<Directory> _resolveTilesRoot() async {
    if (_tilesRoot != null) {
      return _tilesRoot!;
    }
    final base = _cacheRootResolver != null
        ? await _cacheRootResolver()
        : await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'offline_tiles'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _tilesRoot = dir;
    return dir;
  }

  Future<File> tileFileFor(int z, int x, int y) async {
    final root = await _resolveTilesRoot();
    return File(p.join(root.path, '$z', '$x', '$y.png'));
  }

  /// Synchronously resolves the tile path once [_tilesRoot] is warmed up.
  File? cachedTileFileSync(int z, int x, int y) {
    final root = _tilesRoot;
    if (root == null) return null;
    final file = File(p.join(root.path, '$z', '$x', '$y.png'));
    return file.existsSync() ? file : null;
  }

  /// Warms up the cache root directory so [OfflineFirstTileProvider] can check
  /// local tiles synchronously on every map render frame.
  Future<void> ensureInitialized() async {
    try {
      await _resolveTilesRoot();
    } catch (_) {
      // Non-fatal in headless tests.
    }
  }

  /// Downloads a 2x2 km micro-map tile pack around [center] with polite
  /// concurrency (max 3 parallel requests) and reuses already-cached tiles.
  Future<TileDownloadSummary> downloadMicroMap({
    required LatLng center,
    required String urlTemplate,
    void Function(int completed, int total)? onProgress,
  }) async {
    try {
      await _resolveTilesRoot();
    } catch (_) {
      return const TileDownloadSummary(tileCount: 0, sizeBytes: 0);
    }

    final coords = computeMicroMapTiles(center);
    var completed = 0;
    var cachedCount = 0;
    var totalBytes = 0;

    // Polite concurrency cap (3 requests at a time)
    const batchSize = 3;
    for (var i = 0; i < coords.length; i += batchSize) {
      final slice = coords.skip(i).take(batchSize).toList();
      final results = await Future.wait(
        slice.map((tile) => _downloadSingleTile(tile, urlTemplate)),
      );
      for (final bytes in results) {
        completed += 1;
        if (bytes > 0) {
          cachedCount += 1;
          totalBytes += bytes;
        }
        onProgress?.call(completed, coords.length);
      }
    }

    return TileDownloadSummary(
      tileCount: cachedCount,
      sizeBytes: totalBytes,
    );
  }

  Future<int> _downloadSingleTile(
    SlippyTileCoord tile,
    String urlTemplate,
  ) async {
    try {
      final file = await tileFileFor(tile.z, tile.x, tile.y);
      if (await file.exists()) {
        final len = await file.length();
        if (len > 100) {
          return len;
        }
      }

      final subdomain = const <String>['a', 'b', 'c'][(tile.x + tile.y) % 3];
      final url = urlTemplate
          .replaceAll('{s}', subdomain)
          .replaceAll('{z}', '${tile.z}')
          .replaceAll('{x}', '${tile.x}')
          .replaceAll('{y}', '${tile.y}');
      final uri = Uri.tryParse(url);
      if (uri == null || uri.scheme != 'https') {
        return 0;
      }

      final response = await _httpClient.get(
        uri,
        headers: const <String, String>{
          'User-Agent': '${AppLinks.packageName}/1.0 (+https://t.me/eighthbowltea)',
        },
      ).timeout(const Duration(seconds: 8));

      if (response.statusCode != 200 || response.bodyBytes.length < 100) {
        return 0;
      }

      await file.parent.create(recursive: true);
      await file.writeAsBytes(response.bodyBytes, flush: false);
      return response.bodyBytes.length;
    } catch (_) {
      return 0;
    }
  }
}

/// Disk-first [TileProvider]: serves cached 2x2 km micro-map PNGs with zero
/// network latency in airplane mode, falling back to [NetworkTileProvider]
/// when online.
class OfflineFirstTileProvider extends TileProvider {
  OfflineFirstTileProvider({
    required this.tileService,
    TileProvider? networkFallback,
  }) : _networkFallback = networkFallback ??
            NetworkTileProvider(
              headers: const <String, String>{
                'User-Agent':
                    '${AppLinks.packageName}/1.0 (+https://t.me/eighthbowltea)',
              },
            );

  final OfflineTileService tileService;
  final TileProvider _networkFallback;

  @override
  bool get supportsCancelLoading => _networkFallback.supportsCancelLoading;

  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    TileLayer options,
    Future<void> cancelLoading,
  ) {
    final local = tileService.cachedTileFileSync(
      coordinates.z,
      coordinates.x,
      coordinates.y,
    );
    if (local != null) {
      return FileImage(local);
    }
    return _networkFallback.getImageWithCancelLoadingSupport(
      coordinates,
      options,
      cancelLoading,
    );
  }

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final local = tileService.cachedTileFileSync(
      coordinates.z,
      coordinates.x,
      coordinates.y,
    );
    if (local != null) {
      return FileImage(local);
    }
    if (_networkFallback.supportsCancelLoading) {
      return _networkFallback.getImageWithCancelLoadingSupport(
        coordinates,
        options,
        Completer<void>().future,
      );
    }
    return _networkFallback.getImage(coordinates, options);
  }

  @override
  void dispose() {
    _networkFallback.dispose();
    super.dispose();
  }
}
