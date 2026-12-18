import 'package:bananada/data/services/demo_seed_points.dart';
import 'package:bananada/data/services/offline_store.dart';
import 'package:bananada/data/services/supabase_point_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/moderation_models.dart';
import 'package:bananada/domain/models/point_detail.dart';

/// Repository contract for point details, point creation, and user contributions.
abstract interface class PointRepository {
  Future<PointDetail?> fetchPointDetail(
    String pointId, {
    MapPoint? fallbackPoint,
  });

  Future<List<NearbyDuplicate>> checkNearbyDuplicate({
    required double lng,
    required double lat,
    required PointCategory category,
  });

  Future<String> createSpotOrSpring(CreatePointRequest request);

  Future<void> updateSpotOrSpring(UpdatePointRequest request);

  Future<void> setCoverPointPhoto({
    required String pointId,
    required String coverPhotoId,
    required List<PointPhoto> editablePhotos,
  });

  Future<SpotCheckin> createSpotCheckin({
    required String pointId,
    required String clientUuid,
    String? teaName,
    String? notes,
    UploadedPhoto? photo,
    DateTime? checkedDate,
  });

  Future<MeasurementSubmissionResult> addSpringMeasurement({
    required String pointId,
    required String clientUuid,
    int? ppm,
    double? ph,
    List<String> tasteTags = const <String>[],
    String? notes,
  });

  Future<void> addSpringTeaReview({
    required String pointId,
    required TeaCategory teaCategory,
    required TeaRating rating,
    required String clientUuid,
    String? teaName,
    String? notes,
  });

  Future<void> addPointPhoto({
    required String pointId,
    required UploadedPhoto photo,
    int sortOrder = 0,
  });

  Future<void> addComment({
    required String pointId,
    required String body,
    required String clientUuid,
  });

  Future<void> softDeleteOwnRecord({
    required String table,
    required String id,
  });

  Future<List<MapPoint>> fetchMyPrivatePoints();

  Future<CreateTeaCacheResult> createTeaCache(CreateTeaCacheRequest request);

  Future<String> addCacheFind({
    required String cacheId,
    required CacheFindAction actionType,
    required String clientUuid,
    String? note,
    UploadedPhoto? photo,
  });

  Future<EditorialStatus> toggle8ChaVerified({
    required String pointId,
    required bool verified,
  });

  Future<ModerationQueue> fetchModerationQueue();

  Future<CacheStatus> moderateTeaCache({
    required String cacheId,
    required bool approve,
  });

  Future<void> resolveReport({
    required String reportId,
    required String action,
  });

  Future<void> banUser({
    required String userId,
    String? reason,
  });

  Future<List<MapPoint>> fetchMyCaches();

  Future<TelegramLinkStatus?> fetchTelegramLinkStatus();

  Future<void> updateTelegramNotificationPrefs({
    bool? notifyNewCache,
    bool? notifyCacheFound,
    bool? notifySpringUpdate,
    bool? notifyReplies,
  });

  Future<TelegramLinkToken> createTelegramLinkToken();

  Future<void> unlinkTelegram();

  Future<void> confirmPoint(String pointId);

  Future<void> unconfirmPoint(String pointId);

  Future<void> reportPoint({
    required String pointId,
    required String reason,
    String? details,
  });

  Future<void> promoteUserTrust({
    required String targetUserId,
    required TrustLevel newLevel,
  });
}

/// Default [PointRepository] backed by [SupabasePointService] with SQLite
/// offline card fallback and rich synthesized detail views for demo points.
class DefaultPointRepository implements PointRepository {
  DefaultPointRepository({
    required this._service,
    this._offlineStore,
  });

  final SupabasePointService _service;
  final OfflineStore? _offlineStore;

