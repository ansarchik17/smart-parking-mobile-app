import 'package:material_ui/material_ui.dart';

import 'app_controller.dart';
import 'screens/lot_screen.dart';
import 'screens/map_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/route_screen.dart';
import 'screens/session_screen.dart';
import 'theme.dart';
import 'widgets/city_map.dart';
import 'widgets/common.dart';

class ParkitApp extends StatefulWidget {
  const ParkitApp({
    super.key,
    required this.controller,
    this.map = CityMap.new,
  });

  /// Owned by this widget: it is started and disposed here.
  final AppController controller;

  /// The 2GIS map when it could start, otherwise the drawing.
  final CityMapBuilder map;

  @override
  State<ParkitApp> createState() => _ParkitAppState();
}

class _ParkitAppState extends State<ParkitApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The driver may come back from the phone's settings with location on.
    if (state == AppLifecycleState.resumed) {
      widget.controller.followLocation().catchError((_) {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
    controller: widget.controller,
    child: MaterialApp(
      title: 'Parkit',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: _Shell(map: widget.map),
    ),
  );
}

class _Shell extends StatelessWidget {
  const _Shell({required this.map});

  final CityMapBuilder map;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final atRoot = app.tab == AppTab.map && app.mapStep == MapStep.map;
    return PopScope(
      canPop: atRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (app.tab != AppTab.map) {
          app.openTab(AppTab.map);
        } else {
          app.openStep(
            app.mapStep == MapStep.route ? MapStep.lot : MapStep.map,
          );
        }
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: switch (app.tab) {
            _ when app.spaces.isEmpty => _Loading(app: app),
            AppTab.map => switch (app.mapStep) {
              MapStep.map => MapScreen(map: map),
              MapStep.lot => const LotScreen(),
              MapStep.route => const RouteScreen(),
            },
            AppTab.session => const SessionScreen(),
            AppTab.profile => const ProfileScreen(),
          },
        ),
        bottomNavigationBar: _TabBar(app: app),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading({required this.app});

  final AppController app;

  @override
  Widget build(BuildContext context) => Center(
    child: app.loadFailed
        ? Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                Text(
                  'Не удалось загрузить парковку. Проверьте интернет.',
                  textAlign: TextAlign.center,
                  style: body(16),
                ),
                PrimaryButton(label: 'Повторить', onPressed: app.start),
              ],
            ),
          )
        : const CircularProgressIndicator(),
  );
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.app});

  final AppController app;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    minimum: const EdgeInsets.only(bottom: 12),
    child: Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: C.card,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: C.line),
      ),
      child: Row(
        children: [
          _item(AppTab.map, Icons.local_parking_rounded, 'Карта'),
          _item(AppTab.session, Icons.schedule_rounded, 'Стоянка'),
          _item(AppTab.profile, Icons.account_circle_outlined, 'Профиль'),
        ],
      ),
    ),
  );

  Widget _item(AppTab tab, IconData icon, String label) {
    final on = app.tab == tab;
    return Expanded(
      child: Semantics(
        button: true,
        selected: on,
        label: label,
        child: InkWell(
          key: ValueKey('tab-${tab.name}'),
          borderRadius: BorderRadius.circular(22),
          onTap: () => app.openTab(tab),
          child: SizedBox(
            height: 52,
            child: Center(
              child: Container(
                width: 64,
                height: 44,
                decoration: BoxDecoration(
                  color: on ? C.accent : null,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Icon(icon, color: on ? Colors.white : C.muted),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
