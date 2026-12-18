import 'dart:async';

import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/data/repositories/map_repository.dart';
import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/app_update_service.dart';
import 'package:bananada/data/services/hybrid_search_service.dart';
import 'package:bananada/data/services/location_service.dart';
import 'package:bananada/data/services/offline_store.dart';
import 'package:bananada/data/services/offline_tile_service.dart';
import 'package:bananada/data/services/supabase_point_service.dart';
import 'package:bananada/data/services/telegram_notify_service.dart';
import 'package:bananada/domain/models/app_remote_config.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/offline_models.dart';
import 'package:bananada/domain/models/point_detail.dart';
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
/// private points, filters, hybrid search, SQLite offline cards, Outbox drafts,
/// In-App Update checks, and point preview selection.
class MapViewModel extends ChangeNotifier {
  MapViewModel({
    required this._repository,
    TelegramNotifyService? telegramNotifyService,
    OfflineStore? offlineStore,
    OfflineTileService? offlineTileService,
    HybridSearchService? hybridSearchService,
    AppUpdateService? appUpdateService,
    this._enableBackgroundTileDownload = false,
  })  : _telegramNotifyService =
            telegramNotifyService ?? DefaultTelegramNotifyService(),
        _offlineStore = offlineStore ?? InMemoryOfflineStore(),
        _offlineTileService = offlineTileService ?? OfflineTileService(),
        _hybridSearchService =
            hybridSearchService ?? DefaultHybridSearchService(),
        _appUpdateService = appUpdateService ?? const AppUpdateService() {
    unawaited(_hydrateOfflineState());
  }

  static const LatLng defaultCenter = LatLng(55.765, 37.520);
  static const double defaultZoom = 10.9;

  final MapRepository _repository;
  final TelegramNotifyService _telegramNotifyService;
  final OfflineStore _offlineStore;
  final OfflineTileService _offlineTileService;
  final HybridSearchService _hybridSearchService;
  final AppUpdateService _appUpdateService;
  final bool _enableBackgroundTileDownload;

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
  final Map<String, SavedOfflineCard> _savedOfflineCards =
      <String, SavedOfflineCard>{};
  final Map<String, double> _offlineDownloadProgress = <String, double>{};
  List<OutboxDraft> _outboxDrafts = const <OutboxDraft>[];
  bool _isSyncingOutbox = false;
  HybridSearchResults? _hybridSearchResults;
  bool _isSearchingRemote = false;
  int _searchRequestSeq = 0;
  String _installedVersion = '1.0.0';
  AppUpdateStatus? _updateStatus;
  bool _dismissedOptionalUpdate = false;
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
  OfflineTileService get offlineTileService => _offlineTileService;

  bool isSavedOffline(String pointId) => _savedOfflineIds.contains(pointId);

  bool isDownloadingOffline(String pointId) =>
      _offlineDownloadProgress.containsKey(pointId);

  double? offlineDownloadProgress(String pointId) =>
      _offlineDownloadProgress[pointId];

  List<SavedOfflineCard> get savedOfflineCards {
    final list = _savedOfflineCards.values
        .where((card) => !_hiddenPointIds.contains(card.point.id))
        .toList()
      ..sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return List<SavedOfflineCard>.unmodifiable(list);
  }

  List<MapPoint> get savedOfflinePoints {
    final ordered = <MapPoint>[];
    final seen = <String>{};
    for (final card in savedOfflineCards) {
      if (seen.add(card.point.id)) {
        ordered.add(card.point);
      }
    }
    for (final point in _allPoints) {
      if (_savedOfflineIds.contains(point.id) &&
          !_hiddenPointIds.contains(point.id) &&
          seen.add(point.id)) {
        ordered.add(point);
      }
    }
    return List<MapPoint>.unmodifiable(ordered);
  }

  List<OutboxDraft> get outboxDrafts => _outboxDrafts;
  bool get isSyncingOutbox => _isSyncingOutbox;
  HybridSearchResults? get hybridSearchResults => _hybridSearchResults;
  bool get isSearchingRemote => _isSearchingRemote;
  String get installedVersion => _installedVersion;
  AppUpdateStatus? get updateStatus => _updateStatus;
  bool get shouldShowUpdateBanner {
    final status = _updateStatus;
    if (status == null || !status.hasUpdate) return false;
    if (status.isRequired) return true;
    return !_dismissedOptionalUpdate;
  }

  void dismissUpdateBanner() {
    _dismissedOptionalUpdate = true;
    notifyListeners();
  }

