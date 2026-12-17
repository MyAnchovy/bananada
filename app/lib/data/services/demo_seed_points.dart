import 'package:bananada/domain/models/map_point.dart';

/// Curated preview dataset in Moscow shown when the cloud database is empty
/// or the app is running without network credentials.
final class DemoSeedPoints {
  const DemoSeedPoints._();

  static List<MapPoint> get moscowPreview => <MapPoint>[
        MapPoint(
          id: 'demo-spot-pine-ledge',
          category: PointCategory.spot,
          editorialStatus: EditorialStatus.verifiedBy8Cha,
          title: 'Сосновый уступ у воды',
          lat: 55.7834,
          lng: 37.4342,
          updatedAt: DateTime.utc(2026, 12, 16, 10, 30),
          heatLevel: HeatLevel.burnerFriendly,
          silenceLevel: SilenceLevel.secluded,
          subtitle: 'Серебряный Бор • Сосновый берег',
          description:
              'Высокий сухой берег под старыми соснами. Утром тихо, есть плоский камень для чайника и чистый вид на залив.',
          isDemo: true,
        ),
        MapPoint(
          id: 'demo-spring-pokrovsky',
          category: PointCategory.spring,
          editorialStatus: EditorialStatus.verifiedBy8Cha,
          title: 'Родник Лебедь в Покровском-Стрешневе',
          lat: 55.8186,
          lng: 37.4769,
          updatedAt: DateTime.utc(2026, 12, 15, 14, 15),
          latestPpm: 64,
          latestPh: 7.1,
          subtitle: 'Обустроенный выход • Мягкая вода',
          description:
              'Один из самых мягких городских выходов. Удобный подход по деревянному настилу, поток стабильный круглый год.',
          waterTasteNotes: 'Мягкая, без металлического привкуса, чистая на сладость',
          teaHint: 'Отлично раскрывает светлые улуны, белый чай и нежные зелёные сорта.',
          isDemo: true,
        ),
        MapPoint(
          id: 'demo-cache-pine-trail',
          category: PointCategory.cache,
          title: 'Обменный тайник у сосновой просеки',
          lat: 55.8115,
          lng: 37.5495,
          updatedAt: DateTime.utc(2026, 12, 14, 9, 0),
          cacheStatus: CacheStatus.active,
          cacheMode: CacheMode.exchange,
          cacheFormat: CacheFormat.radiusPhoto,
          cacheRadiusMeters: 120,
          subtitle: 'Тимирязевский лес • Радиус 120 м',
          cacheContentsSummary:
              'Пробники шу пуэра и красного дяньхуна в герметичной банке с запиской внутри.',
          cacheHint:
              'Ищите сухое дупло у развилки троп рядом со старой берёзой. Внутри жёсткий прозрачный контейнер с пометкой «Чайный тайник Бананада».',
          isDemo: true,
        ),
        MapPoint(
          id: 'demo-spot-quiet-bench',
          category: PointCategory.spot,
          title: 'Тихая скамейка над прудом',
          lat: 55.7412,
          lng: 37.6035,
          updatedAt: DateTime.utc(2026, 12, 13, 17, 45),
          heatLevel: HeatLevel.thermosOnly,
          silenceLevel: SilenceLevel.calm,
          subtitle: 'Парковая аллея • Вид на воду',
          description:
              'Укромная деревянная лавочка в стороне от главных дорожек. Отлично подходит для спокойного чаепития с термосом на закате.',
          isDemo: true,
        ),
        MapPoint(
          id: 'demo-spring-osm-ravine',
          category: PointCategory.spring,
          title: 'Родник у оврага (OSM)',
          lat: 55.7105,
          lng: 37.5488,
          updatedAt: DateTime.utc(2026, 12, 10, 12, 0),
          isOsmRaw: true,
          subtitle: 'Импорт OpenStreetMap • Без замеров сообщества',
          description:
              'Источник добавлен из открытой базы OpenStreetMap. Замеров PPM и pH от участников ещё нет: вы можете стать первым, кто проверит воду.',
          isDemo: true,
        ),
      ];
}
