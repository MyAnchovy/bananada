import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/data/repositories/map_repository.dart';
import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/location_service.dart';
import 'package:bananada/data/services/telegram_notify_service.dart';
import 'package:bananada/domain/models/app_remote_config.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

/// Quick filter chips rendered on top of the main map screen.
enum MapFilter {
  all('Все'),
  only8Cha('Одобрено'),
  springs('Родники'),
  spots('Места'),
  caches('Тайники');

  const MapFilter(this.label);

  final String label;
}

/// One-shot camera focus directive emitted by [MapViewModel] to the map view.
@immutable
final class MapCameraTarget {
  const MapCameraTarget({
    required this.center,
    required this.zoom,
    required this.revision,
  });

  final LatLng center;
  final double zoom;
  final int revision;
}

/// Presentation logic and reactive state for the main map, GPS location,
/// private points, filters, search, and point preview selection.
class MapViewModel extends ChangeNotifier {
  MapViewModel({
    required this._repository,
    TelegramNotifyService? telegramNotifyService,
  }) : _telegramNotifyService =
            telegramNotifyService ?? DefaultTelegramNotifyService();

  static const LatLng defaultCenter = LatLng(55.765, 37.520);
  static const double defaultZoom = 10.9;

  final MapRepository _repository;
  final TelegramNotifyService _telegramNotifyService;

  List<MapPoint> _allPoints = const <MapPoint>[];
  List<MapPoint> _myPrivatePoints = const <MapPoint>[];
  MapFilter _activeFilter = MapFilter.all;
  String _searchQuery = '';
  bool _showOsmSprings = true;
  MapPoint? _selectedPoint;
  bool _isLoading = false;
  bool _isLoadingPrivatePoints = false;
  bool _hasLoadedOnce = false;
  LatLng? _userLocation;
  bool _isLocating = false;
  MapConnectionStatus _connectionStatus = MapConnectionStatus.offlineFallback;
  AppRemoteConfig _remoteConfig = AppRemoteConfig.defaults;
  String? _errorMessage;
  final Set<String> _hiddenPointIds = <String>{};
  final Set<String> _savedOfflineIds = <String>{};
  int _cameraRevision = 0;
  MapCameraTarget? _cameraTarget;
  int _loadRequestSeq = 0;
  bool _isDisposed = false;

  /// Validated HTTPS raster tile URL template (remote override or OSM fallback).
  String get safeTileUrl {
    final candidate = _remoteConfig.mapStyleUrl?.trim();
    if (candidate != null &&
        candidate.startsWith('https://') &&
        candidate.contains('{z}') &&
        candidate.contains('{x}') &&
        candidate.contains('{y}')) {
      return candidate;
    }
    return AppLinks.defaultMapTileUrl;
  }

  List<MapPoint> get allPoints => _allPoints;
  List<MapPoint> get myPrivatePoints => _myPrivatePoints;
  MapFilter get activeFilter => _activeFilter;
  String get searchQuery => _searchQuery;
  bool get showOsmSprings => _showOsmSprings;
  MapPoint? get selectedPoint => _selectedPoint;
  bool get isLoading => _isLoading;
  bool get isLoadingPrivatePoints => _isLoadingPrivatePoints;
  bool get hasLoadedOnce => _hasLoadedOnce;
  LatLng? get userLocation => _userLocation;
  bool get isLocating => _isLocating;
  MapConnectionStatus get connectionStatus => _connectionStatus;
  AppRemoteConfig get remoteConfig => _remoteConfig;
  String? get errorMessage => _errorMessage;
  MapCameraTarget? get cameraTarget => _cameraTarget;

  int get offlineSavedCount => _savedOfflineIds.length;
  int get offlineLimit => _remoteConfig.offlineFreeLimit;

  bool isSavedOffline(String pointId) => _savedOfflineIds.contains(pointId);

  List<MapPoint> get savedOfflinePoints => List<MapPoint>.unmodifiable(
        _allPoints.where(
          (point) =>
              _savedOfflineIds.contains(point.id) &&
              !_hiddenPointIds.contains(point.id),
        ),
      );