  Future<void> _hydrateOfflineState() async {
    await _offlineTileService.ensureInitialized();
    final saved = await _offlineStore.loadSavedCards();
    final drafts = await _offlineStore.loadOutboxDrafts();
    final version = await _appUpdateService.getInstalledVersion();
    if (_isDisposed) return;

    for (final card in saved) {
      _savedOfflineIds.add(card.point.id);
      _savedOfflineCards[card.point.id] = card;
    }
    _outboxDrafts = drafts;
    _installedVersion = version;
    _updateStatus = AppUpdateService.evaluate(
      installedVersion: _installedVersion,
      config: _remoteConfig,
    );
    _notifySafe();
  }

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
      _updateStatus = AppUpdateService.evaluate(
        installedVersion: _installedVersion,
        config: _remoteConfig,
      );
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
    _savedOfflineCards.remove(pointId);
    unawaited(_offlineStore.deleteSavedCard(pointId));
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

  /// Toggles a point in the persistent SQLite offline list (capped by [offlineLimit]).
  /// Returns `true` if added, `false` if removed, or `null` when limit is reached.
  /// When [pointRepository] is supplied (or background tile download is enabled),
  /// asynchronously caches full card details and downloads the 2x2 km micro-map.
  bool? toggleOfflineSave(
    MapPoint point, {
    PointRepository? pointRepository,
  }) {
    if (_savedOfflineIds.contains(point.id)) {
      _savedOfflineIds.remove(point.id);
      _savedOfflineCards.remove(point.id);
      _offlineDownloadProgress.remove(point.id);
      unawaited(_offlineStore.deleteSavedCard(point.id));
      notifyListeners();
      return false;
    }
    if (_savedOfflineIds.length >= offlineLimit) {
      return null;
    }
    _savedOfflineIds.add(point.id);
    final initialCard = SavedOfflineCard(
      point: point,
      savedAt: DateTime.now().toUtc(),
    );
    _savedOfflineCards[point.id] = initialCard;
    unawaited(_offlineStore.upsertSavedCard(initialCard));
    notifyListeners();

    if (_enableBackgroundTileDownload || pointRepository != null) {
      unawaited(_downloadOfflinePack(point, pointRepository: pointRepository));
    }
    return true;
  }

  Future<void> _downloadOfflinePack(
    MapPoint point, {
    PointRepository? pointRepository,
  }) async {
    _offlineDownloadProgress[point.id] = 0.05;
    _notifySafe();

    try {
      Map<String, dynamic>? detailJson;
      if (pointRepository != null && !point.isDemo) {
        final detail = await pointRepository
            .fetchPointDetail(point.id, fallbackPoint: point)
            .catchError((Object _) => null);
        detailJson = detail?.rawJson;
      }

      TileDownloadSummary tileSummary = const TileDownloadSummary(
        tileCount: 0,
        sizeBytes: 0,
      );
      if (_enableBackgroundTileDownload) {
        tileSummary = await _offlineTileService.downloadMicroMap(
          center: point.coordinates,
          urlTemplate: safeTileUrl,
          onProgress: (completed, total) {
            if (_isDisposed || !_savedOfflineIds.contains(point.id)) return;
            _offlineDownloadProgress[point.id] =
                total > 0 ? (completed / total).clamp(0.05, 1.0) : 1.0;
            _notifySafe();
          },
        );
      }

      if (_isDisposed || !_savedOfflineIds.contains(point.id)) {
        return;
      }

      final completedCard = SavedOfflineCard(
        point: point,
        detailJson: detailJson ?? _savedOfflineCards[point.id]?.detailJson,
        tileCount: tileSummary.tileCount,
        sizeBytes: tileSummary.sizeBytes,
        savedAt: DateTime.now().toUtc(),
      );
      _savedOfflineCards[point.id] = completedCard;
      await _offlineStore.upsertSavedCard(completedCard);
    } finally {
      _offlineDownloadProgress.remove(point.id);
      _notifySafe();
    }
  }

  /// Adds an offline Outbox draft to SQLite for later idempotent sync.
  Future<void> queueOutboxDraft(OutboxDraft draft) async {
    await _offlineStore.upsertOutboxDraft(draft);
    _outboxDrafts = await _offlineStore.loadOutboxDrafts();
    _notifySafe();
  }

  /// Removes an Outbox draft manually.
  Future<void> deleteOutboxDraft(String clientUuid) async {
    await _offlineStore.deleteOutboxDraft(clientUuid);
    _outboxDrafts = await _offlineStore.loadOutboxDrafts();
    _notifySafe();
  }

