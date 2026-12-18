import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bananada/app.dart';
import 'package:bananada/data/repositories/map_repository.dart';
import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/app_update_service.dart';
import 'package:bananada/data/services/auth_service.dart';
import 'package:bananada/data/services/demo_seed_points.dart';
import 'package:bananada/data/services/hybrid_search_service.dart';
import 'package:bananada/data/services/location_service.dart';
import 'package:bananada/data/services/offline_store.dart';
import 'package:bananada/data/services/offline_tile_service.dart';
import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/data/services/supabase_point_service.dart';
import 'package:bananada/domain/models/app_remote_config.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/moderation_models.dart';
import 'package:bananada/domain/models/offline_models.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_theme.dart';
import 'package:bananada/ui/core/widgets/telegram_auth_sheet.dart';
import 'package:bananada/ui/features/auth/view_models/auth_view_model.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:bananada/ui/features/offline/views/offline_compass_screen.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

final Uint8List _tile1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _MemTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(_tile1x1);
}

class _Stage6FakeMapRepo implements MapRepository {
  _Stage6FakeMapRepo({this.config = AppRemoteConfig.defaults});

  final AppRemoteConfig config;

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
      remoteConfig: config,
    );
  }

  @override
  Future<bool> reportSuspiciousCache({
    required MapPoint cachePoint,
    String? details,
  }) async =>
      true;
}

class _Stage6FakeSearchService implements HybridSearchService {
  @override
  Future<HybridSearchResults> search({
    required String query,
    LatLng? proximity,
    List<MapPoint> localFallbackPoints = const <MapPoint>[],
  }) async {
    return HybridSearchResults(
      query: query,
      points: <MapPoint>[
        MapPoint(
          id: 'sochi-spring-1',
          category: PointCategory.spring,
          title: 'Родник в Красной Поляне',
          lat: 43.6810,
          lng: 40.2050,
          updatedAt: DateTime.utc(2026, 12, 18),
          latestPpm: 48,
        ),
      ],
      places: const <PlaceSearchResult>[
        PlaceSearchResult(
          title: 'Сочи',
          subtitle: 'Краснодарский край, Россия',
          coordinates: LatLng(43.5855, 39.7231),
          suggestedZoom: 11.2,
        ),
      ],
    );
  }
}

class _Stage6FakeAuthService implements AuthService {
  bool signedIn = false;
  String? lastBackupCode;
  final StreamController<String?> _ctrl = StreamController<String?>.broadcast();

  @override
  bool get isAvailable => true;

  @override
  String? get currentUserId => signedIn ? 'tg-user-1' : null;

  @override
  String? get currentUserEmail =>
      signedIn ? 'tg_123456@telegram.bananada.app' : null;

  @override
  String? get currentAccessToken => signedIn ? 'jwt-tg-1' : null;

  @override
  Stream<String?> get onUserIdChanged => _ctrl.stream;

  @override
  Future<TelegramAuthChallenge> startTelegramAuth() async =>
      TelegramAuthChallenge(
        challengeCode: 'auth_0123456789abcdef0123456789abcdef',
        pollSecret: '0123456789abcdef0123456789abcdef0123456789abcdef',
        deepLink:
            'https://t.me/bananada_bot?start=auth_0123456789abcdef0123456789abcdef',
        expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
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
  }) async {
    lastBackupCode = backupCode;
    if (backupCode != '654321') {
      return const TelegramAuthPollResult(
        status: TelegramAuthPollStatus.wrongCode,
        attemptsLeft: 4,
      );
    }
    signedIn = true;
    _ctrl.add('tg-user-1');
    return TelegramAuthPollResult(
      status: TelegramAuthPollStatus.verified,
      profile: await fetchCurrentProfile(),
      isNewUser: true,
    );
  }

  @override
  Future<void> deleteAccount() async {
    signedIn = false;
    _ctrl.add(null);
  }

  @override
  Future<UserProfile?> fetchCurrentProfile() async => signedIn
      ? const UserProfile(
          id: 'tg-user-1',
          displayName: 'Чайный Путник',
          trustLevel: TrustLevel.trusted,
          email: 'tg_123456@telegram.bananada.app',
        )
      : null;

  @override
  Future<void> sendEmailOtp(String email) async {}

  @override
  Future<UserProfile?> verifyEmailOtp({
    required String email,
    required String code,
  }) async =>
      null;

  @override
  Future<UserProfile?> signInWithPassword({
    required String email,
    required String password,
  }) async =>
      null;

  @override
  Future<UserProfile?> signUpWithPassword({
    required String email,
    required String password,
    String? displayName,
  }) async =>
      null;

  @override
  Future<UserProfile> updateDisplayName(String displayName) async =>
      (await fetchCurrentProfile())!;

  @override
  Future<void> signOut() async {
    signedIn = false;
    _ctrl.add(null);
  }
}

