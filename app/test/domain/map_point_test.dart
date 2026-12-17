import 'package:bananada/domain/models/app_remote_config.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MapPoint.fromRpcJson', () {
    test('parses verified_by_8cha tea spot payload from get_map_points', () {
      final point = MapPoint.fromRpcJson(<String, dynamic>{
        'id': '11111111-1111-1111-1111-111111111111',
        'point_type': 'spot',
        'visibility': 'public',
        'editorial_status': 'verified_by_8cha',
        'is_partner': false,
        'partner_tier': 'none',
        'title': 'Сосновый уступ у воды',
        'lng': 37.4342,
        'lat': 55.7834,
        'is_osm_raw': false,
        'has_alert': false,
        'latest_ppm': null,
        'heat_level': 'burner_friendly',
        'cache_status': null,
        'cache_format': null,
        'cache_radius_meters': null,
        'updated_at': '2026-12-16T10:30:00Z',
      });

      expect(point.id, '11111111-1111-1111-1111-111111111111');
      expect(point.category, PointCategory.spot);
      expect(point.editorialStatus, EditorialStatus.verifiedBy8Cha);
      expect(point.isVerifiedBy8Cha, isTrue);
      expect(point.heatLevel, HeatLevel.burnerFriendly);
      expect(point.heatLevel!.requiresFireReminder, isTrue);
      expect(point.isOsmRaw, isFalse);
      expect(point.lat, closeTo(55.7834, 0.0001));
      expect(point.lng, closeTo(37.4342, 0.0001));
    });

    test('parses spring with PPM, pH, and alert flag', () {
      final spring = MapPoint.fromRpcJson(<String, dynamic>{
        'id': '22222222-2222-2222-2222-222222222222',
        'point_type': 'spring',
        'visibility': 'public',
        'editorial_status': 'verified_by_8cha',
        'title': 'Родник Лебедь',
        'lng': 37.4769,
        'lat': 55.8186,
        'is_osm_raw': false,
        'has_alert': true,
        'latest_ppm': 64,
        'latest_ph': 7.1,
        'updated_at': '2026-12-15T14:15:00Z',
      });

      expect(spring.category, PointCategory.spring);
      expect(spring.isVerifiedBy8Cha, isTrue);
      expect(spring.hasAlert, isTrue);
      expect(spring.latestPpm, 64);
      expect(spring.latestPh, closeTo(7.1, 0.001));
      expect(spring.isOsmRaw, isFalse);
    });

    test('parses tea cache with radius, status, and search format', () {
      final cache = MapPoint.fromRpcJson(<String, dynamic>{
        'id': '33333333-3333-3333-3333-333333333333',
        'point_type': 'cache',
        'visibility': 'public',
        'editorial_status': 'none',
        'title': 'Обменный тайник у просеки',
        'lng': 37.5612,
        'lat': 55.7648,
        'is_osm_raw': false,
        'has_alert': false,
        'cache_status': 'active',
        'cache_mode': 'exchange',
        'cache_format': 'radius_photo',
        'cache_radius_meters': 120,
        'updated_at': '2026-12-14T09:00:00Z',
      });

      expect(cache.category, PointCategory.cache);
      expect(cache.cacheStatus, CacheStatus.active);
      expect(cache.cacheMode, CacheMode.exchange);
      expect(cache.cacheFormat, CacheFormat.radiusPhoto);
      expect(cache.cacheRadiusMeters, 120);
      expect(cache.isVerifiedBy8Cha, isFalse);
    });

    test('parses raw OSM spring without measurements', () {
      final osmSpring = MapPoint.fromRpcJson(<String, dynamic>{
        'id': '44444444-4444-4444-4444-444444444444',
        'point_type': 'spring',
        'visibility': 'public',
        'editorial_status': 'none',
        'title': 'Родник у оврага (OSM)',
        'lng': 37.5488,
        'lat': 55.7105,
        'is_osm_raw': true,
        'has_alert': false,
        'latest_ppm': null,
        'updated_at': '2026-12-10T12:00:00Z',
      });

      expect(osmSpring.category, PointCategory.spring);
      expect(osmSpring.isOsmRaw, isTrue);
      expect(osmSpring.latestPpm, isNull);
      expect(osmSpring.latestPh, isNull);
    });

    test('throws FormatException when lat or lng is missing', () {
      expect(
        () => MapPoint.fromRpcJson(<String, dynamic>{
          'id': 'broken',
          'point_type': 'spot',
          'title': 'Без координат',
        }),
        throwsFormatException,
      );
    });
  });

  group('AppRemoteConfig.fromJson', () {
    test('parses singleton app_config flags cleanly', () {
      final config = AppRemoteConfig.fromJson(<String, dynamic>{
        'min_app_version': '1.0.0',
        'latest_app_version': '1.1.0',
        'update_url': 'https://8cha.tilda.ws/',
        'feature_flags': <String, dynamic>{
          'monetization_enabled': false,
          'cache_creation_enabled': true,
          'telegram_auth_enabled': true,
          'water_guide_enabled': false,
          'offline_free_limit': 5,
        },
        'updated_at': '2026-12-17T00:00:00Z',
      });

      expect(config.minAppVersion, '1.0.0');
      expect(config.latestAppVersion, '1.1.0');
      expect(config.monetizationEnabled, isFalse);
      expect(config.cacheCreationEnabled, isTrue);
      expect(config.offlineFreeLimit, 5);
    });
  });
}
