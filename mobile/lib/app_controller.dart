import 'dart:async';

import 'package:flutter/widgets.dart';

import 'data/location.dart';
import 'data/parkit_api.dart';
import 'models.dart';
import 'parking_rules.dart';

enum AppTab { map, session, profile }

enum MapStep { map, lot, route }

/// App state shared by all screens.
class AppController extends ChangeNotifier {
  AppController(this.api, {required this.location})
    : demo = api is DemoControls ? api as DemoControls : null;

  final ParkitApi api;
  final LocationSource location;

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

  /// Null until it is checked at start.
  LocationAccess? locationAccess;
  LocationFix? _fix;

  Timer? _ticker;
  StreamSubscription<StatesUpdate>? _statesSub;
  StreamSubscription<ParkingSession?>? _sessionSub;
  StreamSubscription<LocationFix>? _locationSub;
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

  /// Distance to the parking, or null if it is not known.
  double? get distanceToParkingM {
    final fix = _fix, p = parking;
    return fix == null || p == null ? null : distanceM(fix.point, p.location);
  }

  /// Where the phone is, or null without a position.
  GeoPoint? get driverLocation => _fix?.point;

  /// Error of the last position in meters, or null without a position.
  double? get locationAccuracyM => _fix?.accuracyM;

  /// FR-19: the button "Я въехал" works only near the parking.
  bool get canCheckIn {
    final distance = distanceToParkingM;
    return distance != null && closeEnoughToCheckIn(distance, _fix!.accuracyM);
  }

  Future<void> start() async {
    loadFailed = false;
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    _restoring ??= _restoreSignIn();
    // Without location the map works; check-in explains what is missing.
    unawaited(followLocation().catchError((_) {}));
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
    if (demo case final demo?) {
      demo.placeDriver(0);
      if (parking?.entryMode == EntryMode.plate && driver?.plate != null) {
        demo.entryCameraReadsPlate();
      }
    }
    notifyListeners();
  }

  // Location

  /// Follows the phone's position if the driver allows it. With [ask] the
  /// system question is shown: the app asks only when the driver wants to
  /// check in, and checks quietly at start and on return to the app.
  Future<void> followLocation({bool ask = false}) async {
    final access = ask ? await location.request() : await location.check();
    locationAccess = access;
    if (access == LocationAccess.granted) {
      _locationSub ??= location.watch().listen((fix) {
        _fix = fix;
        notifyListeners();
      }, onError: (Object _) => _onLocationLost());
    } else {
      _stopLocation();
    }
    notifyListeners();
  }

  Future<void> openLocationSettings() =>
      location.openSettings(locationAccess ?? LocationAccess.denied);

  /// Usually location was turned off while the app was open. It is followed
  /// again when the driver comes back to the app.
  Future<void> _onLocationLost() async {
    _stopLocation();
    try {
      locationAccess = await location.check();
    } catch (_) {
      locationAccess = null;
    }
    notifyListeners();
  }

  /// Forgets the position: without access it is not known any more.
  void _stopLocation() {
    unawaited(_locationSub?.cancel());
    _locationSub = null;
    _fix = null;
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
    demo?.placeDriver(350); // The driver drives away.
    openStep(MapStep.map);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _statesSub?.cancel();
    _sessionSub?.cancel();
    _locationSub?.cancel();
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