  @override
  Future<PointDetail?> fetchPointDetail(
    String pointId, {
    MapPoint? fallbackPoint,
  }) async {
    final isDemoPoint =
        (fallbackPoint?.isDemo ?? false) || pointId.startsWith('demo-');

    if (!isDemoPoint && _service.isAvailable) {
      final live = await _service.fetchPointDetail(pointId);
      if (live != null) {
        return live;
      }
    }

    // Offline SQLite fallback for saved cards when forest/mobile signal is absent
    final savedCard = await _offlineStore?.getSavedCard(pointId);
    final offlineDetail = savedCard?.parsedDetail;
    if (offlineDetail != null) {
      return offlineDetail;
    }

    final seedPoint = fallbackPoint ??
        savedCard?.point ??
        DemoSeedPoints.moscowPreview
            .where((item) => item.id == pointId)
            .firstOrNull;
    if (seedPoint == null) {
      return null;
    }
    return _synthesizeDemoDetail(seedPoint);
  }

  @override
  Future<List<NearbyDuplicate>> checkNearbyDuplicate({
    required double lng,
    required double lat,
    required PointCategory category,
  }) {
    return _service.checkNearbyDuplicate(
      lng: lng,
      lat: lat,
      category: category,
    );
  }

  @override
  Future<String> createSpotOrSpring(CreatePointRequest request) {
    return _service.createSpotOrSpring(request);
  }

  @override
  Future<void> updateSpotOrSpring(UpdatePointRequest request) {
    return _service.updateSpotOrSpring(request);
  }

  @override
  Future<void> setCoverPointPhoto({
    required String pointId,
    required String coverPhotoId,
    required List<PointPhoto> editablePhotos,
  }) {
    return _service.setCoverPointPhoto(
      pointId: pointId,
      coverPhotoId: coverPhotoId,
      editablePhotos: editablePhotos,
    );
  }

  @override
  Future<SpotCheckin> createSpotCheckin({
    required String pointId,
    required String clientUuid,
    String? teaName,
    String? notes,
    UploadedPhoto? photo,
    DateTime? checkedDate,
  }) {
    return _service.createSpotCheckin(
      pointId: pointId,
      clientUuid: clientUuid,
      teaName: teaName,
      notes: notes,
      photo: photo,
      checkedDate: checkedDate,
    );
  }

  @override
  Future<MeasurementSubmissionResult> addSpringMeasurement({
    required String pointId,
    required String clientUuid,
    int? ppm,
    double? ph,
    List<String> tasteTags = const <String>[],
    String? notes,
  }) {
    return _service.addSpringMeasurement(
      pointId: pointId,
      clientUuid: clientUuid,
      ppm: ppm,
      ph: ph,
      tasteTags: tasteTags,
      notes: notes,
    );
  }

  @override
  Future<void> addSpringTeaReview({
    required String pointId,
    required TeaCategory teaCategory,
    required TeaRating rating,
    required String clientUuid,
    String? teaName,
    String? notes,
  }) {
    return _service.addSpringTeaReview(
      pointId: pointId,
      teaCategory: teaCategory,
      rating: rating,
      clientUuid: clientUuid,
      teaName: teaName,
      notes: notes,
    );
  }

  @override
  Future<void> addPointPhoto({
    required String pointId,
    required UploadedPhoto photo,
    int sortOrder = 0,
  }) {
    return _service.addPointPhoto(
      pointId: pointId,
      photo: photo,
      sortOrder: sortOrder,
    );
  }

  @override
  Future<void> addComment({
    required String pointId,
    required String body,
    required String clientUuid,
  }) {
    return _service.addComment(
      pointId: pointId,
      body: body,
      clientUuid: clientUuid,
    );
  }

  @override
  Future<void> softDeleteOwnRecord({
    required String table,
    required String id,
  }) {
    return _service.softDeleteOwnRecord(table: table, id: id);
  }

  @override
  Future<List<MapPoint>> fetchMyPrivatePoints() {
    return _service.fetchMyPrivatePoints();
  }