  /// Replays every queued Outbox draft against Supabase using its `client_uuid`.
  /// Returns `(syncedCount, failedCount)`.
  Future<({int synced, int failed})> syncOutbox(
    PointRepository pointRepository,
  ) async {
    if (_isSyncingOutbox || _outboxDrafts.isEmpty) {
      return (synced: 0, failed: 0);
    }
    _isSyncingOutbox = true;
    _notifySafe();

    var synced = 0;
    var failed = 0;
    try {
      final snapshot = List<OutboxDraft>.from(_outboxDrafts);
      for (final draft in snapshot) {
        try {
          await _replaySingleDraft(draft, pointRepository);
          await _offlineStore.deleteOutboxDraft(draft.clientUuid);
          synced += 1;
        } on PointServiceException catch (error) {
          failed += 1;
          await _offlineStore.updateOutboxError(
            draft.clientUuid,
            error.message,
          );
        } catch (_) {
          failed += 1;
          await _offlineStore.updateOutboxError(
            draft.clientUuid,
            'Нет связи с сервером. Повторим позже.',
          );
        }
      }
      _outboxDrafts = await _offlineStore.loadOutboxDrafts();
    } finally {
      _isSyncingOutbox = false;
      _notifySafe();
    }
    return (synced: synced, failed: failed);
  }

  Future<void> _replaySingleDraft(
    OutboxDraft draft,
    PointRepository repo,
  ) async {
    final p = draft.payload;
    switch (draft.draftType) {
      case OutboxDraftType.measurement:
        await repo.addSpringMeasurement(
          pointId: draft.pointId,
          clientUuid: draft.clientUuid,
          ppm: (p['ppm'] as num?)?.toInt(),
          ph: (p['ph'] as num?)?.toDouble(),
          tasteTags: (p['taste_tags'] as List<dynamic>? ?? const <dynamic>[])
              .map((e) => e.toString())
              .toList(),
          notes: p['notes'] as String?,
        );
      case OutboxDraftType.teaReview:
        await repo.addSpringTeaReview(
          pointId: draft.pointId,
          teaCategory: TeaCategory.fromApi(p['tea_category'] as String?),
          rating: TeaRating.fromApi(p['rating'] as String?),
          clientUuid: draft.clientUuid,
          teaName: p['tea_name'] as String?,
          notes: p['notes'] as String?,
        );
      case OutboxDraftType.checkin:
        final dateStr = p['checked_date'] as String?;
        await repo.createSpotCheckin(
          pointId: draft.pointId,
          clientUuid: draft.clientUuid,
          teaName: p['tea_name'] as String?,
          notes: p['notes'] as String?,
          checkedDate: dateStr != null ? DateTime.tryParse(dateStr) : null,
        );
      case OutboxDraftType.comment:
        await repo.addComment(
          pointId: draft.pointId,
          body: (p['body'] as String?) ?? '',
          clientUuid: draft.clientUuid,
        );
      case OutboxDraftType.cacheFind:
        await repo.addCacheFind(
          cacheId: draft.pointId,
          actionType: CacheFindAction.fromApi(p['action_type'] as String?),
          clientUuid: draft.clientUuid,
          note: p['note'] as String?,
        );
    }
  }

  /// Runs hybrid search across the full Supabase Russia/CIS database + Nominatim cities.
  Future<void> runHybridSearch(String query) async {
    final trimmed = query.trim();
    final seq = ++_searchRequestSeq;
    if (trimmed.length < 2) {
      _hybridSearchResults = null;
      _isSearchingRemote = false;
      _notifySafe();
      return;
    }

    _isSearchingRemote = true;
    _notifySafe();

    try {
      final results = await _hybridSearchService.search(
        query: trimmed,
        proximity: _userLocation ?? defaultCenter,
        localFallbackPoints: _allPoints,
      );
      if (_isDisposed || seq != _searchRequestSeq) {
        return;
      }
      _hybridSearchResults = results;
    } finally {
      if (!_isDisposed && seq == _searchRequestSeq) {
        _isSearchingRemote = false;
        _notifySafe();
      }
    }
  }

  void clearHybridSearch() {
    _searchRequestSeq += 1;
    _hybridSearchResults = null;
    _isSearchingRemote = false;
    notifyListeners();
  }

  /// Flies the camera to a geocoded city/place and triggers a fresh viewport load.
  void jumpToPlace(PlaceSearchResult place) {
    _searchQuery = '';
    _hybridSearchResults = null;
    _isSearchingRemote = false;
    _selectedPoint = null;
    _emitCameraTarget(place.coordinates, place.suggestedZoom);
    notifyListeners();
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
