import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../format.dart';
import '../models.dart';
import '../theme.dart';
import 'common.dart';

const _spaceSize = Size(32, 54);
const _planSize = Size(342, 176);

String statusName(SpaceStatus status) => switch (status) {
  SpaceStatus.free => 'свободно',
  SpaceStatus.occupied => 'занято',
  SpaceStatus.unavailable => 'недоступно',
  SpaceStatus.unknown => 'неизвестно',
};

/// Plan of the parking. States differ in color and in shape (FR-06).
class Schematic extends StatelessWidget {
  const Schematic({super.key, this.target});

  /// The space the route leads to.
  final Space? target;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox.fromSize(
        size: _planSize,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 60,
              height: 56,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF10142A),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
            Positioned(
              left: 6,
              top: target == null ? 81 : 63,
              child: Text(
                'ВЪЕЗД →',
                style: body(10, weight: FontWeight.w700, color: C.muted),
              ),
            ),
            for (final space in app.spaces)
              Positioned(
                left: space.x,
                top: space.y,
                width: _spaceSize.width,
                height: _spaceSize.height,
                child: _SpaceTile(
                  space: space,
                  status: app.statusOf(space),
                  isTarget: space.id == target?.id,
                ),
              ),
            if (target case final space?)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: _RoutePainter(space)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SpaceTile extends StatelessWidget {
  const _SpaceTile({
    required this.space,
    required this.status,
    required this.isTarget,
  });

  final Space space;
  final SpaceStatus status;
  final bool isTarget;

  @override
  Widget build(BuildContext context) {
    final color = isTarget
        ? C.bg
        : switch (status) {
            SpaceStatus.free => C.free,
            SpaceStatus.unknown => const Color(0xFFC3C7D3),
            _ => C.muted,
          };
    return Semantics(
      button: true,
      label: '${space.label}: ${statusName(status)}',
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('space-${space.label}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _showDetails(context, space),
        child: SpaceBox(
          status: status,
          isTarget: isTarget,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                Text(
                  space.label,
                  textScaler: TextScaler.noScaling,
                  style: body(9.5, weight: FontWeight.w700, color: color),
                ),
                Expanded(
                  child: Center(
                    child: switch (status) {
                      SpaceStatus.occupied => const CustomPaint(
                        size: Size(18, 28),
                        painter: _CarPainter(),
                      ),
                      SpaceStatus.unavailable => Icon(
                        Icons.lock_rounded,
                        size: 14,
                        color: color,
                      ),
                      SpaceStatus.unknown => Text(
                        '?',
                        textScaler: TextScaler.noScaling,
                        style: body(16, weight: FontWeight.w700, color: color),
                      ),
                      SpaceStatus.free => null,
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showDetails(BuildContext context, Space space) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        final app = AppScope.of(context);
        final status = app.statusOf(space);
        final reading = app.readingOf(space);
        final reason = status == SpaceStatus.unavailable
            ? reading?.reason
            : null;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Место ${space.label}', style: display(22)),
                const SizedBox(height: 8),
                InfoRow('Состояние', Text(statusName(status))),
                if (reason != null) InfoRow('Причина', Text(reason)),
                InfoRow(
                  'Последние данные',
                  Text(
                    reading == null
                        ? 'нет'
                        : formatAge(app.now.difference(reading.stateTime)),
                  ),
                ),
                InfoRow(
                  'От въезда',
                  Text('${space.distanceFromEntranceM} м'),
                  last: true,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Background of a space. Also used, small, in the legend and the summary bar.
class SpaceBox extends StatelessWidget {
  const SpaceBox({
    super.key,
    required this.status,
    this.isTarget = false,
    this.radius = 7,
    this.child,
  });

  final SpaceStatus status;
  final bool isTarget;
  final double radius;
  final Widget? child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _SpacePainter(status, isTarget, radius),
    child: child ?? const SizedBox.expand(),
  );
}

class _SpacePainter extends CustomPainter {
  const _SpacePainter(this.status, this.isTarget, this.radius);

  final SpaceStatus status;
  final bool isTarget;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final fill = Paint();
    if (isTarget) {
      canvas
        ..drawRRect(
          box.inflate(6),
          Paint()
            ..color = C.accentLight.withValues(alpha: .6)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
        )
        ..drawRRect(box.inflate(4), fill..color = C.accentLight)
        ..drawRRect(box.inflate(2), fill..color = C.bg)
        ..drawRRect(box, fill..color = C.free);
      return;
    }
    switch (status) {
      case SpaceStatus.free:
        canvas
          ..drawRRect(box, fill..color = C.free.withValues(alpha: .18))
          ..drawRRect(box.deflate(.75), _stroke(C.free, 1.5));
      case SpaceStatus.occupied:
        canvas
          ..drawRRect(box, fill..color = const Color(0xFF272E4A))
          ..drawRRect(box.deflate(.5), _stroke(const Color(0xFF3A4160), 1));
      case SpaceStatus.unavailable:
        canvas
          ..save()
          ..clipRRect(box)
          ..drawRRect(box, fill..color = C.card);
        final stripe = _stroke(const Color(0xFF3A4160), 4);
        for (var x = -size.height; x < size.width; x += 10) {
          canvas.drawLine(
            Offset(x, size.height),
            Offset(x + size.height, 0),
            stripe,
          );
        }
        canvas.restore();
      case SpaceStatus.unknown:
        DashedBorder(color: C.unknown, radius: radius).paint(canvas, size);
    }
  }

  static Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width;

  @override
  bool shouldRepaint(_SpacePainter old) =>
      old.status != status || old.isTarget != isTarget;
}

class _CarPainter extends CustomPainter {
  const _CarPainter();

  @override
  void paint(Canvas canvas, Size size) {
    void rect(double x, double y, double w, double h, double r, Color color) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h),
            Radius.circular(r),
          ),
          Paint()..color = color,
        );
    rect(1, 0, 16, 28, 6, const Color(0xFF7A82A6));
    rect(3.5, 5, 11, 6, 2, C.raised);
    rect(3.5, 19, 11, 4, 1.5, C.raised);
  }

  @override
  bool shouldRepaint(_CarPainter old) => false;
}

/// Path from the entrance along the lane to the target.
class _RoutePainter extends CustomPainter {
  const _RoutePainter(this.target);

  final Space target;

  @override
  void paint(Canvas canvas, Size size) {
    const laneY = 88.0;
    final x = target.x + _spaceSize.width / 2;
    final endY = target.y < laneY
        ? target.y + _spaceSize.height + 6
        : target.y - 6;
    canvas
      ..drawPath(
        Path()
          ..moveTo(6, laneY)
          ..lineTo(x, laneY)
          ..lineTo(x, endY),
        Paint()
          ..color = C.accentLight
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..drawCircle(const Offset(6, laneY), 6, Paint()..color = C.accentLight)
      ..drawCircle(const Offset(6, laneY), 4, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_RoutePainter old) => old.target.id != target.id;
}

class SchematicLegend extends StatelessWidget {
  const SchematicLegend({super.key});

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 14,
    runSpacing: 6,
    children: [
      for (final status in SpaceStatus.values)
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            SizedBox(
              width: 10,
              height: 14,
              child: SpaceBox(status: status, radius: 3),
            ),
            Text(statusName(status), style: body(12, color: C.muted)),
          ],
        ),
    ],
  );
}
