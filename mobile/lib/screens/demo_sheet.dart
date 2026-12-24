import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../models.dart';
import '../theme.dart';

/// Switches for showing special cases without real cameras.
void showDemoSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: C.card,
  showDragHandle: true,
  builder: (context) {
    final app = AppScope.of(context);
    final demo = app.demo!;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Демо-сценарии', style: display(20)),
            const SizedBox(height: 8),
            SwitchListTile(
              title: const Text('Камера не отвечает'),
              subtitle: const Text('Все данные становятся «неизвестно»'),
              value: demo.cameraOffline,
              onChanged: (value) => demo.cameraOffline = value,
            ),
            SwitchListTile(
              title: const Text('Свободных мест нет'),
              subtitle: const Text('Маршрут не предлагается'),
              value: demo.noFreeSpaces,
              onChanged: (value) => demo.noFreeSpaces = value,
            ),
            SwitchListTile(
              title: const Text('Въезд без камеры'),
              subtitle: const Text('Водитель сам отмечает въезд и выезд'),
              value: demo.entryMode == EntryMode.app,
              onChanged: (value) {
                demo.entryMode = value ? EntryMode.app : EntryMode.plate;
                app.refreshParking();
              },
            ),
          ],
        ),
      ),
    );
  },
);