class _Stage6FakePhotoService implements PhotoUploadService {
  @override
  Future<UploadedPhoto?> pickAndUpload({
    required ImageSource source,
    required String? accessToken,
    String purpose = 'point',
  }) async =>
      null;

  @override
  Future<PhotoBatchUploadResult> pickMultipleFromGalleryAndUpload({
    required int maxCount,
    required String? accessToken,
    String purpose = 'point',
    void Function(int current, int total)? onProgress,
  }) async =>
      const PhotoBatchUploadResult(uploaded: <UploadedPhoto>[]);
}

class _Stage6FakeLocationService implements LocationService {
  @override
  Future<LocationResult> getCurrentPosition() async =>
      const LocationResult.success(
        coordinates: LatLng(55.7900, 37.5000),
        accuracyMeters: 6.0,
      );
}

class _Stage6FakePointRepo implements PointRepository {
  final List<String> replayedClientUuids = <String>[];
  String? confirmedPointId;
  String? reportedPointId;

  @override
  Future<void> addComment({
    required String pointId,
    required String body,
    required String clientUuid,
  }) async {
    replayedClientUuids.add(clientUuid);
  }

  @override
  Future<MeasurementSubmissionResult> addSpringMeasurement({
    required String pointId,
    required String clientUuid,
    int? ppm,
    double? ph,
    List<String> tasteTags = const <String>[],
    String? notes,
  }) async {
    replayedClientUuids.add(clientUuid);
    return const MeasurementSubmissionResult(id: 'm-1', isOutlier: false);
  }

  @override
  Future<void> confirmPoint(String pointId) async {
    confirmedPointId = pointId;
  }

  @override
  Future<void> unconfirmPoint(String pointId) async {
    confirmedPointId = null;
  }

  @override
  Future<void> reportPoint({
    required String pointId,
    required String reason,
    String? details,
  }) async {
    reportedPointId = pointId;
  }

  @override
  Future<void> promoteUserTrust({
    required String targetUserId,
    required TrustLevel newLevel,
  }) async {}

  @override
  Future<PointDetail?> fetchPointDetail(
    String pointId, {
    MapPoint? fallbackPoint,
  }) async =>
      fallbackPoint != null ? PointDetail(point: fallbackPoint) : null;

  @override
  Future<List<NearbyDuplicate>> checkNearbyDuplicate({
    required double lng,
    required double lat,
    required PointCategory category,
  }) async =>
      const <NearbyDuplicate>[];

  @override
  Future<String> createSpotOrSpring(CreatePointRequest request) async => 'p-1';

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
  }) async {
    replayedClientUuids.add(clientUuid);
    return SpotCheckin(
      id: 'chk-1',
      pointId: pointId,
      checkedDate: '2026-12-18',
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
  }) async {
    replayedClientUuids.add(clientUuid);
  }

  @override
  Future<void> addPointPhoto({
    required String pointId,
    required UploadedPhoto photo,
    int sortOrder = 0,
  }) async {}

  @override
  Future<void> softDeleteOwnRecord({
    required String table,
    required String id,
  }) async {}

  @override
  Future<List<MapPoint>> fetchMyPrivatePoints() async => const <MapPoint>[];

  @override
  Future<CreateTeaCacheResult> createTeaCache(CreateTeaCacheRequest request) =>
      throw UnimplementedError();

  @override
  Future<String> addCacheFind({
    required String cacheId,
    required CacheFindAction actionType,
    required String clientUuid,
    String? note,
    UploadedPhoto? photo,
  }) async {
    replayedClientUuids.add(clientUuid);
    return 'f-1';
  }

  @override
  Future<EditorialStatus> toggle8ChaVerified({
    required String pointId,
    required bool verified,
  }) async =>
      verified ? EditorialStatus.verifiedBy8Cha : EditorialStatus.none;

  @override
  Future<ModerationQueue> fetchModerationQueue() async =>
      const ModerationQueue();

  @override
  Future<CacheStatus> moderateTeaCache({
    required String cacheId,
    required bool approve,
  }) async =>
      CacheStatus.active;

  @override
  Future<void> resolveReport({
    required String reportId,
    required String action,
  }) async {}

  @override
  Future<void> banUser({required String userId, String? reason}) async {}

  @override
  Future<List<MapPoint>> fetchMyCaches() async => const <MapPoint>[];

  @override
  Future<TelegramLinkStatus?> fetchTelegramLinkStatus() async => null;

  @override
  Future<void> updateTelegramNotificationPrefs({
    bool? notifyNewCache,
    bool? notifyCacheFound,
    bool? notifySpringUpdate,
    bool? notifyReplies,
  }) async {}

  @override
  Future<TelegramLinkToken> createTelegramLinkToken() =>
      throw UnimplementedError();

  @override
  Future<void> unlinkTelegram() async {}
}

