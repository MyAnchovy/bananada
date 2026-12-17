import 'dart:convert';
import 'dart:typed_data';

import 'package:bananada/app.dart';
import 'package:bananada/data/repositories/map_repository.dart';
import 'package:bananada/data/services/demo_seed_points.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 1x1 transparent PNG bytes so flutter_map renders tiles offline in tests.
final Uint8List _transparentTileBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _MemoryTestTileProvider extends TileProvider {
  _MemoryTestTileProvider();

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(_transparentTileBytes);
  }
}

class _OfflineFakeRepository implements MapRepository {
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
      status: MapConnectionStatus.demoEmptyDb,
    );
  }

  @override
  Future<bool> reportSuspiciousCache({
    required MapPoint cachePoint,
    String? details,
  }) async {
    return true;
  }
}

void main() {
  testWidgets('navigates all 4 tabs and checks About integration & copy rules', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      BananadaApp(
        mapRepository: _OfflineFakeRepository(),
        tileProvider: _MemoryTestTileProvider(),
        useGoogleFonts: false,
        showWelcomeOnStart: false,
      ),
    );
    await tester.pumpAndSettle();

    // Verify all 4 bottom navigation tabs exist.
    expect(find.text('Карта'), findsOneWidget);
    expect(find.text('Офлайн'), findsOneWidget);
    expect(find.text('О проекте'), findsOneWidget);
    expect(find.text('Профиль'), findsOneWidget);

    // Map screen filter chips & feed pill are visible (no ambiguous «8Ч» text).
    expect(find.text('Одобрено'), findsOneWidget);
    expect(find.textContaining('8Ч'), findsNothing);
    expect(find.text('Лента'), findsOneWidget);

    // Navigate to Tab 2: Офлайн.
    await tester.tap(find.text('Офлайн'));
    await tester.pumpAndSettle();
    expect(find.text('Офлайн и сохранённое'), findsOneWidget);
    expect(
      find.text('Микро-карты 2×2\u00A0км и\u00A0GPS\u2011компас'),
      findsOneWidget,
    );

    // Navigate to Tab 3: О проекте.
    await tester.tap(find.text('О проекте'));
    await tester.pumpAndSettle();
    expect(find.text('Бананада'), findsOneWidget);
    expect(find.text('Легенда «Басё-ан»'), findsOneWidget);
    expect(find.text('Одобрено «Восьмой\u00A0чашей»'), findsOneWidget);

    // Expand the legend of «Басё-ан» and verify Chinese & Japanese origin text.
    await tester.tap(find.text('Легенда «Басё-ан»'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Хуайсу'), findsWidgets);
    expect(find.textContaining('Мацуо Басё'), findsOneWidget);

    // Scroll down to verify the «Восьмая чаша» integration card and links.
    final aboutScrollable = find.descendant(
      of: find.byType(ListView).last,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Сайт проекта 8cha.tilda.ws'),
      250,
      scrollable: aboutScrollable,
    );
    await tester.pumpAndSettle();
    expect(find.text('Создано проектом «Восьмая\u00A0чаша»'), findsOneWidget);
    expect(find.text('Telegram-канал «Восьмая чаша»'), findsOneWidget);
    expect(find.text('Сайт проекта 8cha.tilda.ws'), findsOneWidget);

    // Forbidden wording must never appear in the UI.
    expect(find.textContaining('Банановая хижина'), findsNothing);
    expect(find.textContaining('закладка'), findsNothing);
    expect(find.textContaining('—'), findsNothing);

    // Navigate to Tab 4: Профиль.
    await tester.tap(find.text('Профиль'));
    await tester.pumpAndSettle();
    expect(find.text('Гость Бананады'), findsOneWidget);
    expect(find.text('Войти через Telegram'), findsOneWidget);
    expect(find.text('Войти по Email (код)'), findsOneWidget);
  });

  testWidgets('About verified points button jumps back to Map with 8Cha filter', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      BananadaApp(
        mapRepository: _OfflineFakeRepository(),
        tileProvider: _MemoryTestTileProvider(),
        useGoogleFonts: false,
        showWelcomeOnStart: false,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('О проекте'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Одобрено «Восьмой\u00A0чашей»'));
    await tester.pumpAndSettle();

    // Back on map with only 2 verified_by_8cha markers visible.
    expect(find.byKey(const ValueKey<String>('marker_demo-spot-pine-ledge')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('marker_demo-spring-pokrovsky')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('marker_demo-cache-pine-trail')), findsNothing);
  });

  testWidgets('tapping spring and cache markers opens category preview sheets', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      BananadaApp(
        mapRepository: _OfflineFakeRepository(),
        tileProvider: _MemoryTestTileProvider(),
        useGoogleFonts: false,
        showWelcomeOnStart: false,
      ),
    );
    await tester.pumpAndSettle();

    // Open spring preview from City Feed sheet for reliable tap regardless of zoom bounds.
    await tester.tap(find.text('Лента'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Родник Лебедь в Покровском-Стрешневе'));
    await tester.pumpAndSettle();

    expect(find.text('64'), findsOneWidget);
    expect(find.text('7.1'), findsOneWidget);
    expect(find.textContaining('Санитарная памятка'), findsOneWidget);
    expect(find.text('Маршрут'), findsOneWidget);

    // Close preview and open tea cache preview.
    await tester.tap(find.byTooltip('Закрыть карточку'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Лента'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Обменный тайник у сосновой просеки'));
    await tester.pumpAndSettle();

    expect(find.text('Радиус 120 м'), findsOneWidget);
    expect(find.text('Подозрительный предмет / Опасно'), findsOneWidget);
  });

  testWidgets('meets Flutter accessibility guidelines & 1.5x text scale without overflow', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final semanticsHandle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 740),
            textScaler: TextScaler.linear(1.5),
          ),
          child: BananadaApp(
            mapRepository: _OfflineFakeRepository(),
            tileProvider: _MemoryTestTileProvider(),
            useGoogleFonts: false,
            showWelcomeOnStart: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      // Check all 4 tabs render cleanly at 360dp width & 1.5x font scale
      // AND verify WCAG AA text contrast across all text surfaces.
      await tester.tap(find.text('Офлайн'));
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      await tester.tap(find.text('О проекте'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Легенда «Басё-ан»'));
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      await tester.tap(find.text('Профиль'));
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      // Return to map and open cache preview sheet at 1.5x scale.
      await tester.tap(find.text('Карта'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Лента'));
      await tester.pumpAndSettle();
      final feedScrollable = find.descendant(
        of: find.byType(ListView).last,
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('Обменный тайник у сосновой просеки'),
        160,
        scrollable: feedScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Обменный тайник у сосновой просеки'));
      await tester.pumpAndSettle();
      expect(find.text('Подозрительный предмет / Опасно'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      semanticsHandle.dispose();
    }
  });
}
