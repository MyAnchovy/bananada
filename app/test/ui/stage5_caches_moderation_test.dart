import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bananada/app.dart';
import 'package:bananada/data/repositories/map_repository.dart';
import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/auth_service.dart';
import 'package:bananada/data/services/demo_seed_points.dart';
import 'package:bananada/data/services/location_service.dart';
import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/data/services/supabase_point_service.dart';
import 'package:bananada/data/services/telegram_notify_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/moderation_models.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/features/cache_create/view_models/create_cache_view_model.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

final Uint8List _tileBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _MemTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(_tileBytes);
}

class _Stage5FakeMapRepo implements MapRepository {
  @override
  Future<MapFetchResult> loadViewportPoints({
    double minLng = 36.5,
    double minLat = 55.2,
    double maxLng = 38.5,
    double maxLat = 56.2,
    bool includeOsm = true,
  }) async {
    return MapFetchResult(
      points: DemoSeedPoints.moscowPreview,
      status: MapConnectionStatus.live,
    );
  }

  @override
  Future<bool> reportSuspiciousCache({
    required MapPoint cachePoint,
    String? details,
  }) async =>
      true;
}

class _Stage5FakeAuthService implements AuthService {
  _Stage5FakeAuthService({required this.trustLevel});

  final TrustLevel trustLevel;
  final StreamController<String?> _ctrl = StreamController<String?>.broadcast();

  @override
  bool get isAvailable => true;

  @override
  String? get currentUserId => 'user-admin';

  @override
  String? get currentUserEmail => 'admin@bananada.ru';

  @override
  String? get currentAccessToken => 'jwt-admin';

  @override
  Stream<String?> get onUserIdChanged => _ctrl.stream;

  @override
  Future<UserProfile?> fetchCurrentProfile() async => UserProfile(
        id: 'user-admin',
        displayName: 'Сладкий Банана',
        trustLevel: trustLevel,
        email: 'admin@bananada.ru',
      );

  @override
  Future<void> sendEmailOtp(String email) async {}

  @override
  Future<UserProfile?> verifyEmailOtp({
    required String email,
    required String code,
  }) =>
      fetchCurrentProfile();

  @override
  Future<UserProfile?> signInWithPassword({
    required String email,
    required String password,
  }) =>
      fetchCurrentProfile();

  @override
  Future<UserProfile?> signUpWithPassword({
    required String email,
    required String password,
    String? displayName,
  }) =>
      fetchCurrentProfile();

  @override
  Future<UserProfile> updateDisplayName(String displayName) async =>
      (await fetchCurrentProfile())!;

  @override
  Future<TelegramAuthChallenge> startTelegramAuth() async =>
      TelegramAuthChallenge(
        challengeCode: 'auth_0123456789abcdef0123456789abcdef',
        pollSecret: '0123456789abcdef0123456789abcdef0123456789abcdef',
        deepLink: 'https://t.me/bananada_bot?start=auth_0123456789abcdef0123456789abcdef',
        expiresAt: DateTime.utc(2026, 12, 18, 15, 0),
      );

  @override
  Future<TelegramAuthPollResult> pollTelegramAuth(
    TelegramAuthChallenge challenge,
  ) async =>
      const TelegramAuthPollResult(status: TelegramAuthPollStatus.pending);

  @override
  Future<TelegramAuthPollResult> verifyTelegramBackupCode({
    required TelegramAuthChallenge challenge,
    required String backupCode,
  }) async =>
      const TelegramAuthPollResult(status: TelegramAuthPollStatus.verified);

  @override
  Future<void> deleteAccount() async {}

  @override
  Future<void> signOut() async {}
}

class _Stage5FakePhotoService implements PhotoUploadService {
  String? lastPurpose;

  @override
  Future<UploadedPhoto?> pickAndUpload({
    required ImageSource source,
    required String? accessToken,
    String purpose = 'point',
  }) async {
    lastPurpose = purpose;
    return UploadedPhoto(
      bucket: purpose == 'cache_secret' ? 'cache-secrets-media' : 'point-photos',
      fullPath: 'user-admin/photo_${purpose}_full.webp',
      thumbPath: 'user-admin/photo_${purpose}_thumb.webp',
      localPreviewBytes: _tileBytes,
    );
  }

