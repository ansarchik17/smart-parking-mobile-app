import 'dart:async';

import 'package:flutter/widgets.dart';

import 'data/parkit_api.dart';
import 'models.dart';
import 'parking_rules.dart';

enum AppTab { map, session, profile }

enum MapStep { map, lot, route }

/// App state shared by all screens.
class AppController extends ChangeNotifier {
  AppController(this.api)
    : demo = api is DemoControls ? api as DemoControls : null;

  final ParkitApi api;

  /// Null when the app works with a real backend.
  final DemoControls? demo;

  AppTab tab = AppTab.map;
  MapStep mapStep = MapStep.map;

  Parking? parking;
  List<Space> spaces = const [];
  StatesUpdate? _update;
  Map<int, SpaceStatus> statuses = const {};
  bool loadFailed = false;

  Driver? driver;
  ParkingSession? _session;
  int? _dismissedSessionId;

  /// Where the driver parked, as far as the app knows. The backend links a
  /// session to a plate, not to a space.
  String? parkedLabel;

  Space? target;
  String? routeNotice;

  /// Distance to the parking, or null if it is not known. There is no location
  /// service yet, so only the demo sets it.
  double? distanceToParkingM;

  Timer? _ticker;
  StreamSubscription<StatesUpdate>? _statesSub;
  StreamSubscription<ParkingSession?>? _sessionSub;
  Future<void>? _restoring;

  DateTime get now => api.now();
  DateTime? get updatedAt => _update?.updatedAt;

  /// True when the numbers must be hidden (FR-03).
  bool get stale {
    final update = _update, p = parking;
    return update == null ||
        p == null ||
        isStale(update.updatedAt, now, p.freshnessLimit);
  }

  int count(SpaceStatus status) =>
      statuses.values.where((s) => s == status).length;

  SpaceStatus statusOf(Space space) =>
      statuses[space.id] ?? SpaceStatus.unknown;

  SpaceReading? readingOf(Space space) => _update?.readings[space.id];

  Space? get nearestFree => nearestFreeSpace(spaces, statuses);

  /// The current session, until the driver closes the "exit allowed" screen.
  ParkingSession? get session =>
      _session?.id == _dismissedSessionId ? null : _session;

  bool get canCheckIn {
    final distance = distanceToParkingM;
    return distance != null && distance <= checkInRadiusM;
  }

  Future<void> start() async {
    loadFailed = false;
    if (demo != null) distanceToParkingM = 350;
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    _restoring ??= _restoreSignIn();
    try {
      await refreshParking();
      spaces = await api.getLayout(parking!.id);
    } catch (_) {
      loadFailed = true;
      notifyListeners();
      return;
    }
    // After a stream error the last data stays and becomes Unknown with age.
    _statesSub ??= api.watchStates(parking!.id).listen((update) {
      _update = update;
      _refresh();
    }, onError: (_) {});
    _sessionSub ??= api.watchSession().listen((session) {
      _session = session;
      notifyListeners();
    }, onError: (_) {});
  }

  Future<void> refreshParking() async {
    parking = (await api.getParkings()).first;
    notifyListeners();
  }

  void _refresh() {
    final update = _update, p = parking;
    if (update != null && p != null) {
      final time = now;
      statuses = {
        for (final space in spaces)
          space.id: displayedStatus(
            update.readings[space.id],
            update,
            time,
            p.freshnessLimit,
          ),
      };
      _checkTarget();
    }
    notifyListeners();
  }

  // Navigation and route

  void openTab(AppTab value) {
    tab = value;
    notifyListeners();
    // The entry mode is a site setting and may have changed.
    if (value == AppTab.session) refreshParking().catchError((_) {});
  }

  void openStep(MapStep step) {
    tab = AppTab.map;
    mapStep = step;
    if (step != MapStep.route) {
      target = null;
      routeNotice = null;
    }
    notifyListeners();
  }

  void startRoute() {
    final space = nearestFree;
    if (space == null) return;
    target = space;
    routeNotice = null;
    tab = AppTab.map;
    mapStep = MapStep.route;
    notifyListeners();
  }

  /// Keeps the target while it is free and switches when it is not (FR-15).
  void _checkTarget() {
    if (mapStep != MapStep.route) return;
    final old = target;
    if (old != null && statusOf(old) == SpaceStatus.free) return;
    final next = nearestFree;
    if (old != null) {
      final why = switch (statusOf(old)) {
        SpaceStatus.occupied => 'Место ${old.label} заняли, пока вы ехали.',
        SpaceStatus.unavailable => 'Место ${old.label} закрыл оператор.',
        _ => 'Данные о месте ${old.label} устарели.',
      };
      routeNotice = next != null
          ? '$why Ведём к ${next.label}.'
          : stale
          ? '$why Сейчас неизвестно, какие места свободны.'
          : '$why Свободных мест не осталось.';
    } else if (next != null) {
      routeNotice = 'Появилось свободное место. Ведём к ${next.label}.';
    }
    target = next;
  }

  void arrive() {
    parkedLabel = target?.label;
    mapStep = MapStep.map;
    target = null;
    routeNotice = null;
    tab = AppTab.session;
    if (demo != null) {
      distanceToParkingM = 0;
      if (parking?.entryMode == EntryMode.plate && driver?.plate != null) {
        demo!.entryCameraReadsPlate();
      }
    }
    notifyListeners();
  }

  // Account

  /// Signs the driver in with the token from the last launch. The map does not
  /// wait for it: it works without sign-in (FR-18).
  Future<void> _restoreSignIn() async {
    try {
      final restored = await api.restoreSignIn();
      // The driver may have signed in by hand in the meantime.
      if (restored != null && driver == null) {
        driver = restored;
        notifyListeners();
      }
    } catch (_) {
      // No network: "Повторить" or the next launch tries again.
      _restoring = null;
    }
  }

  Future<void> verifySmsCode(String phone, String code) async {
    driver = await api.verifySmsCode(phone, code);
    notifyListeners();
  }

  Future<void> addVehicle(String plate) async {
    driver = await api.addVehicle(plate);
    notifyListeners();
  }

  Future<void> signOut() async {
    await api.signOut();
    driver = null;
    notifyListeners();
  }

  // Session

  Future<void> checkIn() async {
    if (!canCheckIn) {
      throw const ApiException('Отметить въезд можно только у парковки.');
    }
    await api.checkIn(parking!.id);
  }

  Future<void> checkOut() => api.checkOut(session!.id);

  Future<PaymentAttempt> startPayment() => api.startPayment(session!.id);

  void finishSession() {
    _dismissedSessionId = _session?.id;
    parkedLabel = null;
    if (demo != null) distanceToParkingM = 350;
    openStep(MapStep.map);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _statesSub?.cancel();
    _sessionSub?.cancel();
    api.dispose();
    super.dispose();
  }
}

/// Gives screens access to the controller and rebuilds them on changes.
class AppScope extends InheritedNotifier<AppController> {
  const AppScope({
    super.key,
    required AppController controller,
    required super.child,
  }) : super(notifier: controller);

  static AppController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
