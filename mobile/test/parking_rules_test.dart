import 'package:flutter_test/flutter_test.dart';
import 'package:parkit/format.dart';
import 'package:parkit/models.dart';
import 'package:parkit/parking_rules.dart';

void main() {
  const tariff = Tariff(pricePerHour: 500, graceMinutes: 15);
  const limit = Duration(seconds: 30);
  final now = DateTime.utc(2026, 12, 24, 10);

  test('amount follows the rounding rule', () {
    const expected = {
      0: 0, 10: 0, 15: 0, 16: 500, 45: 500, 60: 500, 75: 500, 76: 1000, //
      130: 1000, 185: 1500,
    };
    expected.forEach((minutes, amount) {
      expect(
        amountFor(Duration(minutes: minutes), tariff),
        amount,
        reason: '$minutes min',
      );
    });
  });

  group('displayed status', () {
    SpaceStatus show(
      SpaceStatus status, {
      int age = 0,
      int heartbeatAge = 0,
      StateSource source = StateSource.camera,
    }) => displayedStatus(
      SpaceReading(
        status: status,
        source: source,
        stateTime: now.subtract(Duration(seconds: age)),
      ),
      StatesUpdate(
        updatedAt: now.subtract(Duration(seconds: heartbeatAge)),
        readings: const {},
      ),
      now,
      limit,
    );

    test('is shown up to 30 seconds and is unknown after that', () {
      expect(show(SpaceStatus.free, age: 30), SpaceStatus.free);
      expect(show(SpaceStatus.free, age: 31), SpaceStatus.unknown);
      expect(show(SpaceStatus.occupied, age: 31), SpaceStatus.unknown);
      expect(show(SpaceStatus.free, heartbeatAge: 31), SpaceStatus.unknown);
    });

    test('an operator correction does not expire by its own time', () {
      expect(
        show(SpaceStatus.free, age: 600, source: StateSource.operator),
        SpaceStatus.free,
      );
    });

    test('a closure stays visible', () {
      expect(
        show(SpaceStatus.unavailable, age: 600, heartbeatAge: 600),
        SpaceStatus.unavailable,
      );
    });
  });

  test('nearest space is free, closest, then lowest number', () {
    Space space(int id, int distance) => Space(
      id: id,
      label: '$id',
      x: 0,
      y: 0,
      distanceFromEntranceM: distance,
    );
    final spaces = [space(1, 5), space(12, 9), space(2, 9), space(3, 20)];
    Space? nearest(Map<int, SpaceStatus> s) => nearestFreeSpace(spaces, s);

    expect(
      nearest({
        1: SpaceStatus.unknown,
        12: SpaceStatus.free,
        2: SpaceStatus.free,
        3: SpaceStatus.free,
      })?.id,
      2,
    );
    expect(nearest({for (final s in spaces) s.id: SpaceStatus.unknown}), null);
  });

  test('plates and phones are normalized', () {
    expect(normalizePlate('777 aba 01'), '777ABA01');
    expect(normalizePlate('777 АВА 01'), '777ABA01'); // Cyrillic letters
    expect(normalizePlate('77 ABA 01'), null);
    expect(formatPlate('777ABA01'), '777 ABA 01');
    expect(normalizePhone('+7 701 123 45 67'), '+77011234567');
    expect(normalizePhone('8 (701) 123-45-67'), '+77011234567');
    expect(normalizePhone('+7 701'), null);
  });
}