  /// Points currently visible on the map after applying category filter,
  /// editorial filter, OSM toggle, search query, and emergency hides.
  List<MapPoint> get visiblePoints {
    final normalizedQuery = _searchQuery.trim().toLowerCase();

    final filtered = _allPoints.where((point) {
      if (_hiddenPointIds.contains(point.id)) {
        return false;
      }
      if (!_showOsmSprings && point.isOsmRaw) {
        return false;
      }

      final matchesFilter = switch (_activeFilter) {
        MapFilter.all => true,
        MapFilter.only8Cha => point.isVerifiedBy8Cha,
        MapFilter.springs => point.category == PointCategory.spring,
        MapFilter.spots => point.category == PointCategory.spot,
        MapFilter.caches => point.category == PointCategory.cache,
      };
      if (!matchesFilter) {
        return false;
      }

      if (normalizedQuery.isNotEmpty) {
        final inTitle = point.title.toLowerCase().contains(normalizedQuery);
        final inSubtitle =
            (point.subtitle ?? '').toLowerCase().contains(normalizedQuery);
        if (!inTitle && !inSubtitle) {
          return false;
        }
      }

      return true;
    }).toList();

    // Paint OSM points first and «Одобрено Восьмой чашей» on top (z-order).
    filtered.sort((a, b) => _zPriority(a).compareTo(_zPriority(b)));
    return List<MapPoint>.unmodifiable(filtered);
  }

  /// Recent points sorted newest-first for the city activity feed.
  List<MapPoint> get recentFeedPoints {
    final active = _allPoints
        .where((point) => !_hiddenPointIds.contains(point.id))
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return List<MapPoint>.unmodifiable(active);
  }

  int get verifiedBy8ChaCount => _allPoints
      .where(
        (point) => point.isVerifiedBy8Cha && !_hiddenPointIds.contains(point.id),
      )
      .length;

  static int _zPriority(MapPoint point) {
    if (point.isVerifiedBy8Cha) {
      return 100;
    }
    if (point.isOsmRaw) {
      return 20;
    }
    return switch (point.category) {
      PointCategory.cache => 65,
      PointCategory.spot => 60,
      PointCategory.spring => 60,
      PointCategory.teahouse => 70,
    };
  }

  Future<void> loadPoints({
    double minLng = 36.5,
    double minLat = 55.2,
    double maxLng = 38.5,
    double maxLat = 56.2,
  }) async {
    final requestId = ++_loadRequestSeq;
    _isLoading = true;
    _errorMessage = null;
    _notifySafe();

    try {
      final result = await _repository.loadViewportPoints(
        minLng: minLng,
        minLat: minLat,
        maxLng: maxLng,
        maxLat: maxLat,
        includeOsm: true,
      );
      if (_isDisposed || requestId != _loadRequestSeq) {
        return;
      }
      _allPoints = result.points;
      _connectionStatus = result.status;
      _remoteConfig = result.remoteConfig;
      _errorMessage = result.errorMessage;
      _hasLoadedOnce = true;

      if (_selectedPoint != null) {
        final stillExists = _allPoints.any(
          (point) =>
              point.id == _selectedPoint!.id &&
              !_hiddenPointIds.contains(point.id),
        );
        if (!stillExists) {
          _selectedPoint = null;
        }
      }
    } finally {
      if (!_isDisposed && requestId == _loadRequestSeq) {
        _isLoading = false;
        _notifySafe();
      }
    }
  }

  /// Fetches the device's real GPS position and centers the map at zoom 14.2.
  Future<LocationResult> locateUser(LocationService locationService) async {
    _isLocating = true;
    _notifySafe();

    try {
      final result = await locationService.getCurrentPosition();
      if (!_isDisposed && result.isSuccess && result.coordinates != null) {
        _userLocation = result.coordinates;
        _emitCameraTarget(result.coordinates!, 14.2);
      }
      return result;
    } finally {
      _isLocating = false;
      _notifySafe();
    }
  }

  /// Refreshes the signed-in user's private points shown on Offline -> «Личные».
  Future<void> loadMyPrivatePoints(PointRepository pointRepository) async {
    _isLoadingPrivatePoints = true;
    _notifySafe();

    try {
      final loaded = await pointRepository.fetchMyPrivatePoints();
      if (!_isDisposed) {
        _myPrivatePoints = loaded;
      }
    } finally {
      _isLoadingPrivatePoints = false;
      _notifySafe();
    }
  }

  void clearMyPrivatePoints() {
    if (_myPrivatePoints.isEmpty) {
      return;
    }
    _myPrivatePoints = const <MapPoint>[];
    _notifySafe();
  }

  /// Optimistically inserts or replaces a newly created/updated point locally.
  void insertOrUpdateLocalPoint(MapPoint point) {
    final next = _allPoints.where((item) => item.id != point.id).toList()
      ..add(point);
    _allPoints = List<MapPoint>.unmodifiable(next);
    if (point.isPrivate) {
      final nextPrivate =
          _myPrivatePoints.where((item) => item.id != point.id).toList()
            ..insert(0, point);
      _myPrivatePoints = List<MapPoint>.unmodifiable(nextPrivate);
    } else {
      _myPrivatePoints = List<MapPoint>.unmodifiable(
        _myPrivatePoints.where((item) => item.id != point.id),
      );
    }
    if (_selectedPoint?.id == point.id) {
      _selectedPoint = point;
    }
    _notifySafe();
  }

