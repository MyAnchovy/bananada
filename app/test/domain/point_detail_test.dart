import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/core/utils/russian_date_format.dart';
import 'package:bananada/data/services/supabase_point_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PointDetail.fromRpcJson', () {
    test('parses spring detail with measurements, outlier flag, and 9 tea categories', () {
      final detail = PointDetail.fromRpcJson(<String, dynamic>{
        'point': <String, dynamic>{
          'id': 'sp-1',
          'point_type': 'spring',
          'visibility': 'public',
          'editorial_status': 'verified_by_8cha',
          'title': 'Родник «Лебедь»',
          'description': 'Чистый выход воды в сосновом склоне.',
          'lng': 37.454,
          'lat': 55.826,
          'is_osm_raw': false,
          'confirmations_count': 14,
          'updated_at': '2026-12-18T00:00:00Z',
          'author_id': 'u-1',
          'author_name': 'Александр',
          'author_trust': 'keeper',
          'is_mine': true,
        },
        'spring_details': <String, dynamic>{
          'point_id': 'sp-1',
          'ses_status': 'official_potable',
          'has_contamination_alert': false,
          'latest_ppm': 64,
          'latest_ph': 7.1,
          'latest_measured_at': '2026-12-17T10:00:00Z',
        },
        'photos': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'ph-1',
            'point_id': 'sp-1',
            'author_id': 'u-1',
            'author_name': 'Александр',
            'author_trust': 'keeper',
            'is_mine': true,
            'thumb_path': 'u-1/abc_thumb.webp',
            'full_path': 'u-1/abc_full.webp',
            'sort_order': 0,
            'is_approved': true,
            'created_at': '2026-12-17T10:00:00Z',
          },
        ],
        'measurements': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'm-1',
            'point_id': 'sp-1',
            'author_name': 'Гость',
            'author_trust': 'newcomer',
            'is_mine': false,
            'ppm': 990,
            'ph': 7.2,
            'taste_tags': <String>['Мягкая', 'Сладковатая'],
            'notes': 'Проверка после дождя',
            'is_outlier': true,
            'created_at': '2026-12-17T11:00:00Z',
          },
        ],
        'tea_reviews': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'r-1',
            'point_id': 'sp-1',
            'author_name': 'Илья',
            'author_trust': 'trusted',
            'is_mine': false,
            'tea_category': 'gaba_heicha',
            'tea_name': 'Габа Алишань',
            'rating': 'excellent',
            'notes': 'Яркий аромат',
            'created_at': '2026-12-17T12:00:00Z',
          },
        ],
        'checkins': const <dynamic>[],
        'comments': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'c-1',
            'point_id': 'sp-1',
            'author_name': 'Мария',
            'author_trust': 'trusted',
            'is_mine': false,
            'body': 'Тропа сухая',
            'is_quarantined': false,
            'created_at': '2026-12-17T13:00:00Z',
          },
        ],
      });

      expect(detail.point.category, PointCategory.spring);
      expect(detail.point.isVerifiedBy8Cha, isTrue);
      expect(detail.point.latestPpm, 64);
      expect(detail.point.latestPh, 7.1);
      expect(detail.point.coverThumbPath, 'u-1/abc_thumb.webp');
      expect(detail.isMine, isTrue);
      expect(detail.authorTrust, TrustLevel.keeper);
      expect(detail.springDetails?.sesStatus, SesStatus.officialPotable);
      expect(detail.measurements.single.isOutlier, isTrue);
      expect(detail.measurements.single.tasteTags, <String>['Мягкая', 'Сладковатая']);
      expect(detail.teaReviews.single.teaCategory, TeaCategory.gabaHeicha);
      expect(detail.teaReviews.single.rating, TeaRating.excellent);
      expect(detail.comments.single.body, 'Тропа сухая');
      expect(TeaCategory.nineCoreCategories.length, 9);
    });

    test('parses spot check-ins strictly as date-only without hours or minutes', () {
      final checkin = SpotCheckin.fromJson(<String, dynamic>{
        'id': 'chk-1',
        'point_id': 'spot-1',
        'checked_date': '2026-12-18T14:35:00Z',
        'author_name': 'Александр',
        'author_trust': 'keeper',
        'is_mine': true,
        'tea_name': 'Шу пуэр',
        'notes': 'Тихое утро',
      });

      expect(checkin.checkedDate, '2026-12-18');
      expect(
        RussianDateFormat.fromIsoDateString(checkin.checkedDate),
        '18 декабря 2026',
      );
    });

    test('throws FormatException when point object is missing', () {
      expect(
        () => PointDetail.fromRpcJson(const <String, dynamic>{}),
        throwsFormatException,
      );
    });
  });

  group('SupabasePointService.decodeLocationPoint', () {
    test('decodes little-endian PostGIS EWKB Point with SRID 4326', () {
      // ST_SetSRID(ST_MakePoint(37.5, 55.75), 4326) in little-endian EWKB:
      // byteOrder=01, type=01000020 (Point + SRID), srid=e6100000 (4326),
      // X=37.5 (0000000000c04240), Y=55.75 (0000000000e04b40)
      const ewkbHex = '0101000020E61000000000000000C042400000000000E04B40';
      final point = SupabasePointService.decodeLocationPoint(ewkbHex);

      expect(point, isNotNull);
      expect(point!.latitude, closeTo(55.75, 1e-6));
      expect(point.longitude, closeTo(37.5, 1e-6));
    });

    test('decodes GeoJSON Point map', () {
      final point = SupabasePointService.decodeLocationPoint(<String, dynamic>{
        'type': 'Point',
        'coordinates': <num>[37.6173, 55.7558],
      });

      expect(point, isNotNull);
      expect(point!.latitude, closeTo(55.7558, 1e-6));
      expect(point.longitude, closeTo(37.6173, 1e-6));
    });

    test('rejects invalid hex or out-of-range coordinates', () {
      expect(SupabasePointService.decodeLocationPoint('not-hex'), isNull);
      expect(
        SupabasePointService.decodeLocationPoint(<String, dynamic>{
          'type': 'Point',
          'coordinates': <num>[300.0, 99.0],
        }),
        isNull,
      );
    });
  });

  group('AppEnv.publicPhotoUrl safety', () {
    test('rejects unsafe storage paths when Supabase is unconfigured or path is malicious', () {
      expect(AppEnv.publicPhotoUrl(null), isNull);
      expect(AppEnv.publicPhotoUrl('../etc/passwd'), isNull);
      expect(AppEnv.publicPhotoUrl('https://evil.example/a.jpg'), isNull);
      expect(AppEnv.publicPhotoUrl('javascript:alert(1)'), isNull);
      expect(AppEnv.publicPhotoUrl('/leading/slash.webp'), isNull);
      expect(AppEnv.publicPhotoUrl(r'user\photo.webp'), isNull);
    });
  });

  group('RussianDateFormat', () {
    test('formats date-only and ISO dates consistently', () {
      expect(
        RussianDateFormat.dateOnly(DateTime.utc(2026, 5, 9, 23, 59)),
        '9 мая 2026',
      );
      expect(
        RussianDateFormat.toIsoDate(DateTime.utc(2026, 1, 3)),
        '2026-01-03',
      );
      expect(
        RussianDateFormat.fromIsoDateString('2026-01-03'),
        '3 января 2026',
      );
    });
  });
}
