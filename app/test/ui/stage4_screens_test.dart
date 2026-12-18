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
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/moderation_models.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_theme.dart';
import 'package:bananada/ui/core/widgets/auth_email_otp_sheet.dart';
import 'package:bananada/ui/core/widgets/navigator_chooser_sheet.dart';
import 'package:bananada/ui/features/auth/view_models/auth_view_model.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:bananada/ui/features/point_detail/widgets/add_checkin_sheet.dart';
import 'package:bananada/ui/features/point_detail/widgets/add_measurement_sheet.dart';
import 'package:bananada/ui/features/point_detail/widgets/add_tea_review_sheet.dart';
import 'package:bananada/ui/features/point_edit/views/edit_point_screen.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

final Uint8List _transparentTileBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _MemoryTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(_transparentTileBytes);
  }
}

class _FakeMapRepo implements MapRepository {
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

class _FakeAuthService implements AuthService {
  _FakeAuthService({this.signedIn = false});

  bool signedIn;
  String? email = 'tea@bananada.ru';
  String displayName = 'Чайный Путник';
  final StreamController<String?> _controller =
      StreamController<String?>.broadcast();

  @override
  bool get isAvailable => true;

  @override
  String? get currentUserId => signedIn ? 'user-1' : null;

  @override
  String? get currentUserEmail => signedIn ? email : null;

  @override
  String? get currentAccessToken => signedIn ? 'test-jwt-token' : null;

  @override
  Stream<String?> get onUserIdChanged => _controller.stream;

  @override
  Future<void> sendEmailOtp(String nextEmail) async {
    email = nextEmail;
  }

  @override
  Future<UserProfile?> verifyEmailOtp({
    required String email,
    required String code,
  }) async {
    signedIn = true;
    this.email = email;
    _controller.add('user-1');
    return fetchCurrentProfile();
  }

  @override
  Future<UserProfile?> signInWithPassword({
    required String email,
    required String password,
  }) async {
    signedIn = true;
    this.email = email;
    _controller.add('user-1');
    return fetchCurrentProfile();
  }

  @override
  Future<UserProfile?> signUpWithPassword({
    required String email,
    required String password,
    String? displayName,
  }) async {
    signedIn = true;
    this.email = email;
    if (displayName != null && displayName.trim().isNotEmpty) {
      this.displayName = displayName.trim();
    }
    _controller.add('user-1');
    return fetchCurrentProfile();
  }

  @override
  Future<UserProfile?> fetchCurrentProfile() async {
    if (!signedIn) return null;
    return UserProfile(
      id: 'user-1',
      displayName: displayName,
      trustLevel: TrustLevel.trusted,
      email: email,
    );
  }

  @override
  Future<UserProfile> updateDisplayName(String nextName) async {
    displayName = nextName.trim();
    return (await fetchCurrentProfile())!;
  }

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
  }) async {
    signedIn = true;
    _controller.add('user-1');
    return TelegramAuthPollResult(
      status: TelegramAuthPollStatus.verified,
      profile: await fetchCurrentProfile(),
    );
  }

  @override
  Future<void> deleteAccount() async => signOut();

  @override
  Future<void> signOut() async {
    signedIn = false;
    _controller.add(null);
  }
}

class _FakeLocationService implements LocationService {
  @override
  Future<LocationResult> getCurrentPosition() async {
    return const LocationResult.success(
      coordinates: LatLng(55.8100, 37.5100),
      accuracyMeters: 6.0,
    );
  }
}

class _FakePhotoService implements PhotoUploadService {
  @override
  Future<UploadedPhoto?> pickAndUpload({
    required ImageSource source,
    required String? accessToken,
    String purpose = 'point',
  }) async {
    return UploadedPhoto(
      bucket: 'point-photos',
      fullPath: 'user-1/test_full.webp',
      thumbPath: 'user-1/test_thumb.webp',
      localPreviewBytes: _transparentTileBytes,
    );
  }

