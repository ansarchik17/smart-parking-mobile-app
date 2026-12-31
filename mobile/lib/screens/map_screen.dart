import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../format.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/city_map.dart';
import '../widgets/common.dart';
import '../widgets/schematic.dart';
import 'demo_sheet.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  bool _gas = true;
  bool _chargers = true;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Column(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              CityMap(
                showGas: _gas,
                showChargers: _chargers,
                onParkingTap: () => app.openStep(MapStep.lot),
              ),
              Positioned(
                left: 12,
                right: 12,
                top: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _LayerChip(
                          label: 'АЗС',
                          icon: Icons.local_gas_station_rounded,
                          color: C.gas,
                          on: _gas,
                          onTap: () => setState(() => _gas = !_gas),
                        ),
                        _LayerChip(
                          label: 'Зарядки',
                          icon: Icons.bolt_rounded,
                          color: C.ev,
                          on: _chargers,
                          onTap: () => setState(() => _chargers = !_chargers),
                        ),
                        if (app.demo != null)
                          _LayerChip(
                            label: 'Демо',
                            icon: Icons.tune_rounded,
                            color: C.accentLight,
                            on: false,
                            onTap: () => showDemoSheet(context),
                          ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: C.bg.withValues(alpha: .8),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Здесь будет карта 2ГИС',
                        style: body(11, color: C.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const _SummaryCard(),
      ],
    );
  }
}

class _LayerChip extends StatelessWidget {
  const _LayerChip({
    required this.label,
    required this.icon,
    required this.color,
    required this.on,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    child: Material(
      color: on ? const Color(0xFF2A3266) : C.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: on ? C.accentLight : const Color(0xFF2A3150)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Icon(icon, size: 16, color: color),
                Text(label, style: body(13, weight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// "Free 12, occupied 6, updated 4 s ago", or "unknown" (FR-02, FR-03).
class _SummaryCard extends StatelessWidget {
  const _SummaryCard();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final parking = app.parking!;
    final stale = app.stale;
    final free = app.count(SpaceStatus.free);
    final distance = app.distanceToParkingM;
    final canRoute = app.nearestFree != null;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      decoration: const BoxDecoration(
        color: C.card,
        border: Border(top: BorderSide(color: Color(0xFF2A3150))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 14,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      parking.name,
                      style: body(18, weight: FontWeight.w600),
                    ),
                    Text(
                      [
                        if (distance != null) formatDistance(distance),
                        '${formatMoney(parking.tariff.pricePerHour)} в час',
                      ].join(', '),
                      style: body(13, color: C.muted),
                    ),
                  ],
                ),
              ),
              const FreshnessLabel(),
            ],
          ),
          if (stale) ...[
            Text(
              'Неизвестно',
              style: display(28, color: const Color(0xFFC3C7D3)),
            ),
            Text(
              'Нет свежих данных с камеры больше 30 секунд',
              style: body(13, color: C.muted),
            ),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 10,
              children: [
                Text(
                  '$free',
                  style: display(
                    50,
                    height: .95,
                    color: free == 0 ? C.warn : C.free,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'свободно из ${app.spaces.length}',
                        style: body(16, weight: FontWeight.w600),
                      ),
                      Text(
                        'занято ${app.count(SpaceStatus.occupied)}',
                        style: body(13, color: C.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ExcludeSemantics(
            child: Row(
              spacing: 3,
              children: [
                for (final space in app.spaces)
                  Expanded(
                    child: SizedBox(
                      height: 22,
                      child: SpaceBox(status: app.statusOf(space), radius: 3),
                    ),
                  ),
              ],
            ),
          ),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: PrimaryButton(
                  label: 'Схема мест',
                  onPressed: () => app.openStep(MapStep.lot),
                ),
              ),
              IconButton(
                onPressed: canRoute ? app.startRoute : null,
                tooltip: 'Маршрут до ближайшего свободного',
                icon: const Icon(Icons.near_me_rounded),
                style: IconButton.styleFrom(
                  fixedSize: const Size(56, 56),
                  backgroundColor: C.raised,
                  foregroundColor: C.text,
                  side: const BorderSide(color: Color(0xFF2F3656)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
