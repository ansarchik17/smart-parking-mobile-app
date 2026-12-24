import 'package:flutter/widgets.dart';

import 'app.dart';
import 'app_controller.dart';
import 'data/mock_parkit_api.dart';

void main() {
  runApp(ParkitApp(controller: AppController(MockParkitApi())));
}