  @override
  Future<CreateTeaCacheResult> createTeaCache(CreateTeaCacheRequest request) {
    return _service.createTeaCache(request);
  }

  @override
  Future<String> addCacheFind({
    required String cacheId,
    required CacheFindAction actionType,
    required String clientUuid,
    String? note,
    UploadedPhoto? photo,
  }) {
    return _service.addCacheFind(
      cacheId: cacheId,
      actionType: actionType,
      clientUuid: clientUuid,
      note: note,
      photo: photo,
    );
  }

  @override
  Future<EditorialStatus> toggle8ChaVerified({
    required String pointId,
    required bool verified,
  }) {
    return _service.toggle8ChaVerified(pointId: pointId, verified: verified);
  }

  @override
  Future<ModerationQueue> fetchModerationQueue() {
    return _service.fetchModerationQueue();
  }

  @override
  Future<CacheStatus> moderateTeaCache({
    required String cacheId,
    required bool approve,
  }) {
    return _service.moderateTeaCache(cacheId: cacheId, approve: approve);
  }

  @override
  Future<void> resolveReport({
    required String reportId,
    required String action,
  }) {
    return _service.resolveReport(reportId: reportId, action: action);
  }

  @override
  Future<void> banUser({
    required String userId,
    String? reason,
  }) {
    return _service.banUser(userId: userId, reason: reason);
  }

  @override
  Future<List<MapPoint>> fetchMyCaches() {
    return _service.fetchMyCaches();
  }

  @override
  Future<TelegramLinkStatus?> fetchTelegramLinkStatus() {
    return _service.fetchTelegramLinkStatus();
  }

  @override
  Future<void> updateTelegramNotificationPrefs({
    bool? notifyNewCache,
    bool? notifyCacheFound,
    bool? notifySpringUpdate,
    bool? notifyReplies,
  }) {
    return _service.updateTelegramNotificationPrefs(
      notifyNewCache: notifyNewCache,
      notifyCacheFound: notifyCacheFound,
      notifySpringUpdate: notifySpringUpdate,
      notifyReplies: notifyReplies,
    );
  }

  @override
  Future<TelegramLinkToken> createTelegramLinkToken() {
    return _service.createTelegramLinkToken();
  }

  @override
  Future<void> unlinkTelegram() {
    return _service.unlinkTelegram();
  }

  @override
  Future<void> confirmPoint(String pointId) {
    return _service.confirmPoint(pointId);
  }

  @override
  Future<void> unconfirmPoint(String pointId) {
    return _service.unconfirmPoint(pointId);
  }

  @override
  Future<void> reportPoint({
    required String pointId,
    required String reason,
    String? details,
  }) {
    return _service.reportPoint(
      pointId: pointId,
      reason: reason,
      details: details,
    );
  }

  @override
  Future<void> promoteUserTrust({
    required String targetUserId,
    required TrustLevel newLevel,
  }) {
    return _service.promoteUserTrust(
      targetUserId: targetUserId,
      newLevel: newLevel,
    );
  }

