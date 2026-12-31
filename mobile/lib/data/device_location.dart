import 'package:geolocator/geolocator.dart';

import '../models.dart';
import 'location.dart';

/// The phone's GPS and network location, while the app is open.
class DeviceLocation implements LocationSource {
  @override
  Future<LocationAccess> check() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return LocationAccess.serviceOff;
    }
    return _access(await Geolocator.checkPermission());
  }

  @override
  Future<LocationAccess> request() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return LocationAccess.serviceOff;
    }
    return _access(await Geolocator.requestPermission());
  }

  static LocationAccess _access(LocationPermission permission) =>
      switch (permission) {
        LocationPermission.whileInUse ||
        LocationPermission.always => LocationAccess.granted,
        LocationPermission.deniedForever => LocationAccess.deniedForever,
        LocationPermission.denied ||
        LocationPermission.unableToDetermine => LocationAccess.denied,
      };

  @override
  Stream<LocationFix> watch() =>
      Geolocator.getPositionStream(
        // The check-in radius is 200 m, so 10 m steps are enough.
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 10,
        ),
      ).map(
        (p) => LocationFix(
          GeoPoint(p.latitude, p.longitude),
          accuracyM: p.accuracy,
        ),
      );

  @override
  Future<void> openSettings(LocationAccess access) async {
    try {
      if (access == LocationAccess.serviceOff) {
        await Geolocator.openLocationSettings();
      } else {
        await Geolocator.openAppSettings();
      }
    } catch (_) {
      // A browser has no such settings page.
    }
  }
}
