import 'package:bananada/data/repositories/map_repository.dart';
import 'package:bananada/data/services/demo_seed_points.dart';
import 'package:bananada/domain/models/app_remote_config.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeMapRepository implements MapRepository {
  _FakeMapRepository(this.points);

  final List<MapPoint> points;
  final List<String> reportedCacheIds = <String>[];

  @override
  Future<MapFetchResult> loadViewportPoints({
    double minLng = 36.5,
    double minLat = 55.2,
    double maxLng = 38.5,
    double maxLat = 56.2,
    bool includeOsm = true,
  }) async {
    return MapFetchResult(
      points: points,
      status: MapConnectionStatus.live,
      remoteConfig: const AppRemoteConfig(offlineFreeLimit: 2),
    );
  }

  @override
  Future<bool> reportSuspiciousCache({
    required MapPoint cachePoint,
    String? details,
  }) async {
    reportedCacheIds.add(cachePoint.id);
    return true;
  }
}

void main() {
  late _FakeMapRepository fakeRepository;
  late MapViewModel viewModel;

  setUp(() async {
    fakeRepository = _FakeMapRepository(DemoSeedPoints.moscowPreview);
    viewModel = MapViewModel(repository: fakeRepository);
    await viewModel.loadPoints();
  });

  tearDown(() {
    viewModel.dispose();
  });

  test('loads points and orders verified_by_8cha last for top z-index', () {
    expect(viewModel.hasLoadedOnce, isTrue);
    expect(viewModel.connectionStatus, MapConnectionStatus.live);
    expect(viewModel.visiblePoints.length, 5);
    expect(viewModel.visiblePoints.first.isOsmRaw, isTrue);
    expect(viewModel.visiblePoints.last.isVerifiedBy8Cha, isTrue);
  });

  test('filters by only8Cha, springs, spots, and caches', () {
    viewModel.setFilter(MapFilter.only8Cha);
    expect(viewModel.visiblePoints.length, 2);
    expect(
      viewModel.visiblePoints.every((point) => point.isVerifiedBy8Cha),
      isTrue,
    );

    viewModel.setFilter(MapFilter.springs);
    expect(viewModel.visiblePoints.length, 2);
    expect(
      viewModel.visiblePoints.every((p) => p.category == PointCategory.spring),
      isTrue,
    );

    viewModel.setFilter(MapFilter.spots);
    expect(viewModel.visiblePoints.length, 2);
    expect(
      viewModel.visiblePoints.every((p) => p.category == PointCategory.spot),
      isTrue,
    );

    viewModel.setFilter(MapFilter.caches);
    expect(viewModel.visiblePoints.length, 1);
    expect(viewModel.visiblePoints.single.category, PointCategory.cache);

    viewModel.setFilter(MapFilter.all);
    expect(viewModel.visiblePoints.length, 5);
  });

  test('filters by search query case-insensitively and showOnly8ChaPoints clears it', () {
    viewModel.setSearchQuery('лебедь');
    expect(viewModel.visiblePoints.length, 1);
    expect(viewModel.visiblePoints.single.title, contains('Лебедь'));

    viewModel.showOnly8ChaPoints();
    expect(viewModel.activeFilter, MapFilter.only8Cha);
    expect(viewModel.searchQuery, isEmpty);
    expect(viewModel.visiblePoints.length, 2);
    expect(viewModel.cameraTarget, isNotNull);
  });

  test('toggleOsmSprings hides raw OSM springs and clears hidden selection', () {
    final osmSpring = viewModel.allPoints.firstWhere((p) => p.isOsmRaw);
    viewModel.selectPoint(osmSpring);
    expect(viewModel.selectedPoint?.id, osmSpring.id);

    viewModel.toggleOsmSprings();
    expect(viewModel.showOsmSprings, isFalse);
    expect(viewModel.visiblePoints.any((p) => p.isOsmRaw), isFalse);
    expect(viewModel.selectedPoint, isNull);

    viewModel.toggleOsmSprings();
    expect(viewModel.showOsmSprings, isTrue);
    expect(viewModel.visiblePoints.any((p) => p.isOsmRaw), isTrue);
  });

  test('reportSuspiciousCache immediately hides cache from map', () async {
    final cache = viewModel.allPoints.firstWhere(
      (p) => p.category == PointCategory.cache,
    );
    viewModel.selectPoint(cache);

    final ok = await viewModel.reportSuspiciousCache(
      cache,
      details: 'Нарушена упаковка',
    );
    expect(ok, isTrue);
    expect(fakeRepository.reportedCacheIds, contains(cache.id));
    expect(viewModel.selectedPoint, isNull);
    expect(viewModel.visiblePoints.any((p) => p.id == cache.id), isFalse);
  });

  test('offline save toggle enforces remote config limit', () {
    final points = viewModel.allPoints;
    expect(viewModel.toggleOfflineSave(points[0]), isTrue);
    expect(viewModel.toggleOfflineSave(points[1]), isTrue);
    // Remote config limit is 2 in fake repository.
    expect(viewModel.toggleOfflineSave(points[2]), isNull);
    expect(viewModel.offlineSavedCount, 2);

    // Removing frees one slot.
    expect(viewModel.toggleOfflineSave(points[0]), isFalse);
    expect(viewModel.offlineSavedCount, 1);
  });
}
