import 'dart:math';

String formatMoney(int amount) {
  final digits = amount.toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write('\u00A0');
    out.write(digits[i]);
  }
  return '$out\u00A0₸';
}

String _two(int n) => n.toString().padLeft(2, '0');

String formatTime(DateTime time) {
  final t = time.toLocal();
  return '${_two(t.hour)}:${_two(t.minute)}';
}

const _months = [
  'янв', 'фев', 'мар', 'апр', 'мая', 'июн', //
  'июл', 'авг', 'сен', 'окт', 'ноя', 'дек',
];

String formatDay(DateTime time) {
  final t = time.toLocal();
  return '${t.day} ${_months[t.month - 1]}';
}

String formatDuration(Duration d) {
  final hours = d.inHours, minutes = d.inMinutes % 60;
  return hours == 0 ? '$minutes мин' : '$hours ч $minutes мин';
}

/// Time on the road, in whole minutes up: `4 мин`, `1 ч 5 мин`.
String formatDriveTime(Duration d) =>
    formatDuration(Duration(minutes: max(1, (d.inSeconds / 60).ceil())));

String formatTimer(Duration d) {
  final safe = d.isNegative ? Duration.zero : d;
  return '${safe.inHours}:${_two(safe.inMinutes % 60)}:${_two(safe.inSeconds % 60)}';
}

/// Age of the data: seconds up to a minute and a half, then minutes and hours.
String formatAge(Duration d) {
  final s = d.isNegative ? 0 : d.inSeconds;
  if (s < 90) return '$s с назад';
  if (s < 5400) return '${s ~/ 60} мин назад';
  return '${s ~/ 3600} ч назад';
}

/// `350 м`, `1,2 км`, `15 км`.
String formatDistance(double meters) {
  if (meters < 999.5) return '${meters.round()}\u00A0м';
  final km = meters / 1000;
  final text = km < 9.95
      ? km.toStringAsFixed(1).replaceFirst('.', ',')
      : km.round().toString();
  return '$text\u00A0км';
}

/// `777ABA01` becomes `777 ABA 01`.
String formatPlate(String plate) => plate.length < 7
    ? plate
    : '${plate.substring(0, 3)} ${plate.substring(3, plate.length - 2)} '
          '${plate.substring(plate.length - 2)}';

/// `+77011234567` becomes `+7 701 123 45 67`.
String formatPhone(String p) => p.length != 12
    ? p
    : '${p.substring(0, 2)} ${p.substring(2, 5)} ${p.substring(5, 8)} '
          '${p.substring(8, 10)} ${p.substring(10)}';

/// Russian plural: 1 час, 2 часа, 5 часов.
String plural(int n, String one, String few, String many) {
  final a = n % 10, b = n % 100;
  if (a == 1 && b != 11) return one;
  if (a >= 2 && a <= 4 && (b < 12 || b > 14)) return few;
  return many;
}
