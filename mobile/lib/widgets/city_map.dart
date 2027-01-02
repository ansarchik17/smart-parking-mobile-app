import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../models.dart';
import '../theme.dart';

/// The map under the map screen's controls: the 2GIS map or [CityMap].
typedef CityMapBuilder = Widget Function({
  required bool showGas,
  required bool showChargers,
  required VoidCallback onParkingTap,
});

/// Drawn stand-in for the 2GIS map: in the browser and in tests, where there
/// is no 2GIS SDK, and in a build without its key (assets/dgis/README.md).
class CityMap extends StatelessWidget {
  const CityMap({
    super.key,
    required this.showGas,
    required this.showChargers,
    required this.onParkingTap,
  });

  final bool showGas;
  final bool showChargers;
  final VoidCallback onParkingTap;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      FittedBox(
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: 390,
          height: 772,
          child: Stack(
            children: [
              const Positioned.fill(
                child: CustomPaint(painter: _CityPainter()),
              ),
              if (showGas) ...[
                _station(
                  52,
                  196,
                  Icons.local_gas_station_rounded,
                  C.gas,
                  'АЗС',
                ),
                _station(
                  318,
                  320,
                  Icons.local_gas_station_rounded,
                  C.gas,
                  'АЗС',
                ),
              ],
              if (showChargers)
                _station(300, 180, Icons.bolt_rounded, C.ev, 'Зарядка'),
              Positioned(
                left: 120,
                width: 190,
                top: 236,
                child: Center(child: _ParkingPin(onTap: onParkingTap)),
              ),
            ],
          ),
        ),
      ),
      Positioned(
        left: 12,
        bottom: 12,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: C.bg.withValues(alpha: .8),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            'Схема вместо карты 2ГИС',
            style: body(11, color: C.muted),
          ),
        ),
      ),
    ],
  );

  Widget _station(
    double x,
    double y,
    IconData icon,
    Color color,
    String label,
  ) => Positioned(
    left: x,
    top: y,
    child: Semantics(
      label: label,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: C.card,
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 2),
        ),
        child: Icon(icon, size: 16, color: color),
      ),
    ),
  );
}

/// The parking pin on both maps: grey when it is unknown how many spaces are
/// free, red when none is.
Color parkingPinColor({required bool stale, required int free}) => stale
    ? const Color(0xFF4A5068)
    : free == 0
    ? const Color(0xFFB5483A)
    : C.accent;

class _ParkingPin extends StatelessWidget {
  const _ParkingPin({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final stale = app.stale;
    final free = app.count(SpaceStatus.free);
    final color = parkingPinColor(stale: stale, free: free);
    return Semantics(
      button: true,
      label: stale
          ? 'Парковка: неизвестно, сколько мест свободно'
          : 'Парковка: свободно $free',
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('parking-pin'),
        onTap: onTap,
        child: Column(
          children: [
            Container(
              height: 44,
              padding: const EdgeInsets.fromLTRB(7, 0, 13, 0),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: .55),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 7,
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      'P',
                      textScaler: TextScaler.noScaling,
                      style: display(14, color: color),
                    ),
                  ),
                  Text(
                    stale ? '?' : '$free',
                    textScaler: TextScaler.noScaling,
                    style: display(17, color: Colors.white),
                  ),
                ],
              ),
            ),
            CustomPaint(size: const Size(16, 9), painter: _TipPainter(color)),
          ],
        ),
      ),
    );
  }
}

class _TipPainter extends CustomPainter {
  const _TipPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    Path()
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close(),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_TipPainter old) => old.color != color;
}

class _CityPainter extends CustomPainter {
  const _CityPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint();
    canvas
      ..drawRect(Offset.zero & size, fill..color = const Color(0xFF0F1426))
      ..drawPath(
        Path()
          ..moveTo(0, 520)
          ..cubicTo(90, 480, 170, 560, 270, 520)
          ..quadraticBezierTo(370, 470, 390, 480)
          ..lineTo(390, 560)
          ..cubicTo(320, 560, 260, 610, 170, 590)
          ..quadraticBezierTo(50, 560, 0, 600)
          ..close(),
        fill..color = const Color(0xFF0E2440),
      )
      ..drawPath(
        Path()..addPolygon(const [
          Offset(20, 60),
          Offset(120, 40),
          Offset(150, 150),
          Offset(40, 170),
        ], true),
        fill..color = const Color(0xFF11261F),
      );

    final small = Paint()
      ..color = const Color(0xFF1A2140)
      ..strokeWidth = 5;
    final large = Paint()
      ..color = const Color(0xFF262E52)
      ..strokeWidth = 12;
    canvas
      ..drawLine(const Offset(0, 120), const Offset(390, 90), small)
      ..drawLine(const Offset(0, 410), const Offset(390, 380), small)
      ..drawLine(const Offset(90, 0), const Offset(60, 772), small)
      ..drawLine(const Offset(330, 0), const Offset(350, 772), small)
      ..drawLine(const Offset(0, 660), const Offset(390, 640), small)
      ..drawLine(const Offset(250, -10), const Offset(170, 790), large)
      ..drawLine(const Offset(-10, 270), const Offset(400, 245), large);

    fill.color = const Color(0xFF161C34);
    for (final (x, y, w, h) in const [
      (110.0, 140.0, 46.0, 34.0),
      (112.0, 186.0, 40.0, 50.0),
      (270.0, 140.0, 44.0, 60.0),
      (268.0, 290.0, 52.0, 70.0),
      (100.0, 295.0, 50.0, 40.0),
      (104.0, 345.0, 46.0, 40.0),
      (268.0, 420.0, 46.0, 44.0),
      (10.0, 430.0, 40.0, 40.0),
      (10.0, 300.0, 40.0, 80.0),
      (360.0, 290.0, 40.0, 60.0),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, w, h),
          const Radius.circular(4),
        ),
        fill,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(184, 290, 62, 64),
        const Radius.circular(6),
      ),
      fill..color = const Color(0xFF1E2550),
    );

    // The driver.
    const me = Offset(140, 430);
    canvas
      ..drawCircle(me, 18, fill..color = C.accentLight.withValues(alpha: .18))
      ..drawCircle(me, 8.5, fill..color = Colors.white)
      ..drawCircle(me, 6, fill..color = C.accentLight);
  }

  @override
  bool shouldRepaint(_CityPainter old) => false;
}