  @override
  Future<PhotoBatchUploadResult> pickMultipleFromGalleryAndUpload({
    required int maxCount,
    required String? accessToken,
    String purpose = 'point',
    void Function(int current, int total)? onProgress,
  }) async {
    final count = maxCount >= 2 ? 2 : 1;
    final uploaded = <UploadedPhoto>[];
    for (var i = 0; i < count; i++) {
      onProgress?.call(i + 1, count);
      uploaded.add(
        UploadedPhoto(
          bucket: 'point-photos',
          fullPath: 'user-1/batch_${i + 1}_full.webp',
          thumbPath: 'user-1/batch_${i + 1}_thumb.webp',
          localPreviewBytes: _transparentTileBytes,
        ),
      );
    }
    return PhotoBatchUploadResult(uploaded: uploaded);
  }
}

class _FakePointRepo implements PointRepository {
  CreatePointRequest? lastCreated;
  UpdatePointRequest? lastUpdated;
  String? lastCoverPhotoId;
  final List<MapPoint> privatePoints = <MapPoint>[
    MapPoint(
      id: 'priv-1',
      category: PointCategory.spot,
      title: 'Моя тайная поляна у ручья',
      lat: 55.80123,
      lng: 37.45678,
      updatedAt: DateTime.utc(2026, 12, 18),
      visibility: 'private',
      heatLevel: HeatLevel.thermosOnly,
      silenceLevel: SilenceLevel.secluded,
    ),
  ];

  @override
  Future<PointDetail?> fetchPointDetail(
    String pointId, {
    MapPoint? fallbackPoint,
  }) async {
    final point = fallbackPoint ??
        DemoSeedPoints.moscowPreview
            .where((p) => p.id == pointId)
            .firstOrNull ??
        privatePoints.first;

    if (point.category == PointCategory.spring) {
      return PointDetail(
        point: point,
        authorName: 'Александр',
        authorTrust: TrustLevel.keeper,
        isMine: true,
        springDetails: SpringDetails(
          pointId: point.id,
          sesStatus: SesStatus.officialPotable,
          latestPpm: 64,
          latestPh: 7.1,
          latestMeasuredAt: DateTime.utc(2026, 12, 18),
        ),
        measurements: <SpringMeasurement>[
          SpringMeasurement(
            id: 'm-1',
            pointId: point.id,
            createdAt: DateTime.utc(2026, 12, 18),
            authorName: 'Александр',
            authorTrust: TrustLevel.keeper,
            isMine: true,
            ppm: 64,
            ph: 7.1,
            tasteTags: const <String>['Мягкая', 'Сладковатая'],
            notes: 'Чистая вода, вкусный настой.',
          ),
        ],
        teaReviews: <SpringTeaReview>[
          SpringTeaReview(
            id: 'r-1',
            pointId: point.id,
            teaCategory: TeaCategory.lightOolong,
            teaName: 'Те Гуань Инь',
            rating: TeaRating.excellent,
            notes: 'Очень яркий аромат',
            createdAt: DateTime.utc(2026, 12, 17),
            authorName: 'Мария',
            authorTrust: TrustLevel.trusted,
          ),
        ],
      );
    }

    return PointDetail(
      point: point,
      authorName: 'Александр',
      authorTrust: TrustLevel.keeper,
      isMine: true,
      spotDetails: SpotDetails(
        pointId: point.id,
        locationKind: SpotLocationKind.forest,
        heatLevel: HeatLevel.burnerFriendly,
        silenceLevel: SilenceLevel.secluded,
        hasBench: true,
        hasWaterNearby: true,
      ),
      checkins: <SpotCheckin>[
        SpotCheckin(
          id: 'chk-1',
          pointId: point.id,
          checkedDate: '2026-12-16',
          authorName: 'Александр',
          authorTrust: TrustLevel.keeper,
          isMine: true,
          teaName: 'Шу пуэр 2018',
          notes: 'Снежно и спокойно.',
        ),
      ],
      comments: <PointComment>[
        PointComment(
          id: 'c-1',
          pointId: point.id,
          body: 'Подход удобный даже зимой.',
          createdAt: DateTime.utc(2026, 12, 16),
          authorName: 'Илья',
          authorTrust: TrustLevel.trusted,
        ),
      ],
    );
  }