  PointDetail _synthesizeDemoDetail(MapPoint point) {
    if (point.category == PointCategory.spot) {
      return PointDetail(
        point: point,
        authorName: 'Восьмая\u00A0чаша',
        authorTrust: TrustLevel.keeper,
        confirmationsCount: point.isVerifiedBy8Cha ? 12 : 3,
        spotDetails: SpotDetails(
          pointId: point.id,
          locationKind: point.isVerifiedBy8Cha
              ? SpotLocationKind.shore
              : SpotLocationKind.park,
          heatLevel: point.heatLevel ?? HeatLevel.thermosOnly,
          silenceLevel: point.silenceLevel ?? SilenceLevel.calm,
          hasBench: !point.isVerifiedBy8Cha,
          hasWindProtection: point.isVerifiedBy8Cha,
          hasWaterNearby: true,
          seasonality: SeasonalityKind.allYear,
        ),
        checkins: <SpotCheckin>[
          SpotCheckin(
            id: '${point.id}-checkin-1',
            pointId: point.id,
            checkedDate: '2026-12-16',
            authorName: 'Александр',
            authorTrust: TrustLevel.keeper,
            teaName: 'Старый шу пуэр 2018',
            notes: 'Тихое морозное утро, вода с родника дала мягкий густой настой.',
          ),
        ],
        comments: <PointComment>[
          PointComment(
            id: '${point.id}-comment-1',
            pointId: point.id,
            body: 'Удобная тропинка от остановки, лучше приходить до 10 утра.',
            createdAt: DateTime.utc(2026, 12, 15, 11, 20),
            authorName: 'Мария',
            authorTrust: TrustLevel.trusted,
          ),
        ],
      );
    }

    if (point.category == PointCategory.spring) {
      final hasMetrics = point.latestPpm != null || point.latestPh != null;
      return PointDetail(
        point: point,
        authorName: point.isOsmRaw ? 'OpenStreetMap' : 'Восьмая\u00A0чаша',
        authorTrust: point.isOsmRaw ? TrustLevel.newcomer : TrustLevel.keeper,
        confirmationsCount: point.isOsmRaw ? 0 : 18,
        springDetails: SpringDetails(
          pointId: point.id,
          sesStatus: point.isOsmRaw
              ? SesStatus.unknown
              : SesStatus.officialPotable,
          latestPpm: point.latestPpm,
          latestPh: point.latestPh,
          latestMeasuredAt: hasMetrics ? point.updatedAt : null,
        ),
        measurements: hasMetrics
            ? <SpringMeasurement>[
                SpringMeasurement(
                  id: '${point.id}-meas-1',
                  pointId: point.id,
                  createdAt: DateTime.utc(2026, 12, 15, 14, 15),
                  authorName: 'Александр',
                  authorTrust: TrustLevel.keeper,
                  ppm: point.latestPpm,
                  ph: point.latestPh,
                  tasteTags: const <String>['Мягкая', 'Сладковатая', 'Без запаха'],
                  notes: 'Свежий замер TDS-метром после оттепели, поток ровный.',
                ),
              ]
            : const <SpringMeasurement>[],
        teaReviews: hasMetrics
            ? <SpringTeaReview>[
                SpringTeaReview(
                  id: '${point.id}-review-1',
                  pointId: point.id,
                  teaCategory: TeaCategory.lightOolong,
                  teaName: 'Те Гуань Инь осеннего сбора',
                  rating: TeaRating.excellent,
                  notes: 'Аромат звонкий, сладость держится до восьмого пролива.',
                  createdAt: DateTime.utc(2026, 12, 15, 16, 0),
                  authorName: 'Илья',
                  authorTrust: TrustLevel.trusted,
                ),
                SpringTeaReview(
                  id: '${point.id}-review-2',
                  pointId: point.id,
                  teaCategory: TeaCategory.whiteTea,
                  teaName: 'Шоу Мэй 2019',
                  rating: TeaRating.excellent,
                  notes: 'Нежно и чисто, без горечи даже в термосе.',
                  createdAt: DateTime.utc(2026, 12, 14, 12, 30),
                  authorName: 'Мария',
                  authorTrust: TrustLevel.trusted,
                ),
              ]
            : const <SpringTeaReview>[],
      );
    }

    return PointDetail(
      point: point,
      authorName: 'Проверенный участник',
      authorTrust: TrustLevel.trusted,
      teaCache: TeaCacheDetails(
        pointId: point.id,
        radiusMeters: point.cacheRadiusMeters ?? 0,
        cacheMode: point.cacheMode,
        cacheFormat: point.cacheFormat,
        cacheStatus: point.cacheStatus,
        publicContentDesc: point.cacheContentsSummary,
        hintText: point.cacheHint,
      ),
    );
  }
}
