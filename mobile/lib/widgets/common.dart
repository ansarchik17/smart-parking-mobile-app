import 'dart:ui' show PathMetric;

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../data/parkit_api.dart';
import '../format.dart';
import '../theme.dart';

/// Runs an action and shows its error, if any, to the driver.
Future<bool> runAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    return true;
  } catch (error) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            error is ApiException
                ? error.message
                : 'Не получилось. Проверьте интернет и попробуйте ещё раз.',
          ),
        ),
      );
    return false;
  }
}

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.highlighted = false,
  });

  final Widget child;
  final EdgeInsets padding;
  final bool highlighted;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(
      color: C.card,
      gradient: highlighted
          ? const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [C.cardTop, C.card],
            )
          : null,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: C.line),
    ),
    child: child,
  );
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(56),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      backgroundColor: C.accent,
      foregroundColor: Colors.white,
      disabledBackgroundColor: C.raised,
      disabledForegroundColor: C.muted,
      textStyle: body(15.5, weight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 8,
      children: [
        if (icon != null) Icon(icon, size: 20),
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    ),
  );
}

class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(56),
      backgroundColor: C.raised,
      foregroundColor: C.text,
      side: const BorderSide(color: Color(0xFF2F3656)),
      textStyle: body(16, weight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    child: Text(label, textAlign: TextAlign.center),
  );
}

/// A dashed button that imitates a camera event. Absent with a real backend.
class DemoButton extends StatelessWidget {
  const DemoButton({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: const DashedBorder(color: Color(0xFF6A7194), radius: 14),
    child: TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        foregroundColor: const Color(0xFFC3C7D3),
        textStyle: body(14, weight: FontWeight.w500),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Text('Демо: $label', textAlign: TextAlign.center),
    ),
  );
}

class DashedBorder extends CustomPainter {
  const DashedBorder({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(.75),
          Radius.circular(radius),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final PathMetric metric in outline.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 7) {
        canvas.drawPath(metric.extractPath(d, d + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(DashedBorder old) =>
      old.color != color || old.radius != radius;
}

class BackHeader extends StatelessWidget {
  const BackHeader({
    super.key,
    required this.title,
    required this.onBack,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final VoidCallback onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 12,
    children: [
      IconButton(
        onPressed: onBack,
        tooltip: 'Назад',
        icon: const Icon(Icons.chevron_left_rounded, color: C.text),
        style: IconButton.styleFrom(
          fixedSize: const Size(44, 44),
          backgroundColor: C.card,
          side: const BorderSide(color: C.line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: body(17, weight: FontWeight.w600)),
            if (subtitle != null)
              Text(subtitle!, style: body(13, color: C.muted)),
          ],
        ),
      ),
      ?trailing,
    ],
  );
}

class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.last = false});

  final String label;
  final Widget value;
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
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      spacing: 12,
      children: [
        Flexible(
          child: Text(label, style: body(15, color: C.muted)),
        ),
        Flexible(
          child: DefaultTextStyle.merge(
            style: body(15, weight: FontWeight.w600),
            textAlign: TextAlign.right,
            child: value,
          ),
        ),
      ],
    ),
  );
}

class PlateBadge extends StatelessWidget {
  const PlateBadge(this.plate, {super.key});

  final String plate;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      border: Border.all(color: C.text, width: 1.5),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(formatPlate(plate), style: body(14, weight: FontWeight.w700)),
  );
}

/// Dot and age of the newest camera data.
class FreshnessLabel extends StatelessWidget {
  const FreshnessLabel({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final updated = app.updatedAt;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: app.stale ? C.warn : C.free,
          ),
        ),
        Text(
          updated == null
              ? 'нет данных'
              : formatAge(app.now.difference(updated)),
          style: body(12, color: app.stale ? const Color(0xFFFFB38A) : C.muted),
        ),
      ],
    );
  }
}
