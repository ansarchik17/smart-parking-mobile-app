import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/schematic.dart';

class RouteScreen extends StatelessWidget {
  const RouteScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final target = app.target;
    final notice = app.routeNotice;
    final distance = app.distanceToParkingM;
    final side = target?.label.startsWith('A') ?? true ? 'слева' : 'справа';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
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
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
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
                  distance == null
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
