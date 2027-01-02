import 'package:material_ui/material_ui.dart';

import 'city_map.dart';

/// The way by road to the parking, as 2GIS built it.
class RoadRoute {
  const RoadRoute({required this.lengthM, required this.time});

  final double lengthM;

  /// With the traffic at the moment the way was built.
  final Duration time;
}

/// What the app draws its maps with: 2GIS when its SDK could start
/// (dgis_map.dart), otherwise the drawing ([DrawnMaps]).
abstract interface class Maps {
  /// The city with the parking, under the controls of the map screen.
  Widget city({
    required bool showGas,
    required bool showChargers,
    required VoidCallback onParkingTap,
  });

  /// The way by road from the driver to the parking, or null where there is
  /// no road map. [onRoute] gets the way each time it is built, and null when
  /// it could not be built.
  Widget? route({required ValueChanged<RoadRoute?> onRoute});
}

/// In the browser, in tests and in a build without the 2GIS key.
class DrawnMaps implements Maps {
  const DrawnMaps();

  @override
  Widget city({
    required bool showGas,
    required bool showChargers,
    required VoidCallback onParkingTap,
  }) => CityMap(
    showGas: showGas,
    showChargers: showChargers,
    onParkingTap: onParkingTap,
  );

  @override
  Widget? route({required ValueChanged<RoadRoute?> onRoute}) => null;
}