  @override
  Future<List<NearbyDuplicate>> checkNearbyDuplicate({
    required double lng,
    required double lat,
    required PointCategory category,
  }) async {
    return const <NearbyDuplicate>[
      NearbyDuplicate(
        id: 'dup-1',
        title: 'Существующая поляна',
        category: PointCategory.spot,
        distanceMeters: 14.0,
      ),
    ];
  }

  @override
  Future<String> createSpotOrSpring(CreatePointRequest request) async {
    lastCreated = request;
    return 'created-spot-id';
  }

  @override
  Future<void> updateSpotOrSpring(UpdatePointRequest request) async {
    lastUpdated = request;
  }

  @override
  Future<void> setCoverPointPhoto({
    required String pointId,
    required String coverPhotoId,
    required List<PointPhoto> editablePhotos,
  }) async {
    lastCoverPhotoId = coverPhotoId;
  }

  @override
  Future<SpotCheckin> createSpotCheckin({
    required String pointId,
    required String clientUuid,
    String? teaName,
    String? notes,
    UploadedPhoto? photo,
    DateTime? checkedDate,
  }) async {
    return SpotCheckin(
      id: 'chk-new',
      pointId: pointId,
      checkedDate: '2026-12-18',
      authorName: 'Чайный Путник',
      teaName: teaName,
      notes: notes,
      isMine: true,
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
  }) async {
    return const MeasurementSubmissionResult(id: 'm-new', isOutlier: false);
  }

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
  Future<void> softDeleteOwnRecord({required String table, required String id}) async {}

  @override
  Future<List<MapPoint>> fetchMyPrivatePoints() async => privatePoints;

  @override
  Future<CreateTeaCacheResult> createTeaCache(CreateTeaCacheRequest request) async {
    return CreateTeaCacheResult(
      pointId: 'created-cache-id',
      displayLat: request.exactLat,
      displayLng: request.exactLng,
      radiusMeters: request.radiusMeters,
      cacheStatus: CacheStatus.pendingModeration,
    );
  }

  @override
  Future<String> addCacheFind({
    required String cacheId,
    required CacheFindAction actionType,
    required String clientUuid,
    String? note,
    UploadedPhoto? photo,
  }) async =>
      'find-1';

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
      approve ? CacheStatus.active : CacheStatus.rejected;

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
  Future<TelegramLinkStatus?> fetchTelegramLinkStatus() async =>
      const TelegramLinkStatus(isLinked: false);

  @override
  Future<void> updateTelegramNotificationPrefs({
    bool? notifyNewCache,
    bool? notifyCacheFound,
    bool? notifySpringUpdate,
    bool? notifyReplies,
  }) async {}

  @override
  Future<TelegramLinkToken> createTelegramLinkToken() async => TelegramLinkToken(
        code: 'lnk_0123456789abcdef0123456789abcdef',
        deepLink: 'https://t.me/bananada_bot?start=lnk_0123456789abcdef0123456789abcdef',
        expiresAt: DateTime.utc(2026, 12, 18, 13, 0),
      );

