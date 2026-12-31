/// The four states a driver can see (requirements, section 3.1).
enum SpaceStatus { free, occupied, unavailable, unknown }

/// Who set the state (architecture, section 6.1).
enum StateSource { camera, operator, system }

/// How entry and exit are recorded. A site setting, not a code change.
enum EntryMode { plate, app }

class Tariff {
  const Tariff({required this.pricePerHour, required this.graceMinutes});

  final int pricePerHour;

  /// A remainder up to this many minutes is not charged.
  final int graceMinutes;
}

/// A point on the Earth, in degrees.
class GeoPoint {
  const GeoPoint(this.lat, this.lon);

  final double lat;
  final double lon;
}

class Parking {
  const Parking({
    required this.id,
    required this.name,
    required this.location,
    required this.entryMode,
    required this.tariff,
    this.freshnessLimit = const Duration(seconds: 30),
  });

  final int id;
  final String name;

  /// The point of the parking on the map. Distances are measured to it.
  final GeoPoint location;
  final EntryMode entryMode;
  final Tariff tariff;
  final Duration freshnessLimit;
}

/// One space of the layout. [x] and [y] are positions on the schematic.
class Space {
  const Space({
    required this.id,
    required this.label,
    required this.x,
    required this.y,
    required this.distanceFromEntranceM,
  });

  final int id;
  final String label;
  final double x;
  final double y;
  final int distanceFromEntranceM;
}

/// The last state the backend sent for a space.
class SpaceReading {
  const SpaceReading({
    required this.status,
    required this.stateTime,
    this.source = StateSource.camera,
    this.reason,
  });

  final SpaceStatus status;

  /// Null if the space has never been observed.
  final DateTime? stateTime;
  final StateSource source;

  /// For a closure, the text entered by the operator. For an unknown state it
  /// may be a technical code, which is not shown.
  final String? reason;
}

class StatesUpdate {
  const StatesUpdate({required this.updatedAt, required this.readings});

  /// Newest heartbeat from the edge device. Null if there was none yet.
  final DateTime? updatedAt;
  final Map<int, SpaceReading> readings;
}

/// Architecture, section 7.1.
enum SessionState {
  open,
  awaitingPayment,
  paid,
  paymentFailed,
  needsReview,
  closed,
}

class ParkingSession {
  const ParkingSession({
    required this.id,
    required this.plate,
    required this.entryMode,
    required this.entryAt,
    required this.tariff,
    required this.state,
    this.exitAt,
    this.amount,
  });

  final int id;
  final String plate;
  final EntryMode entryMode;
  final DateTime entryAt;

  /// Fixed at entry, so later tariff changes do not affect this session.
  final Tariff tariff;
  final SessionState state;
  final DateTime? exitAt;

  /// Calculated once by the backend at exit.
  final int? amount;

  ParkingSession copyWith({
    SessionState? state,
    DateTime? exitAt,
    int? amount,
  }) => ParkingSession(
    id: id,
    plate: plate,
    entryMode: entryMode,
    entryAt: entryAt,
    tariff: tariff,
    state: state ?? this.state,
    exitAt: exitAt ?? this.exitAt,
    amount: amount ?? this.amount,
  );
}

class Driver {
  const Driver({required this.phone, this.plate});

  final String phone;
  final String? plate;
}

/// A started payment attempt. It never holds card data (NFR-07): the driver
/// enters the card on the provider's page.
class PaymentAttempt {
  const PaymentAttempt({
    required this.id,
    required this.sessionId,
    required this.amount,
    this.url,
  });

  final int id;
  final int sessionId;
  final int amount;

  /// The provider's page. Null in the demo, which shows its own page.
  final Uri? url;
}
