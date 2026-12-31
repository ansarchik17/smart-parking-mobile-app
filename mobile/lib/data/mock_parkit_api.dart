import 'dart:async';
import 'dart:math';

import '../models.dart';
import '../parking_rules.dart';
import 'location.dart';
import 'parkit_api.dart';

/// In-memory backend with one parking of 20 spaces, and a phone that is
/// [startDistanceM] from it. Data is lost on restart.
class MockParkitApi implements ParkitApi, DemoControls, LocationSource {
  MockParkitApi({DateTime Function()? clock}) : _clock = clock ?? DateTime.now {
    _heartbeat = Timer.periodic(observationInterval, (_) => _observe());
    _observe();
    placeDriver(startDistanceM);
  }

  static const observationInterval = Duration(seconds: 5);
  static const startDistanceM = 350.0;
  static const _parkingId = 1;
  static const _tariff = Tariff(pricePerHour: 500, graceMinutes: 15);

  /// The same place as in the backend's seed data.
  static const _location = GeoPoint(51.1283, 71.4305);

  final DateTime Function() _clock;
  Duration _clockOffset = Duration.zero;
  late final Timer _heartbeat;

  final _states = StreamController<StatesUpdate>.broadcast();
  final _sessions = StreamController<ParkingSession?>.broadcast();
  StatesUpdate? _lastUpdate;

  static final List<Space> _layout = [
    for (final (row, y) in const [('A', 0.0), ('B', 122.0)])
      for (var i = 0; i < 10; i++)
        Space(
          id: (row == 'A' ? 1 : 11) + i,
          label: '$row${i + 1}',
          x: 1 + i * 34,
          y: y,
          distanceFromEntranceM: (6 + i * 3.4).round(),
        ),
  ];

  static const _closedSpace = 5; // A5
  static const _unseenSpace = 10; // A10
  final Set<int> _occupied = {1, 4, 8, 11, 13, 16};

  bool _cameraOffline = false;
  bool _noFreeSpaces = false;
  EntryMode _entryMode = EntryMode.plate;

  String? _pendingPhone;
  Driver? _driver;
  ParkingSession? _session;
  PaymentAttempt? _pendingAttempt;
  int _nextId = 381;
  final List<ParkingSession> _history = [];

  @override
  DateTime now() => _clock().add(_clockOffset);

  // Availability

  void _observe() {
    if (_cameraOffline) return;
    final time = now();
    _publish(
      StatesUpdate(
        updatedAt: time,
        readings: {
          for (final space in _layout) space.id: _reading(space.id, time),
        },
      ),
    );
  }

  SpaceReading _reading(int id, DateTime time) {
    if (id == _closedSpace) {
      return SpaceReading(
        status: SpaceStatus.unavailable,
        stateTime: time,
        source: StateSource.operator,
        reason: 'Уборка снега',
      );
    }
    if (id == _unseenSpace) {
      return SpaceReading(
        status: SpaceStatus.unknown,
        stateTime: time,
        source: StateSource.system,
      );
    }
    return SpaceReading(
      status: _noFreeSpaces || _occupied.contains(id)
          ? SpaceStatus.occupied
          : SpaceStatus.free,
      stateTime: time,
    );
  }

  void _publish(StatesUpdate update) {
    _lastUpdate = update;
    _states.add(update);
  }

  @override
  Future<List<Parking>> getParkings() async => [
    Parking(
      id: _parkingId,
      name: 'Пилотная парковка',
      location: _location,
      entryMode: _entryMode,
      tariff: _tariff,
    ),
  ];

  @override
  Future<List<Space>> getLayout(int parkingId) async => _layout;

  @override
  Stream<StatesUpdate> watchStates(int parkingId) async* {
    if (_lastUpdate case final last?) yield last;
    yield* _states.stream;
  }

  // Account

  @override
  Future<void> requestSmsCode(String phone) async => _pendingPhone = phone;

  @override
  Future<Driver> verifySmsCode(String phone, String code) async {
    if (phone != _pendingPhone || code != smsCode) {
      throw const ApiException(
        'Неверный код. Проверьте SMS и введите ещё раз.',
      );
    }
    if (_history.isEmpty) _seedHistory();
    return _driver = Driver(phone: phone);
  }

  @override
  Future<Driver> addVehicle(String plate) async =>
      _driver = Driver(phone: _requireDriver().phone, plate: plate);

  /// Demo data lives in memory, so there is no sign-in to restore.
  @override
  Future<Driver?> restoreSignIn() async => null;

  @override
  Future<void> signOut() async {
    if (_hasActiveSession) {
      throw const ApiException('Сначала завершите стоянку.');
    }
    _driver = null;
    _history.clear();
    _setSession(null);
  }

  Driver _requireDriver() =>
      _driver ?? (throw const ApiException('Сначала войдите по номеру.'));