  @override
  Future<PhotoBatchUploadResult> pickMultipleFromGalleryAndUpload({
    required int maxCount,
    required String? accessToken,
    String purpose = 'point',
    void Function(int current, int total)? onProgress,
  }) async {
    lastPurpose = purpose;
    return PhotoBatchUploadResult(
      uploaded: <UploadedPhoto>[
        UploadedPhoto(
          bucket: 'point-photos',
          fullPath: 'user-admin/landmark_full.webp',
          thumbPath: 'user-admin/landmark_thumb.webp',
          localPreviewBytes: _tileBytes,
        ),
      ],
    );
  }
}

class _Stage5FakeLocationService implements LocationService {
  @override
  Future<LocationResult> getCurrentPosition() async =>
      const LocationResult.success(
        coordinates: LatLng(55.79, 37.55),
        accuracyMeters: 5.0,
      );
}

class _Stage5FakeTelegramNotify implements TelegramNotifyService {
  final List<String> events = <String>[];

  @override
  Future<void> notifyCachePending({
    required String pointId,
    required String? accessToken,
  }) async =>
      events.add('cache_pending:$pointId');

  @override
  Future<void> notifyEmergencyReport({
    required String cacheId,
    String? accessToken,
  }) async =>
      events.add('emergency_report:$cacheId');

  @override
  Future<void> notifyCacheFound({
    required String findId,
    required String? accessToken,
  }) async =>
      events.add('cache_found:$findId');

  @override
  Future<void> notifyCacheModerated({
    required String pointId,
    required String? accessToken,
  }) async =>
      events.add('cache_moderated:$pointId');

  @override
  Future<String?> fetchModeratorSecretPhotoUrl({
    required String pointId,
    required String? accessToken,
  }) async =>
      null;
}

class _Stage5FakePointRepo implements PointRepository {
  CreateTeaCacheRequest? lastCreatedCache;
  bool? lastModeratedApprove;
  String? lastReportAction;
  bool? last8ChaVerified;
  CacheFindAction? lastFindAction;

  final List<PendingCacheItem> pendingCaches = <PendingCacheItem>[
    PendingCacheItem(
      pointId: 'pending-cache-1',
      title: 'Сундучок у старой ели',
      visibility: 'public',
      cacheMode: CacheMode.exchange,
      cacheFormat: CacheFormat.radiusPhoto,
      cacheStatus: CacheStatus.pendingModeration,
      radiusMeters: 150,
      isSurprise: true,
      exactLat: 55.81234,
      exactLng: 37.54321,
      moderatorContentPhotoPath: 'user-1/secret.webp',
      authorId: 'author-1',
      authorName: 'Мария',
      authorTrust: TrustLevel.trusted,
      createdAt: DateTime.utc(2026, 12, 18),
    ),
  ];

  final List<OpenReportItem> openReports = <OpenReportItem>[
    OpenReportItem(
      id: 'rep-1',
      targetType: 'point',
      targetId: 'pending-cache-1',
      reason: 'emergency_suspicious_cache',
      details: 'Странный пакет без записки',
      isEmergencySuspicious: true,
      weight: 1.0,
      reporterName: 'Илья',
      createdAt: DateTime.utc(2026, 12, 18),
      pointId: 'pending-cache-1',
      pointTitle: 'Сундучок у старой ели',
      pointType: 'cache',
      targetAuthorId: 'author-1',
    ),
  ];

  @override
  Future<CreateTeaCacheResult> createTeaCache(
    CreateTeaCacheRequest request,
  ) async {
    lastCreatedCache = request;
    return CreateTeaCacheResult(
      pointId: 'new-cache-uuid',
      displayLat: request.exactLat + 0.0004,
      displayLng: request.exactLng + 0.0003,
      radiusMeters: request.radiusMeters,
      cacheStatus: CacheStatus.pendingModeration,
    );
  }

  @override
  Future<ModerationQueue> fetchModerationQueue() async => ModerationQueue(
        pendingCaches: List<PendingCacheItem>.of(pendingCaches),
        openReports: List<OpenReportItem>.of(openReports),
      );

