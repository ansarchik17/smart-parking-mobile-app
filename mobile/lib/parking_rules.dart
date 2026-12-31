import 'dart:math';

import 'models.dart';

/// Pure rules from the requirements. No Flutter code, so they are easy to test.

bool isStale(DateTime? time, DateTime now, Duration limit) =>
    time == null || now.difference(time) > limit;

/// The state to show right now. The app applies the freshness limit itself, so
/// old data is never shown as current even without a network (FR-08, FR-11).
SpaceStatus displayedStatus(
  SpaceReading? reading,
  StatesUpdate update,
  DateTime now,
  Duration limit,
) {
  if (reading == null) return SpaceStatus.unknown;
  // A closure is an operator decision and does not depend on the camera.
  if (reading.status == SpaceStatus.unavailable) return SpaceStatus.unavailable;
  if (isStale(update.updatedAt, now, limit)) return SpaceStatus.unknown;
  // An operator's correction keeps its original time, so only camera
  // observations expire on their own.
  if (reading.source == StateSource.camera &&
      isStale(reading.stateTime, now, limit)) {
    return SpaceStatus.unknown;
  }
  return reading.status;
}

/// The nearest Free space; ties go to the lower number (architecture, 6.5).
Space? nearestFreeSpace(
  Iterable<Space> spaces,
  Map<int, SpaceStatus> statuses,
) {
  Space? best;
  for (final space in spaces) {
    if (statuses[space.id] != SpaceStatus.free) continue;
    if (best == null ||
        space.distanceFromEntranceM < best.distanceFromEntranceM ||
        (space.distanceFromEntranceM == best.distanceFromEntranceM &&
            space.id < best.id)) {
      best = space;
    }
  }
  return best;
}

int billableHours(Duration duration, Tariff tariff) {
  final minutes = duration.isNegative ? 0 : duration.inMinutes;
  final hours = minutes ~/ 60;
  return minutes % 60 <= tariff.graceMinutes ? hours : hours + 1;
}

/// Requirements, section 3.5: 2 h 10 min at 500 per hour is 1000.
int amountFor(Duration duration, Tariff tariff) =>
    billableHours(duration, tariff) * tariff.pricePerHour;

/// Check-in from the app is allowed only this close to the parking (FR-19).
const checkInRadiusM = 200.0;

const earthRadiusM = 6371000.0;

/// Distance along the Earth's surface in meters (haversine formula).
double distanceM(GeoPoint a, GeoPoint b) {
  double rad(double degrees) => degrees * pi / 180;
  final dLat = rad(b.lat - a.lat), dLon = rad(b.lon - a.lon);
  final h =
      pow(sin(dLat / 2), 2) +
      cos(rad(a.lat)) * cos(rad(b.lat)) * pow(sin(dLon / 2), 2);
  return 2 * earthRadiusM * asin(sqrt(h));
}

/// Whether a position with error up to [accuracyM] shows the driver close
/// enough to check in. A rough position, for example from cell towers only,
/// cannot tell 200 m from 2 km, so it does not count.
bool closeEnoughToCheckIn(double distanceM, double accuracyM) =>
    distanceM <= checkInRadiusM && accuracyM <= checkInRadiusM;

const _cyrillicLookalikes = {
  'А': 'A', 'В': 'B', 'С': 'C', 'Е': 'E', 'Н': 'H', 'К': 'K', //
  'М': 'M', 'О': 'O', 'Р': 'P', 'Т': 'T', 'Х': 'X', 'У': 'Y',
};

/// Returns a plate like `777ABA01`, or null if the text is not a Kazakhstani
/// plate. Letters typed on a Russian keyboard are converted to Latin ones.
String? normalizePlate(String input) {
  final plate = input
      .toUpperCase()
      .replaceAll(RegExp(r'[\s-]'), '')
      .split('')
      .map((c) => _cyrillicLookalikes[c] ?? c)
      .join();
  return RegExp(r'^\d{3}[A-Z]{2,3}\d{2}$').hasMatch(plate) ? plate : null;
}

/// Returns `+7XXXXXXXXXX`, or null if the number is incomplete.
String? normalizePhone(String input) {
  var digits = input.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 11 && (digits[0] == '7' || digits[0] == '8')) {
    digits = digits.substring(1);
  }
  return digits.length == 10 && digits[0] == '7' ? '+7$digits' : null;
}
