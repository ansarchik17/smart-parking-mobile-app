import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../data/location.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/maps.dart';
import '../widgets/schematic.dart';

class RouteScreen extends StatefulWidget {
  const RouteScreen({super.key, required this.maps});

  final Maps maps;

  @override
  State<RouteScreen> createState() => _RouteScreenState();
}

class _RouteScreenState extends State<RouteScreen> {
  /// The way by road, once 2GIS has built it (FR-13).
  RoadRoute? _road;
  bool _noRoad = false;

  void _onRoute(RoadRoute? road) => setState(() {
    _road = road;
    _noRoad = road == null;
  });

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final target = app.target;
    final notice = app.routeNotice;
    final distance = app.distanceToParkingM;
    final road = _road;
    final roadMap = widget.maps.route(onRoute: _onRoute);
    final side = target?.label.startsWith('A') ?? true ? 'слева' : 'справа';
    // Not a ListView: that would drop the 2GIS map when it scrolls away, and
    // the way would be searched again when it comes back.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BackHeader(
            title: 'Маршрут к месту',
            onBack: () => app.openStep(MapStep.lot),
            trailing: const FreshnessLabel(),
          ),
          const SizedBox(height: 16),
          if (notice != null) ...[
            Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF23204A),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: C.accent),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    const Icon(
                      Icons.sync_rounded,
                      size: 20,
                      color: C.accentLight,
                    ),
                    Expanded(child: Text(notice, style: body(15, height: 1.4))),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (roadMap != null) ...[
            _RoadCard(map: roadMap, failed: _noRoad),
            const SizedBox(height: 16),
          ],
          if (target != null) ...[
            AppCard(
              highlighted: true,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Место', style: body(13, color: C.muted)),
                      Text(
                        target.label,
                        style: display(52, height: 1.1, color: C.free),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${target.distanceFromEntranceM} м',
                        style: display(26, weight: FontWeight.w600),
                      ),
                      Text('от въезда, $side', style: body(13, color: C.muted)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 18),
            child: Schematic(target: target),
          ),
          const SizedBox(height: 16),
          if (target != null) ...[
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(
                children: [
                  _Step(
                    1,
                    road != null
                        ? 'До въезда на парковку: '
                              '${formatDistance(road.lengthM)}, '
                              '${formatDriveTime(road.time)}'
                        : distance == null
                        ? 'До въезда на парковку'
                        : 'До въезда на парковку, ${formatDistance(distance)}',
                  ),
                  _Step(
                    2,
                    'Через въезд прямо по проезду, '
                    '${target.distanceFromEntranceM} м',
                  ),
                  _Step(3, 'Место ${target.label} $side', last: true),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (app.demo case final demo?) ...[
              DemoButton(
                label: 'место ${target.label} заняли, пока вы ехали',
                onPressed: () => demo.occupySpace(target.id),
              ),
              const SizedBox(height: 16),
            ],
          ],
          PrimaryButton(label: 'Я припарковался', onPressed: app.arrive),
        ],
      ),
    );
  }
}

/// The 2GIS map with the way to the parking. The way starts where the driver
/// is, so without the position the card says what is missing.
class _RoadCard extends StatelessWidget {
  const _RoadCard({required this.map, required this.failed});

  final Widget map;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final settings = SecondaryButton(
      label: 'Открыть настройки',
      onPressed: app.openLocationSettings,
    );
    final (String, Widget?)? message = app.driverLocation != null
        ? failed
              ? ('Не удалось построить маршрут. Проверьте интернет.', null)
              : null
        : switch (app.locationAccess) {
            LocationAccess.serviceOff => (
              'Маршрут строится от того места, где вы сейчас. Включите '
                  'геолокацию на телефоне.',
              settings,
            ),
            LocationAccess.deniedForever => (
              'Маршрут строится от того места, где вы сейчас. Разрешите '
                  'Parkit доступ к местоположению в настройках телефона.',
              settings,
            ),
            null || LocationAccess.denied => (
              'Маршрут строится от того места, где вы сейчас.',
              SecondaryButton(
                label: 'Разрешить геолокацию',
                onPressed: () =>
                    runAction(context, () => app.followLocation(ask: true)),
              ),
            ),
            LocationAccess.granted => ('Определяем, где вы…', null),
          };
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.vertical(
              top: const Radius.circular(19),
              bottom: Radius.circular(message == null ? 19 : 0),
            ),
            child: SizedBox(height: 220, child: map),
          ),
          if (message case (final text, final action)) ...[
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Text(text, style: body(15, height: 1.4)),
                  ?action,
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.number, this.text, {this.last = false});

  final int number;
  final String text;
  final bool last;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14),
    decoration: last
        ? null
        : const BoxDecoration(
            border: Border(bottom: BorderSide(color: C.line)),
          ),
    child: Row(
      children: [
        SizedBox(
          width: 28,
          child: Text('$number', style: display(13, color: C.accentLight)),
        ),
        Expanded(child: Text(text, style: body(15))),
      ],
    ),
  );
}