  @override
  Future<void> unlinkTelegram() async {}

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
  testWidgets(
    'Stage 4: CreatePointScreen 2-step wizard creates a point & opens detail screen',
    (WidgetTester tester) async {
      final authService = _FakeAuthService(signedIn: true);
      final pointRepo = _FakePointRepo();

      await tester.pumpWidget(
        BananadaApp(
          mapRepository: _FakeMapRepo(),
          pointRepository: pointRepo,
          authService: authService,
          photoUploadService: _FakePhotoService(),
          locationService: _FakeLocationService(),
          tileProvider: _MemoryTileProvider(),
          useGoogleFonts: false,
          showWelcomeOnStart: false,
        ),
      );
      await tester.pumpAndSettle();

      // Tap FAB «Добавить точку»
      await tester.tap(find.byTooltip('Добавить точку'));
      await tester.pumpAndSettle();

      expect(find.text('Новая точка (1/2)'), findsOneWidget);
      expect(find.textContaining('Существующая поляна'), findsOneWidget);

      // Go to Step 2
      await tester.tap(find.text('Далее: название и фото'));
      await tester.pumpAndSettle();
      expect(find.text('Детали точки (2/2)'), findsOneWidget);

      // Fill title & publish
      await tester.enterText(find.byType(TextField).first, 'Тихая сосна над рекой');
      await tester.tap(find.text('Опубликовать'));
      await tester.pumpAndSettle();

      expect(pointRepo.lastCreated, isNotNull);
      expect(pointRepo.lastCreated!.title, 'Тихая сосна над рекой');
      // Navigated to full detail screen
      expect(find.text('Тихая сосна над рекой'), findsOneWidget);
      expect(find.text('Чаепития здесь (1)'), findsOneWidget);
    },
  );

  testWidgets(
    'Stage 4: Spring detail screen renders Water Passport, sanitary disclaimer & NavigatorChooserSheet',
    (WidgetTester tester) async {
      final pointRepo = _FakePointRepo();

      await tester.pumpWidget(
        BananadaApp(
          mapRepository: _FakeMapRepo(),
          pointRepository: pointRepo,
          authService: _FakeAuthService(signedIn: true),
          photoUploadService: _FakePhotoService(),
          locationService: _FakeLocationService(),
          tileProvider: _MemoryTileProvider(),
          useGoogleFonts: false,
          showWelcomeOnStart: false,
        ),
      );
      await tester.pumpAndSettle();

      // Open spring preview from City Feed then tap «Подробнее»
      await tester.tap(find.text('Лента'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Родник Лебедь в Покровском-Стрешневе'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Подробнее'));
      await tester.pumpAndSettle();

      expect(find.text('Родник Лебедь в Покровском-Стрешневе'), findsOneWidget);
      expect(find.text('64'), findsOneWidget);
      expect(find.text('7.1'), findsOneWidget);
      expect(find.textContaining('Санитарная памятка'), findsOneWidget);

      // Scroll to verify 9 tea categories card
      final listScrollable = find.descendant(
        of: find.byType(ListView).first,
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('Габа и хэйча'),
        220,
        scrollable: listScrollable,
      );
      expect(find.text('Шу пуэр'), findsOneWidget);
      expect(find.text('Габа и хэйча'), findsOneWidget);
    },
  );