  /// Removes a soft-deleted point immediately from local map and private lists.
  void removeLocalPoint(String pointId) {
    _hiddenPointIds.add(pointId);
    _savedOfflineIds.remove(pointId);
    _allPoints = List<MapPoint>.unmodifiable(
      _allPoints.where((item) => item.id != pointId),
    );
    _myPrivatePoints = List<MapPoint>.unmodifiable(
      _myPrivatePoints.where((item) => item.id != pointId),
    );
    if (_selectedPoint?.id == pointId) {
      _selectedPoint = null;
    }
    _notifySafe();
  }

  void setFilter(MapFilter filter) {
    if (_activeFilter == filter) {
      return;
    }
    _activeFilter = filter;
    _reconcileSelectionWithVisible();
    notifyListeners();
  }

  /// Activates the «Одобрено» editorial filter and clears search text.
  void showOnly8ChaPoints() {
    _activeFilter = MapFilter.only8Cha;
    _searchQuery = '';
    _reconcileSelectionWithVisible();
    _emitCameraTarget(defaultCenter, defaultZoom);
    notifyListeners();
  }

  void resetFilters() {
    _activeFilter = MapFilter.all;
    _searchQuery = '';
    notifyListeners();
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) {
      return;
    }
    _searchQuery = query;
    _reconcileSelectionWithVisible();
    notifyListeners();
  }

  void toggleOsmSprings() {
    _showOsmSprings = !_showOsmSprings;
    _reconcileSelectionWithVisible();
    notifyListeners();
  }

  void selectPoint(MapPoint? point) {
    if (_selectedPoint?.id == point?.id) {
      return;
    }
    _selectedPoint = point;
    notifyListeners();
  }

  /// Selects [point], ensures it is not filtered out, and moves map camera so
  /// the marker & optional cache radius remain centered above the preview sheet.
  void focusOnPoint(MapPoint point) {
    if (!_showOsmSprings && point.isOsmRaw) {
      _showOsmSprings = true;
    }
    if (!visiblePoints.any((item) => item.id == point.id)) {
      _activeFilter = MapFilter.all;
      _searchQuery = '';
    }
    if (!_allPoints.any((item) => item.id == point.id)) {
      _allPoints = List<MapPoint>.unmodifiable(<MapPoint>[..._allPoints, point]);
    }
    _selectedPoint = point;
    // Offset camera slightly south so the pin stays centered in the visible top half.
    final framedCenter = LatLng(
      (point.lat - 0.0040).clamp(-85.0, 85.0),
      point.lng,
    );
    _emitCameraTarget(framedCenter, 14.5);
    notifyListeners();
  }

  /// Recenters the map camera back to the default region overview.
  void recenterMap() {
    _emitCameraTarget(defaultCenter, defaultZoom);
    notifyListeners();
  }

  /// Toggles a point in the local offline preview list (capped by [offlineLimit]).
  /// Returns `true` if added, `false` if removed, or `null` when limit is reached.
  bool? toggleOfflineSave(MapPoint point) {
    if (_savedOfflineIds.contains(point.id)) {
      _savedOfflineIds.remove(point.id);
      notifyListeners();
      return false;
    }
    if (_savedOfflineIds.length >= offlineLimit) {
      return null;
    }
    _savedOfflineIds.add(point.id);
    notifyListeners();
    return true;
  }

  /// Reports a suspicious tea cache and immediately removes it from the map.
  Future<bool> reportSuspiciousCache(
    MapPoint cachePoint, {
    String? details,
  }) async {
    final submitted = await _repository.reportSuspiciousCache(
      cachePoint: cachePoint,
      details: details,
    );
    if (submitted && !cachePoint.isDemo) {
      // Best-effort urgent Telegram alert to linked moderators
      await _telegramNotifyService.notifyEmergencyReport(
        cacheId: cachePoint.id,
      );
    }
    if (_isDisposed) {
      return submitted;
    }
    _hiddenPointIds.add(cachePoint.id);
    if (_selectedPoint?.id == cachePoint.id) {
      _selectedPoint = null;
    }
    _notifySafe();
    return submitted;
  }

  void _notifySafe() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  void _reconcileSelectionWithVisible() {
    final current = _selectedPoint;
    if (current == null) {
      return;
    }
    final isStillVisible = visiblePoints.any((item) => item.id == current.id);
    if (!isStillVisible) {
      _selectedPoint = null;
    }
  }

  void _emitCameraTarget(LatLng center, double zoom) {
    _cameraRevision += 1;
    _cameraTarget = MapCameraTarget(
      center: center,
      zoom: zoom,
      revision: _cameraRevision,
    );
  }
}
