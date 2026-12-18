import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/location_service.dart';
import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/data/services/supabase_point_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/moderation_models.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/features/point_create/view_models/create_point_view_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

class _FakePointRepository implements PointRepository {
  CreatePointRequest? lastCreateRequest;
  List<NearbyDuplicate> duplicatesToReturn = const <NearbyDuplicate>[];
  String createdIdToReturn = 'new-point-uuid';

  @override
  Future<List<NearbyDuplicate>> checkNearbyDuplicate({
    required double lng,
    required double lat,
    required PointCategory category,
  }) async {
    return duplicatesToReturn;
  }

  @override
  Future<String> createSpotOrSpring(CreatePointRequest request) async {
    lastCreateRequest = request;
    return createdIdToReturn;
  }

  @override
  Future<void> updateSpotOrSpring(UpdatePointRequest request) async {}

  @override
  Future<void> setCoverPointPhoto({
    required String pointId,
    required String coverPhotoId,
    required List<PointPhoto> editablePhotos,
  }) async {}

  @override
  Future<PointDetail?> fetchPointDetail(String pointId, {MapPoint? fallbackPoint}) async =>
      null;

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
  }) =>
      throw UnimplementedError();

  @override
  Future<void> addPointPhoto({
    required String pointId,
    required UploadedPhoto photo,
    int sortOrder = 0,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> addComment({
    required String pointId,
    required String body,
    required String clientUuid,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> softDeleteOwnRecord({required String table, required String id}) =>
      throw UnimplementedError();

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
  }) =>
      throw UnimplementedError();

  @override
  Future<EditorialStatus> toggle8ChaVerified({
    required String pointId,
    required bool verified,
  }) =>
      throw UnimplementedError();

  @override
  Future<ModerationQueue> fetchModerationQueue() async =>
      const ModerationQueue();

  @override
  Future<CacheStatus> moderateTeaCache({
    required String cacheId,
    required bool approve,
  }) =>
      throw UnimplementedError();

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

class _FakePhotoUploadService implements PhotoUploadService {
  int uploadCount = 0;
  int galleryBatchSize = 1;
  int? lastMaxCount;

  @override
  Future<UploadedPhoto?> pickAndUpload({
    required ImageSource source,
    required String? accessToken,
    String purpose = 'point',
  }) async {
    uploadCount += 1;
    return UploadedPhoto(
      bucket: 'point-photos',
      fullPath: 'u-1/photo_${uploadCount}_full.webp',
      thumbPath: 'u-1/photo_${uploadCount}_thumb.webp',
    );
  }

  @override
  Future<PhotoBatchUploadResult> pickMultipleFromGalleryAndUpload({
    required int maxCount,
    required String? accessToken,
    String purpose = 'point',
    void Function(int current, int total)? onProgress,
  }) async {
    lastMaxCount = maxCount;
    final count = galleryBatchSize.clamp(0, maxCount);
    final results = <UploadedPhoto>[];
    for (var i = 0; i < count; i++) {
      onProgress?.call(i + 1, count);
      uploadCount += 1;
      results.add(
        UploadedPhoto(
          bucket: 'point-photos',
          fullPath: 'u-1/photo_${uploadCount}_full.webp',
          thumbPath: 'u-1/photo_${uploadCount}_thumb.webp',
        ),
      );
    }
    return PhotoBatchUploadResult(uploaded: results);
  }
}

class _FakeLocationService implements LocationService {
  LocationResult result = const LocationResult.success(
    coordinates: LatLng(55.8123, 37.5432),
    accuracyMeters: 8.5,
  );

  @override
  Future<LocationResult> getCurrentPosition() async => result;
}

void main() {
  group('CreatePointViewModel', () {
    late _FakePointRepository repository;
    late _FakePhotoUploadService photoService;
    late _FakeLocationService locationService;
    late CreatePointViewModel vm;

    setUp(() {
      repository = _FakePointRepository();
      photoService = _FakePhotoUploadService();
      locationService = _FakeLocationService();
      vm = CreatePointViewModel(
        pointRepository: repository,
        photoUploadService: photoService,
        locationService: locationService,
        initialCoordinates: const LatLng(55.765, 37.520),
        clientUuid: '11111111-1111-4111-8111-111111111111',
      );
    });

    tearDown(() {
      vm.dispose();
    });

    test('validates title length, PPM range, and pH range with comma decimal', () {
      vm.setTitle('Аб');
      expect(vm.validateForm(), isNotNull);

      vm.setTitle('Сосновый берег');
      expect(vm.validateForm(), isNull);

      vm.setCategory(PointCategory.spring);
      vm.setPpmText('2500');
      expect(vm.validateForm(), contains('PPM'));

      vm.setPpmText('75');
      vm.setPhText('11.2');
      expect(vm.validateForm(), contains('pH'));

      vm.setPhText('7,1');
      expect(vm.validateForm(), isNull);
    });

    test('checks nearby duplicates for public points and clears them for private points', () async {
      repository.duplicatesToReturn = const <NearbyDuplicate>[
        NearbyDuplicate(
          id: 'dup-1',
          title: 'Поляна рядом',
          category: PointCategory.spot,
          distanceMeters: 12.4,
        ),
      ];

      await vm.runDuplicateCheckNow();
      expect(vm.nearbyDuplicates.length, 1);

      vm.setPrivate(true);
      expect(vm.nearbyDuplicates, isEmpty);
    });

    test('enforces max 5 photos and submits atomic spring payload with photos & tea review', () async {
      vm.setCategory(PointCategory.spring);
      vm.setTitle('Родник у дуба');
      vm.setDescription('Чистый ключ в овраге');
      vm.setPpmText('64');
      vm.setPhText('7,2');
      vm.toggleTasteTag('Мягкая');
      vm.setIncludeTeaReview(true);
      vm.setTeaCategory(TeaCategory.wuyiOolong);
      vm.setTeaRating(TeaRating.excellent);
      vm.setTeaName('Да Хун Пао');

      for (var i = 0; i < 5; i++) {
        final err = await vm.pickAndUploadPhoto(
          source: ImageSource.gallery,
          accessToken: 'jwt',
        );
        expect(err, isNull);
      }
      expect(vm.photos.length, 5);

      final sixthErr = await vm.pickAndUploadPhoto(
        source: ImageSource.gallery,
        accessToken: 'jwt',
      );
      expect(sixthErr, isNotNull);

      final createdId = await vm.submit();
      expect(createdId, 'new-point-uuid');
      final req = repository.lastCreateRequest!;
      expect(req.category, PointCategory.spring);
      expect(req.title, 'Родник у дуба');
      expect(req.ppm, 64);
      expect(req.ph, closeTo(7.2, 1e-6));
      expect(req.tasteTags, <String>['Мягкая']);
      expect(req.teaCategory, TeaCategory.wuyiOolong);
      expect(req.teaRating, TeaRating.excellent);
      expect(req.photos.length, 5);
      expect(req.clientUuid, '11111111-1111-4111-8111-111111111111');
    });

    test('snapToUserGps updates coordinates from location service', () async {
      final result = await vm.snapToUserGps();
      expect(result.isSuccess, isTrue);
      expect(vm.coordinates.latitude, closeTo(55.8123, 1e-4));
      expect(vm.coordinates.longitude, closeTo(37.5432, 1e-4));
    });

    test('multi-photo gallery picker uploads up to 5 photos in one batch', () async {
      photoService.galleryBatchSize = 3;
      final firstErr = await vm.pickAndUploadPhoto(
        source: ImageSource.gallery,
        accessToken: 'jwt',
      );
      expect(firstErr, isNull);
      expect(photoService.lastMaxCount, 5);
      expect(vm.photos.length, 3);

      // Only 2 slots remain, so next batch caps at maxCount = 2.
      photoService.galleryBatchSize = 5;
      final secondErr = await vm.pickAndUploadPhoto(
        source: ImageSource.gallery,
        accessToken: 'jwt',
      );
      expect(secondErr, isNull);
      expect(photoService.lastMaxCount, 2);
      expect(vm.photos.length, 5);
    });
  });
}