  testWidgets(
    'Stage 4: NavigatorChooserSheet & AuthEmailOtpSheet render cleanly and pass a11y guidelines',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authService = _FakeAuthService(signedIn: false);
      final authVm = AuthViewModel(authService: authService);
      addTearDown(authVm.dispose);

      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(useGoogleFonts: false),
            home: Scaffold(
              body: Builder(
                builder: (context) => Column(
                  children: <Widget>[
                    FilledButton(
                      onPressed: () => NavigatorChooserSheet.show(
                        context,
                        title: 'Родник Лебедь',
                        lat: 55.8264,
                        lng: 37.4541,
                      ),
                      child: const Text('OpenNav'),
                    ),
                    FilledButton(
                      onPressed: () => AuthEmailOtpSheet.show(
                        context,
                        authViewModel: authVm,
                        reasonText: 'Войдите, чтобы сохранять точки.',
                      ),
                      child: const Text('OpenAuth'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OpenNav'));
        await tester.pumpAndSettle();
        expect(find.text('Яндекс Карты'), findsOneWidget);
        expect(find.text('2ГИС'), findsOneWidget);
        expect(find.text('Google Карты'), findsOneWidget);
        expect(find.text('Системный навигатор'), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        await tester.tap(find.byTooltip('Закрыть выбор навигатора'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('OpenAuth'));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        // Test Magic Link tab first
        await tester.tap(find.text('Ссылка на почту'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'sasha@example.com');
        await tester.tap(find.text('Отправить ссылку для входа'));
        await tester.pumpAndSettle();
        expect(find.text('Откройте письмо'), findsOneWidget);

        // Switch back to instant Password tab & sign in
        await tester.tap(find.text('По паролю'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).at(0), 'sasha@example.com');
        await tester.enterText(find.byType(TextField).at(1), 'secret123');
        await tester.tap(find.text('Войти'));
        await tester.pumpAndSettle();
        expect(authVm.isSignedIn, isTrue);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'Stage 4: Offline «Личные» lists real private points & Profile shows signed-in trust badge',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        BananadaApp(
          mapRepository: _FakeMapRepo(),
          pointRepository: _FakePointRepo(),
          authService: _FakeAuthService(signedIn: true),
          photoUploadService: _FakePhotoService(),
          locationService: _FakeLocationService(),
          tileProvider: _MemoryTileProvider(),
          useGoogleFonts: false,
          showWelcomeOnStart: false,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Офлайн'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Личные'));
      await tester.pumpAndSettle();

      expect(find.text('Моя тайная поляна у ручья'), findsOneWidget);

      await tester.tap(find.text('Профиль'));
      await tester.pumpAndSettle();
      expect(find.text('Чайный Путник'), findsOneWidget);
      expect(find.text('Уровень: Проверенный'), findsOneWidget);
      expect(find.text('Выйти из аккаунта'), findsOneWidget);
    },
  );

  testWidgets(
    'Stage 4: CreatePointScreen, PointDetailScreen & input sheets pass 1.5x scale and a11y guidelines',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              textScaler: TextScaler.linear(1.5),
            ),
            child: BananadaApp(
              mapRepository: _FakeMapRepo(),
              pointRepository: _FakePointRepo(),
              authService: _FakeAuthService(signedIn: true),
              photoUploadService: _FakePhotoService(),
              locationService: _FakeLocationService(),
              tileProvider: _MemoryTileProvider(),
              useGoogleFonts: false,
              showWelcomeOnStart: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. CreatePointScreen Step 1 & Step 2 at 360dp @ 1.5x text scale
        await tester.tap(find.byTooltip('Добавить точку'));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        await tester.tap(find.text('Далее: название и фото'));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        // 2. Pop back, open spring detail & verify a11y + no overflow
        await tester.tap(find.byTooltip('Вернуться к карте'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Закрыть'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Лента'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Родник Лебедь в Покровском-Стрешневе'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Подробнее'));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        // 3. Verify AddMeasurementSheet, AddTeaReviewSheet, AddCheckinSheet
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              textScaler: TextScaler.linear(1.5),
            ),
            child: MaterialApp(
              theme: AppTheme.light(useGoogleFonts: false),
              home: Scaffold(
                body: Builder(
                  builder: (context) => Column(
                    children: <Widget>[
                      FilledButton(
                        onPressed: () => AddMeasurementSheet.show(context),
                        child: const Text('Meas'),
                      ),
                      FilledButton(
                        onPressed: () => AddTeaReviewSheet.show(context),
                        child: const Text('Tea'),
                      ),
                      FilledButton(
                        onPressed: () => AddCheckinSheet.show(
                          context,
                          photoUploadService: _FakePhotoService(),
                          accessToken: 'jwt',
                        ),
                        child: const Text('Chk'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Meas'));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await tester.tap(find.byTooltip('Закрыть'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Tea'));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await tester.tap(find.byTooltip('Закрыть'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Chk'));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'Stage 4.5: EditPointScreen updates title, visibility & passes 1.5x a11y guidelines',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final pointRepo = _FakePointRepo();
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              textScaler: TextScaler.linear(1.5),
            ),
            child: BananadaApp(
              mapRepository: _FakeMapRepo(),
              pointRepository: pointRepo,
              authService: _FakeAuthService(signedIn: true),
              photoUploadService: _FakePhotoService(),
              locationService: _FakeLocationService(),
              tileProvider: _MemoryTileProvider(),
              useGoogleFonts: false,
              showWelcomeOnStart: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open own private point from Offline -> «Личные» (non-demo point so Edit is shown)
        await tester.tap(find.text('Офлайн'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Личные'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Открыть'));
        await tester.pumpAndSettle();

        // Tap Edit button in AppBar
        await tester.tap(find.byTooltip('Редактировать точку'));
        await tester.pumpAndSettle();

        expect(find.text('Редактировать точку'), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        // Edit title and switch visibility from private -> public
        await tester.enterText(
          find.byType(TextField).first,
          'Обновлённая поляна у ручья',
        );
        await tester.tap(find.text('Публичная'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Сохранить изменения'));
        await tester.pumpAndSettle();

        expect(pointRepo.lastUpdated, isNotNull);
        expect(pointRepo.lastUpdated!.title, 'Обновлённая поляна у ручья');
        expect(pointRepo.lastUpdated!.visibility, 'public');
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'Stage 4.5: Spring EditPointScreen with photos preserves SemanticsAction.tap & 1.5x a11y',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final pointRepo = _FakePointRepo();
      final mapVm = MapViewModel(repository: _FakeMapRepo());
      final authVm = AuthViewModel(authService: _FakeAuthService(signedIn: true));
      addTearDown(mapVm.dispose);
      addTearDown(authVm.dispose);

      final springDetail = PointDetail(
        point: MapPoint(
          id: 'spring-own-1',
          category: PointCategory.spring,
          title: 'Божественный родник',
          lat: 55.81234,
          lng: 37.54321,
          updatedAt: DateTime.utc(2026, 12, 18),
        ),
        isMine: true,
        springDetails: const SpringDetails(
          pointId: 'spring-own-1',
          sesStatus: SesStatus.unknown,
        ),
        photos: <PointPhoto>[
          PointPhoto(
            id: 'photo-1',
            pointId: 'spring-own-1',
            thumbPath: 'u/p1_thumb.webp',
            fullPath: 'u/p1_full.webp',
            sortOrder: 0,
            createdAt: DateTime.utc(2026, 12, 18),
            isMine: true,
          ),
          PointPhoto(
            id: 'photo-2',
            pointId: 'spring-own-1',
            thumbPath: 'u/p2_thumb.webp',
            fullPath: 'u/p2_full.webp',
            sortOrder: 1,
            createdAt: DateTime.utc(2026, 12, 18),
            isMine: true,
          ),
        ],
      );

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
              home: EditPointScreen(
                initialDetail: springDetail,
                mapViewModel: mapVm,
                authViewModel: authVm,
                pointRepository: pointRepo,
                photoUploadService: _FakePhotoService(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Scroll photo manager & SES options into view and check tap action
        final verticalScroll = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.byTooltip('Сделать фото 2 обложкой'),
          200,
          scrollable: verticalScroll,
        );
        await tester.pumpAndSettle();

        final addPhotoNode = tester.getSemantics(
          find.bySemanticsLabel('Добавить фотографии к точке'),
        );
        expect(
          addPhotoNode.getSemanticsData().hasAction(SemanticsAction.tap),
          isTrue,
        );

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        // Tap «Сделать фото 2 обложкой» star button
        await tester.tap(find.byTooltip('Сделать фото 2 обложкой'));
        await tester.pumpAndSettle();
        expect(pointRepo.lastCoverPhotoId, 'photo-2');

        // Scroll to SES status radio cards & verify 1.5x layout + a11y
        await tester.scrollUntilVisible(
          find.text('Установлен знак запрета'),
          220,
          scrollable: verticalScroll,
        );
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );
}