  @override
  Future<CacheStatus> moderateTeaCache({
    required String cacheId,
    required bool approve,
  }) async {
    lastModeratedApprove = approve;
    pendingCaches.removeWhere((item) => item.pointId == cacheId);
    return approve ? CacheStatus.active : CacheStatus.rejected;
  }

  @override
  Future<void> resolveReport({
    required String reportId,
    required String action,
  }) async {
    lastReportAction = action;
    openReports.removeWhere((item) => item.id == reportId);
  }

  @override
  Future<EditorialStatus> toggle8ChaVerified({
    required String pointId,
    required bool verified,
  }) async {
    last8ChaVerified = verified;
    return verified ? EditorialStatus.verifiedBy8Cha : EditorialStatus.none;
  }

  @override
  Future<String> addCacheFind({
    required String cacheId,
    required CacheFindAction actionType,
    required String clientUuid,
    String? note,
    UploadedPhoto? photo,
  }) async {
    lastFindAction = actionType;
    return 'find-uuid-1';
  }

  @override
  Future<PointDetail?> fetchPointDetail(
    String pointId, {
    MapPoint? fallbackPoint,
  }) async {
    final point = fallbackPoint ??
        MapPoint(
          id: pointId,
          category: PointCategory.cache,
          title: 'Обменный тайник у сосны',
          lat: 55.81,
          lng: 37.54,
          updatedAt: DateTime.utc(2026, 12, 18),
          cacheStatus: CacheStatus.active,
          cacheMode: CacheMode.exchange,
          cacheFormat: CacheFormat.radiusPhoto,
          cacheRadiusMeters: 150,
          editorialStatus: last8ChaVerified == true
              ? EditorialStatus.verifiedBy8Cha
              : EditorialStatus.none,
        );
    return PointDetail(
      point: point,
      authorName: 'Мария',
      authorTrust: TrustLevel.trusted,
      teaCache: TeaCacheDetails(
        pointId: point.id,
        radiusMeters: 150,
        cacheMode: CacheMode.exchange,
        cacheFormat: CacheFormat.radiusPhoto,
        cacheStatus: CacheStatus.active,
        publicContentDesc: 'Шу пуэр 25 г и гайвань',
        hintText: 'Под корнем старой сосны',
        approvedByModerator: true,
      ),
      cacheFinds: <CacheFind>[
        CacheFind(
          id: 'f-1',
          cacheId: point.id,
          actionType: CacheFindAction.foundAndReplenished,
          createdAt: DateTime.utc(2026, 12, 17),
          finderName: 'Илья',
          note: 'Забрал шу, положил Те Гуань Инь!',
        ),
      ],
    );
  }

  @override
  Future<void> banUser({required String userId, String? reason}) async {}

  @override
  Future<List<MapPoint>> fetchMyCaches() async => const <MapPoint>[];

  @override
  Future<TelegramLinkStatus?> fetchTelegramLinkStatus() async =>
      const TelegramLinkStatus(isLinked: true);

  @override
  Future<void> updateTelegramNotificationPrefs({
    bool? notifyNewCache,
    bool? notifyCacheFound,
    bool? notifySpringUpdate,
    bool? notifyReplies,
  }) async {}

  @override
  Future<TelegramLinkToken> createTelegramLinkToken() async =>
      TelegramLinkToken(
        code: 'lnk_0123456789abcdef0123456789abcdef',
        deepLink: 'https://t.me/bananada_bot?start=lnk_0123456789abcdef0123456789abcdef',
        expiresAt: DateTime.utc(2026, 12, 18, 13, 0),
      );

  @override
  Future<void> unlinkTelegram() async {}

  @override
  Future<List<NearbyDuplicate>> checkNearbyDuplicate({
    required double lng,
    required double lat,
    required PointCategory category,
  }) async =>
      const <NearbyDuplicate>[];

  @override
  Future<String> createSpotOrSpring(CreatePointRequest request) =>
      throw UnimplementedError();

  @override
  Future<void> updateSpotOrSpring(UpdatePointRequest request) async {}

  @override
  Future<void> setCoverPointPhoto({
    required String pointId,
    required String coverPhotoId,
    required List<PointPhoto> editablePhotos,
  }) async {}