  void _seedHistory() {
    for (final (daysAgo, minutes) in const [(4, 130), (6, 45), (9, 185)]) {
      final entry = now().subtract(Duration(days: daysAgo, hours: 3));
      final duration = Duration(minutes: minutes);
      _history.add(
        ParkingSession(
          id: _nextId++,
          plate: '',
          entryMode: EntryMode.plate,
          entryAt: entry,
          exitAt: entry.add(duration),
          tariff: _tariff,
          amount: amountFor(duration, _tariff),
          state: SessionState.closed,
        ),
      );
    }
  }

  @override
  Future<List<ParkingSession>> getHistory() async => List.of(_history);

  // Session

  bool get _hasActiveSession =>
      _session != null &&
      _session!.state != SessionState.paid &&
      _session!.state != SessionState.closed;

  void _setSession(ParkingSession? session) {
    _session = session;
    _sessions.add(session);
  }

  @override
  Stream<ParkingSession?> watchSession() async* {
    yield _session;
    yield* _sessions.stream;
  }

  @override
  Future<void> checkIn(int parkingId) async => _openSession(EntryMode.app);

  void _openSession(EntryMode mode) {
    final plate = _requireDriver().plate;
    if (plate == null) throw const ApiException('Добавьте номер машины.');
    if (_hasActiveSession) return;
    _setSession(
      ParkingSession(
        id: _nextId++,
        plate: plate,
        entryMode: mode,
        entryAt: now(),
        tariff: _tariff,
        state: SessionState.open,
      ),
    );
  }

  @override
  Future<void> checkOut(int sessionId) async => _recordExit();

  void _recordExit() {
    final session = _session;
    if (session == null || session.state != SessionState.open) return;
    final exitAt = now();
    final amount = amountFor(
      exitAt.difference(session.entryAt),
      session.tariff,
    );
    final ended = session.copyWith(
      exitAt: exitAt,
      amount: amount,
      state: amount == 0 ? SessionState.paid : SessionState.awaitingPayment,
    );
    if (ended.state == SessionState.paid) _history.insert(0, ended);
    _setSession(ended);
  }

  // Payment

  @override
  Future<PaymentAttempt> startPayment(int sessionId) async {
    final session = _session;
    if (session == null || session.id != sessionId) {
      throw const ApiException('Сессия не найдена.');
    }
    if (session.state != SessionState.awaitingPayment &&
        session.state != SessionState.paymentFailed) {
      throw const ApiException('Эта стоянка уже оплачена.');
    }
    return _pendingAttempt ??= PaymentAttempt(
      id: _nextId++,
      sessionId: sessionId,
      amount: session.amount!,
    );
  }

  @override
  void finishPayment(int attemptId, {required bool success}) {
    // A duplicated webhook finds no pending attempt and is ignored.
    if (_pendingAttempt?.id != attemptId) return;
    _pendingAttempt = null;
    final result = _session!.copyWith(
      state: success ? SessionState.paid : SessionState.paymentFailed,
    );
    if (success) _history.insert(0, result);
    _setSession(result);
  }

  // Phone location: always allowed in the demo.

  final _fixes = StreamController<LocationFix>.broadcast();
  late LocationFix _fix;

  @override
  Future<LocationAccess> check() async => LocationAccess.granted;

  @override
  Future<LocationAccess> request() async => LocationAccess.granted;

  @override
  Stream<LocationFix> watch() async* {
    yield _fix;
    yield* _fixes.stream;
  }

  @override
  Future<void> openSettings(LocationAccess access) async {}

  // Demo

  @override
  void placeDriver(double distanceM) {
    // Due north: along a meridian the distance is the latitude difference.
    final degrees = distanceM / earthRadiusM * 180 / pi;
    _fix = LocationFix(
      GeoPoint(_location.lat + degrees, _location.lon),
      accuracyM: 10,
    );
    _fixes.add(_fix);
  }

  @override
  String get smsCode => '1234';

  @override
  bool get cameraOffline => _cameraOffline;

  @override
  set cameraOffline(bool value) {
    _cameraOffline = value;
    if (!value) return _observe();
    // Pretend the camera stopped 45 seconds ago, so there is nothing to wait for.
    final time = now().subtract(const Duration(seconds: 45));
    _publish(
      StatesUpdate(
        updatedAt: time,
        readings: {
          for (final space in _layout) space.id: _reading(space.id, time),
        },
      ),
    );
  }

  @override
  bool get noFreeSpaces => _noFreeSpaces;

  @override
  set noFreeSpaces(bool value) {
    _noFreeSpaces = value;
    _observe();
  }

  @override
  EntryMode get entryMode => _entryMode;

  @override
  set entryMode(EntryMode value) => _entryMode = value;

  @override
  void occupySpace(int spaceId) {
    _occupied.add(spaceId);
    _observe();
  }

  @override
  void entryCameraReadsPlate() => _openSession(EntryMode.plate);

  @override
  void exitCameraReadsPlate() => _recordExit();

  @override
  void setParkedDuration(Duration duration) {
    final session = _session;
    if (session == null) return;
    _clockOffset += session.entryAt.add(duration).difference(now());
    _observe();
  }

  @override
  void dispose() {
    _heartbeat.cancel();
    _states.close();
    _sessions.close();
    _fixes.close();
  }
}
