import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/schematic.dart';

class LotScreen extends StatelessWidget {
  const LotScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final stale = app.stale;
    final nearest = app.nearestFree;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        BackHeader(
          title: app.parking!.name,
          subtitle: 'Мест: ${app.spaces.length}',
          onBack: () => app.openStep(MapStep.map),
          trailing: const FreshnessLabel(),
        ),
        const SizedBox(height: 16),
        AppCard(
          highlighted: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 12,
                children: [
                  Text(
                    stale ? '?' : '${app.count(SpaceStatus.free)}',
                    style: display(
                      60,
                      height: .95,
                      color: stale
                          ? C.unknown
                          : nearest == null
                          ? C.warn
                          : C.free,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      stale ? 'неизвестно' : 'свободно из ${app.spaces.length}',
                      style: body(17, weight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  for (final status in const [
                    SpaceStatus.occupied,
                    SpaceStatus.unavailable,
                    SpaceStatus.unknown,
                  ])
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            stale && status == SpaceStatus.occupied
                                ? '?'
                                : '${app.count(status)}',
                            style: display(18),
                          ),
                          Text(
                            statusName(status),
                            style: body(13, color: C.muted),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const AppCard(
          padding: EdgeInsets.fromLTRB(8, 18, 8, 14),
          child: Column(
            spacing: 14,
            children: [Schematic(), SchematicLegend()],
          ),
        ),
        const SizedBox(height: 16),
        if (nearest != null) ...[
          PrimaryButton(
            label: 'Маршрут до ближайшего свободного',
            icon: Icons.near_me_rounded,
            onPressed: app.startRoute,
          ),
          const SizedBox(height: 12),
          Text.rich(
            TextSpan(
              text: 'Ближайшее свободное место: ',
              children: [
                TextSpan(
                  text: nearest.label,
                  style: body(13, weight: FontWeight.w700, color: C.free),
                ),
              ],
            ),
            textAlign: TextAlign.center,
            style: body(13, color: C.muted),
          ),
        ] else if (stale)
          const _Message(
            title: 'Сейчас неизвестно, какие места свободны',
            text:
                'Данные старше 30 секунд, поэтому мы их не показываем. '
                'Маршрут появится, когда придут свежие данные.',
          )
        else
          const _Message(
            title: 'Свободных мест нет',
            text:
                'Маршрут не строим. Схема обновится сама, как только '
                'камера увидит свободное место.',
          ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(title, style: body(18, weight: FontWeight.w600)),
        Text(text, style: body(15, color: C.muted, height: 1.5)),
      ],
    ),
  );
}
