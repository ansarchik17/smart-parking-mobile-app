import 'package:flutter/widgets.dart';

import 'app.dart';
import 'app_controller.dart';
import 'data/device_location.dart';
import 'data/http_parkit_api.dart';
import 'data/mock_parkit_api.dart';
import 'data/token_store.dart';
import 'widgets/dgis_map_none.dart'
    if (dart.library.ffi) 'widgets/dgis_map.dart';
import 'widgets/maps.dart';

/// Backend address, for example
/// `flutter run --dart-define=PARKIT_API=http://192.168.1.10:8000`.
/// Without it the app works on demo data and needs no server.
const _server = String.fromEnvironment('PARKIT_API');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final AppController controller;
  if (_server.isEmpty) {
    // The demo also plays the phone's GPS, so check-in can be shown anywhere.
    final demo = MockParkitApi();
    controller = AppController(demo, location: demo);
  } else {
    controller = AppController(
      HttpParkitApi(Uri.parse(_server), tokens: SecureTokenStore()),
      location: DeviceLocation(),
    );
  }
  final maps = await startDgisMaps();
  runApp(ParkitApp(controller: controller, maps: maps ?? const DrawnMaps()));
}