  @override
  Future<SpotCheckin> createSpotCheckin({
    required String pointId,
    required String clientUuid,
    String? teaName,
    String? notes,
    UploadedPhoto? photo,
    DateTime? checkedDate,
  }) =>
      throw UnimplementedError();

  @override
  Future<MeasurementSubmissionResult> addSpringMeasurement({
    required String pointId,
    required String clientUuid,
    int? ppm,
    double? ph,
    List<String> tasteTags = const <String>[],
    String? notes,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> addSpringTeaReview({
    required String pointId,
    required TeaCategory teaCategory,
    required TeaRating rating,
    required String clientUuid,
    String? teaName,
    String? notes,
  }) async {}

  @override
  Future<void> addPointPhoto({
    required String pointId,
    required UploadedPhoto photo,
    int sortOrder = 0,
  }) async {}

  @override
  Future<void> addComment({
    required String pointId,
    required String body,
    required String clientUuid,
  }) async {}

  @override
  Future<void> softDeleteOwnRecord({
    required String table,
    required String id,
  }) async {}

  @override
  Future<List<MapPoint>> fetchMyPrivatePoints() async => const <MapPoint>[];

  @override
  Future<void> confirmPoint(String pointId) async {}

  @override
  Future<void> unconfirmPoint(String pointId) async {}

  @override
  Future<void> reportPoint({
    required String pointId,
    required String reason,
    String? details,
  }) async {}

  @override
  Future<void> promoteUserTrust({
    required String targetUserId,
    required TrustLevel newLevel,
  }) async {}
}

void main() {
  group('CreateCacheViewModel', () {
    test('enforces surprise secret photo, format rules, safety checklist & notifies Telegram', () async {
      final repo = _Stage5FakePointRepo();
      final photoService = _Stage5FakePhotoService();
      final tg = _Stage5FakeTelegramNotify();
      final vm = CreateCacheViewModel(
        pointRepository: repo,
        photoUploadService: photoService,
        locationService: _Stage5FakeLocationService(),
        telegramNotifyService: tg,
        initialCoordinates: const LatLng(55.81, 37.54),
      );
      addTearDown(vm.dispose);

      // Surprise mode requires private moderator photo (purpose=cache_secret)
      vm.setTitle('Секретный сундучок у пруда');
      vm.setSurprise(true);
      expect(vm.validateDetailsStep(), contains('Сюрприз'));

      await vm.pickSecretPhoto(source: ImageSource.camera, accessToken: 'jwt');
      expect(photoService.lastPurpose, 'cache_secret');
      expect(vm.validateDetailsStep(), isNull);

      // Tea shelf requires venue name and forces radius = 0
      vm.setCacheFormat(CacheFormat.teaShelf);
      expect(vm.radiusMeters, 0);
      expect(vm.validateDetailsStep(), contains('чайной'));
      vm.setShelfVenueName('Чайная Басё');
      expect(vm.validateDetailsStep(), isNull);

      // Safety checklist blocks submit until all 3 checkboxes are checked
      expect(vm.validateAll(), contains('правил безопасности'));
      vm.setCheckRigidContainer(true);
      vm.setCheckLegalTeaOnly(true);
      vm.setCheckSafeZone(true);
      expect(vm.validateAll(), isNull);

      final result = await vm.submit(accessToken: 'jwt');
      expect(result, isNotNull);
      expect(result!.pointId, 'new-cache-uuid');
      expect(repo.lastCreatedCache!.isSurprise, isTrue);
      expect(repo.lastCreatedCache!.moderatorContentPhotoPath, isNotNull);
      expect(tg.events, contains('cache_pending:new-cache-uuid'));
    });
  });

  testWidgets(
    'Stage 5: Admin ModerationScreen approves cache, resolves report & passes 1.5x a11y',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _Stage5FakePointRepo();
      final tg = _Stage5FakeTelegramNotify();
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              textScaler: TextScaler.linear(1.5),
            ),
            child: BananadaApp(
              mapRepository: _Stage5FakeMapRepo(),
              pointRepository: repo,
              authService: _Stage5FakeAuthService(trustLevel: TrustLevel.admin),
              photoUploadService: _Stage5FakePhotoService(),
              locationService: _Stage5FakeLocationService(),
              telegramNotifyService: tg,
              tileProvider: _MemTileProvider(),
              useGoogleFonts: false,
              showWelcomeOnStart: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Profile -> see «Очередь модерации» & Telegram panel
        await tester.tap(find.text('Профиль'));
        await tester.pumpAndSettle();
        expect(find.text('Очередь модерации'), findsOneWidget);
        expect(find.textContaining('@bananada_bot'), findsOneWidget);

        // Open ModerationScreen
        await tester.tap(find.text('Очередь модерации'));
        await tester.pumpAndSettle();
        expect(find.text('Сундучок у старой ели'), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        // Approve pending cache
        final verticalScroll = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text('Одобрить'),
          200,
          scrollable: verticalScroll,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Одобрить'));
        await tester.pumpAndSettle();

        expect(repo.lastModeratedApprove, isTrue);
        expect(tg.events, contains('cache_moderated:pending-cache-1'));

        // Let the approval SnackBar dismiss before tapping bottom actions on tab 2.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Switch to Reports tab & dismiss report
        await tester.tap(find.text('Жалобы (1)'));
        await tester.pumpAndSettle();
        expect(find.text('Странный пакет без записки'), findsOneWidget);
        final reportsScroll = find.byType(Scrollable).last;
        await tester.scrollUntilVisible(
          find.text('Отклонить жалобу'),
          200,
          scrollable: reportsScroll,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Отклонить жалобу'));
        await tester.pumpAndSettle();
        expect(repo.lastReportAction, 'dismiss');
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'Stage 5: CreateCacheScreen 3-step flow works for admin and passes 1.5x a11y',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _Stage5FakePointRepo();
      final tg = _Stage5FakeTelegramNotify();
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              textScaler: TextScaler.linear(1.5),
            ),
            child: BananadaApp(
              mapRepository: _Stage5FakeMapRepo(),
              pointRepository: repo,
              authService: _Stage5FakeAuthService(trustLevel: TrustLevel.admin),
              photoUploadService: _Stage5FakePhotoService(),
              locationService: _Stage5FakeLocationService(),
              telegramNotifyService: tg,
              tileProvider: _MemTileProvider(),
              useGoogleFonts: false,
              showWelcomeOnStart: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap + FAB -> scroll below the embedded map to «Чайный тайник» card -> opens CreateCacheScreen
        await tester.tap(find.byTooltip('Добавить точку'));
        await tester.pumpAndSettle();
        for (var i = 0; i < 4 && find.text('Чайный тайник').evaluate().isEmpty; i++) {
          await tester.dragFrom(const Offset(180, 620), const Offset(0, -260));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.text('Чайный тайник'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Чайный тайник'));
        await tester.pumpAndSettle();

        expect(find.text('Новый тайник (1/3)'), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        // Step 2: title & contents
        await tester.tap(find.text('Далее: содержимое и фото'));
        await tester.pumpAndSettle();
        expect(find.text('Содержимое и фото (2/3)'), findsOneWidget);
        await tester.enterText(
          find.byType(TextField).at(0),
          'Чайный сундучок на просеке',
        );
        await tester.enterText(
          find.byType(TextField).at(1),
          'Шу пуэр 25 г в герметичном пакете',
        );

        // Step 3: safety checklist
        await tester.tap(find.text('Далее: правила'));
        await tester.pumpAndSettle();
        expect(find.text('Проверка безопасности (3/3)'), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        // Check all 3 mandatory checkboxes
        final checkboxes = find.byType(CheckboxListTile);
        expect(checkboxes, findsNWidgets(3));
        for (var i = 0; i < 3; i++) {
          await tester.ensureVisible(checkboxes.at(i));
          await tester.pumpAndSettle();
          await tester.tap(checkboxes.at(i));
          await tester.pumpAndSettle();
        }

        await tester.tap(find.text('Отправить на модерацию'));
        await tester.pumpAndSettle();

        expect(repo.lastCreatedCache, isNotNull);
        expect(repo.lastCreatedCache!.title, 'Чайный сундучок на просеке');
        expect(tg.events, contains('cache_pending:new-cache-uuid'));
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );
}