void main() {
  group('Stage 6 pure utilities', () {
    test('OfflineTileService computes valid 2x2 km micro-map tile pack', () {
      final tiles = OfflineTileService.computeMicroMapTiles(
        const LatLng(55.8156, 37.4792),
      );
      expect(tiles.length, greaterThanOrEqualTo(12));
      expect(tiles.length, lessThanOrEqualTo(OfflineTileService.maxTilesPerPack));
      expect(tiles.any((t) => t.z == 13), isTrue);
      expect(tiles.any((t) => t.z == 14), isTrue);
      expect(tiles.any((t) => t.z == 15), isTrue);
    });

    test('OfflineFirstTileProvider delegates to NetworkTileProvider cancel-loading API', () {
      final provider = OfflineFirstTileProvider(
        tileService: OfflineTileService(),
      );
      expect(provider.supportsCancelLoading, isTrue);
      final layer = TileLayer(
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      );
      final img = provider.getImageWithCancelLoadingSupport(
        const TileCoordinates(0, 0, 1),
        layer,
        Completer<void>().future,
      );
      expect(img, isA<ImageProvider>());
      final fallbackImg = provider.getImage(
        const TileCoordinates(0, 0, 1),
        layer,
      );
      expect(fallbackImg, isA<ImageProvider>());
      provider.dispose();
    });

    test('CompassNavigationMath computes distance, bearing, and Russian labels', () {
      const moscow = LatLng(55.7558, 37.6173);
      const northTarget = LatLng(55.7648, 37.6173); // ~1 km straight north
      final dist = CompassNavigationMath.distanceMeters(moscow, northTarget);
      final bearing = CompassNavigationMath.bearingDegrees(moscow, northTarget);

      expect(dist, inInclusiveRange(980, 1020));
      expect(bearing, closeTo(0, 1.5));
      expect(CompassNavigationMath.cardinalRu(bearing), 'С');
      expect(CompassNavigationMath.cardinalFullRu(bearing), 'север');
      expect(CompassNavigationMath.cardinalFullRu(45), 'северо-восток');
      expect(CompassNavigationMath.formatDistanceRu(420), '420 м');
      expect(CompassNavigationMath.formatDistanceRu(1400), '1.4 км');
      expect(CompassNavigationMath.formatDistanceRu(1460), '1.5 км');
    });

    test('AppUpdateService compares semver accurately for optional and required updates', () {
      const cfg = AppRemoteConfig(
        minAppVersion: '1.1.0',
        latestAppVersion: '1.2.0',
        updateUrl: 'https://t.me/eighthbowltea',
      );
      expect(
        AppUpdateService.evaluate(installedVersion: '1.0.0', config: cfg)
            .availability,
        UpdateAvailability.requiredUpdate,
      );
      expect(
        AppUpdateService.evaluate(installedVersion: '1.1.5', config: cfg)
            .availability,
        UpdateAvailability.optionalUpdate,
      );
      expect(
        AppUpdateService.evaluate(installedVersion: '1.2.0', config: cfg)
            .availability,
        UpdateAvailability.upToDate,
      );
    });

    test('MapPoint.toCacheJson round-trips cleanly via MapPoint.fromRpcJson', () {
      final sample = DemoSeedPoints.moscowPreview.first;
      final restored = MapPoint.fromRpcJson(sample.toCacheJson());
      expect(restored.id, sample.id);
      expect(restored.title, sample.title);
      expect(restored.lat, closeTo(sample.lat, 1e-6));
      expect(restored.lng, closeTo(sample.lng, 1e-6));
      expect(restored.editorialStatus, sample.editorialStatus);
    });

    test('MapViewModel queues and replays Outbox drafts via client_uuid', () async {
      final store = InMemoryOfflineStore();
      final repo = _Stage6FakePointRepo();
      final vm = MapViewModel(
        repository: _Stage6FakeMapRepo(),
        offlineStore: store,
      );
      addTearDown(vm.dispose);

      await vm.queueOutboxDraft(
        OutboxDraft(
          clientUuid: 'uuid-draft-1',
          pointId: 'spring-1',
          pointTitle: 'Лесной родник',
          draftType: OutboxDraftType.measurement,
          payload: const <String, dynamic>{'ppm': 68, 'ph': 7.1},
          createdAt: DateTime.utc(2026, 12, 18),
        ),
      );
      expect(vm.outboxDrafts.length, 1);

      final result = await vm.syncOutbox(repo);
      expect(result.synced, 1);
      expect(result.failed, 0);
      expect(repo.replayedClientUuids, contains('uuid-draft-1'));
      expect(vm.outboxDrafts, isEmpty);
    });
  });

  testWidgets(
    'Stage 6: OfflineCompassScreen renders rotating compass & 2x2 km map at 1.5x a11y',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final vm = MapViewModel(repository: _Stage6FakeMapRepo());
      addTearDown(vm.dispose);
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              textScaler: TextScaler.linear(1.5),
            ),
            child: MaterialApp(
              theme: AppTheme.light(useGoogleFonts: false),
              home: OfflineCompassScreen(
                point: DemoSeedPoints.moscowPreview.first,
                mapViewModel: vm,
                tileProvider: _MemTileProvider(),
                enableSensors: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('2×2'), findsAtLeastNWidgets(1));
        await tester.scrollUntilVisible(
          find.text('Открыть сохранённую карточку'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Открыть сохранённую карточку'), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'Stage 6: TelegramAuthSheet verifies 6-digit backup code and passes 1.5x a11y',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authService = _Stage6FakeAuthService();
      final authVm = AuthViewModel(authService: authService);
      addTearDown(authVm.dispose);
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              textScaler: TextScaler.linear(1.5),
            ),
            child: MaterialApp(
              theme: AppTheme.light(useGoogleFonts: false),
              home: Scaffold(
                body: TelegramAuthSheet(authViewModel: authVm),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Вход через Telegram'), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        // Start challenge -> backup code field appears & passes 1.5x a11y
        await tester.tap(find.text('Открыть @bananada_bot'));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        await tester.enterText(find.byType(TextField), '654321');
        await tester.ensureVisible(find.text('Войти по резервному коду'));
        await tester.tap(find.text('Войти по резервному коду'));
        await tester.pumpAndSettle();

        expect(authService.lastBackupCode, '654321');
        expect(authVm.isSignedIn, isTrue);
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'Stage 6: Map hybrid search dropdown & Update banner pass 360dp 1.5x a11y',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final mapRepo = _Stage6FakeMapRepo(
        config: const AppRemoteConfig(
          minAppVersion: '1.0.0',
          latestAppVersion: '1.2.0',
          updateUrl: 'https://t.me/eighthbowltea',
        ),
      );
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              textScaler: TextScaler.linear(1.5),
            ),
            child: BananadaApp(
              mapRepository: mapRepo,
              pointRepository: _Stage6FakePointRepo(),
              authService: _Stage6FakeAuthService(),
              photoUploadService: _Stage6FakePhotoService(),
              locationService: _Stage6FakeLocationService(),
              hybridSearchService: _Stage6FakeSearchService(),
              tileProvider: _MemTileProvider(),
              useGoogleFonts: false,
              showWelcomeOnStart: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // In-App Update banner appears cleanly at 360dp @ 1.5x
        expect(find.text('Вышла v1.2.0'), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        // Type into search bar -> hybrid dropdown displays both DB spring & city
        await tester.enterText(find.byType(TextField).first, 'Сочи');
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();

        expect(find.text('Родник в Красной Поляне'), findsOneWidget);
        expect(find.text('Сочи'), findsAtLeastNWidgets(1));
        expect(find.text('Города и регионы'), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );
}
