import 'package:flutter/widgets.dart';

import 'app.dart';
import 'app_controller.dart';
import 'data/http_parkit_api.dart';
import 'data/mock_parkit_api.dart';
import 'data/token_store.dart';

/// Backend address, for example
/// `flutter run --dart-define=PARKIT_API=http://192.168.1.10:8000`.
/// Without it the app works on demo data and needs no server.
const _server = String.fromEnvironment('PARKIT_API');

void main() {
  final api = _server.isEmpty
      ? MockParkitApi()
      : HttpParkitApi(Uri.parse(_server), tokens: SecureTokenStore());
  runApp(ParkitApp(controller: AppController(api)));
}
