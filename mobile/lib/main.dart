import 'package:flutter/widgets.dart';

import 'app.dart';
import 'app_controller.dart';
import 'data/device_location.dart';
import 'data/http_parkit_api.dart';
import 'data/mock_parkit_api.dart';
import 'data/token_store.dart';

/// Backend address, for example
/// `flutter run --dart-define=PARKIT_API=http://192.168.1.10:8000`.
/// Without it the app works on demo data and needs no server.
const _server = String.fromEnvironment('PARKIT_API');

void main() {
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
  runApp(ParkitApp(controller: controller));
}
