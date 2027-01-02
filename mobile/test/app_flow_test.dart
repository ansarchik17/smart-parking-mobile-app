import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:parkit/app.dart';
import 'package:parkit/app_controller.dart';
import 'package:parkit/data/location.dart';
import 'package:parkit/data/mock_parkit_api.dart';
import 'package:parkit/models.dart';
import 'package:parkit/widgets/maps.dart';

/// Stands for 2GIS on the route screen: the test builds the way itself.
class _RoadMaps extends DrawnMaps {
  ValueChanged<RoadRoute?>? onRoute;

  @override
  Widget route({required ValueChanged<RoadRoute?> onRoute}) {
    this.onRoute = onRoute;
    return const SizedBox.expand(key: ValueKey('road-map'));
  }
}

/// A phone where the driver has not allowed location yet.
class _AskingGps implements LocationSource {
  final fixes = StreamController<LocationFix>.broadcast();
  var access = LocationAccess.denied;

  @override
  Future<LocationAccess> check() async => access;

  @override
  Future<LocationAccess> request() async => access = LocationAccess.granted;

  @override
  Stream<LocationFix> watch() => fixes.stream;

  @override
  Future<void> openSettings(LocationAccess access) async {}
}

void main() {
  // The default test font has square glyphs, so layout checks need real fonts.
  setUpAll(() async {
    for (final family in ['Inter', 'Unbounded']) {
      await (FontLoader(
        family,
      )..addFont(rootBundle.load('assets/fonts/$family.ttf'))).load();
    }
  });

  Future<(MockParkitApi, AppController)> open(
    WidgetTester tester, {
    double textScale = 1,
    EntryMode entryMode = EntryMode.plate,
    Maps maps = const DrawnMaps(),
    LocationSource? location,
  }) async {
    // The smallest supported screen (NFR-09).
    tester.view
      ..physicalSize = const Size(360, 640)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final api = MockParkitApi(clock: tester.binding.clock.now)
      ..entryMode = entryMode;
    final app = AppController(api, location: location ?? api);
    await tester.pumpWidget(ParkitApp(controller: app, maps: maps));
    await tester.pump();
    return (api, app);
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final finder = find.textContaining(text);
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        150,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(finder.first);
    await tester.pump();
    await tester.tap(finder.first);
    await settle(tester);
  }

  for (final scale in [1.0, 1.3]) {
    testWidgets('driver goes from the map to the exit, text x$scale', (
      tester,
    ) async {
      await open(tester, textScale: scale);
      expect(find.text('свободно из 20'), findsOneWidget);

      await tapText(tester, 'Схема мест');
      await tester.tap(find.byKey(const ValueKey('space-A5')));
      await settle(tester);
      expect(find.text('Уборка снега'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await settle(tester);

      await tapText(tester, 'Маршрут до ближайшего');
      await tapText(tester, 'Демо: место A2 заняли');
      await tapText(tester, 'Я припарковался');

      await tapText(tester, 'Войти');
      await tester.enterText(
        find.byKey(const ValueKey('phone')),
        '+7 701 123 45 67',
      );
      await tapText(tester, 'Согласен');
      await tapText(tester, 'Получить код');
      await tester.enterText(find.byKey(const ValueKey('code')), '1234');
      await tapText(tester, 'Войти');
      await tester.enterText(find.byKey(const ValueKey('plate')), '777 aba 01');
      await tapText(tester, 'Сохранить');
      await settle(tester);

      await tapText(tester, 'Демо: камера на въезде');
      expect(find.byKey(const ValueKey('timer')), findsOneWidget);
      await tapText(tester, 'Демо: прошло 2 ч 10 мин');
      expect(find.text('Стоянка 2 ч 10 мин'), findsOneWidget);

      await tapText(tester, 'Оплатить');
      await tapText(tester, 'отказ банка');
      await settle(tester);
      expect(find.text('Оплата не прошла'), findsOneWidget);
      await tapText(tester, 'Оплатить ещё раз');
      await tapText(tester, 'оплата пройдёт');
      await settle(tester);
      expect(find.text('Выезд разрешён'), findsOneWidget);
      await tapText(tester, 'Готово');
      expect(find.text('Схема мест'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tab-profile')));
      await settle(tester);
      expect(find.text('+7 701 123 45 67'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('check-in in the app waits until the driver is near', (
    tester,
  ) async {
    final (api, app) = await open(
      tester,
      textScale: 1.3,
      entryMode: EntryMode.app,
    );
    await api.requestSmsCode('+77011234567');
    await app.verifySmsCode('+77011234567', api.smsCode);
    await app.addVehicle('777ABA01');
    await tester.tap(find.byKey(const ValueKey('tab-session')));
    await settle(tester);
    expect(find.textContaining('Сейчас до неё 350'), findsOneWidget);
    final button = find.widgetWithText(FilledButton, 'Я въехал');
    expect(tester.widget<FilledButton>(button).onPressed, null);

    api.placeDriver(120);
    await settle(tester);
    await tapText(tester, 'Я въехал');
    expect(find.byKey(const ValueKey('timer')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the route says how far the way by road is', (tester) async {
    final maps = _RoadMaps();
    await open(tester, textScale: 1.3, maps: maps);
    await tapText(tester, 'Схема мест');
    await tapText(tester, 'Маршрут до ближайшего');
    expect(find.byKey(const ValueKey('road-map')), findsOneWidget);
    // In a straight line until 2GIS has built the way.
    expect(find.textContaining('До въезда на парковку, 350'), findsOneWidget);

    maps.onRoute!(
      const RoadRoute(lengthM: 1240, time: Duration(minutes: 3, seconds: 20)),
    );
    await settle(tester);
    expect(
      find.text('До въезда на парковку: 1,2\u00A0км, 4 мин'),
      findsOneWidget,
    );

    maps.onRoute!(null);
    await settle(tester);
    expect(find.textContaining('Не удалось построить маршрут'), findsOneWidget);
    expect(find.textContaining('До въезда на парковку, 350'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the route asks for location when the driver opens it', (
    tester,
  ) async {
    final gps = _AskingGps();
    await open(tester, maps: _RoadMaps(), location: gps);
    await tapText(tester, 'Схема мест');
    await tapText(tester, 'Маршрут до ближайшего');
    expect(
      find.textContaining('Маршрут строится от того места'),
      findsOneWidget,
    );

    await tapText(tester, 'Разрешить геолокацию');
    // 0.0017° north of the parking is 189 m.
    gps.fixes.add(const LocationFix(GeoPoint(51.13, 71.4305), accuracyM: 10));
    await settle(tester);
    expect(find.textContaining('Маршрут строится от того места'), findsNothing);
    expect(find.textContaining('До въезда на парковку, 189'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('no route is offered without fresh free spaces', (tester) async {
    final (api, _) = await open(tester);
    api.cameraOffline = true;
    await settle(tester);
    expect(find.text('Неизвестно'), findsOneWidget);
    await tapText(tester, 'Схема мест');
    expect(find.textContaining('Маршрут до ближайшего'), findsNothing);

    api
      ..cameraOffline = false
      ..noFreeSpaces = true;
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('Свободных мест нет'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Маршрут до ближайшего'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
