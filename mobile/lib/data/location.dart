import '../models.dart';

/// What the app may do with the phone's location.
enum LocationAccess {
  granted,

  /// Not allowed yet: the app may ask.
  denied,

  /// Refused for good: only the phone's settings can change it.
  deniedForever,

  /// Location is turned off on the phone.
  serviceOff,
}

/// One position of the phone.
class LocationFix {
  const LocationFix(this.point, {required this.accuracyM});

  final GeoPoint point;

  /// The real position is within this many meters, as the phone estimates.
  final double accuracyM;
}

/// The phone's position. It is used on the phone only, to measure the
/// distance to the parking, and is not sent to the server.
abstract class LocationSource {
  /// Current access, without asking the driver.
  Future<LocationAccess> check();

  /// Shows the system question if the app may still ask.
  Future<LocationAccess> request();

  /// Positions while listened to. Fails if access is lost.
  Stream<LocationFix> watch();

  /// Opens the phone's settings where [access] can be changed.
  Future<void> openSettings(LocationAccess access);
}
