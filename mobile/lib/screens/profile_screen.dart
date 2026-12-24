import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../format.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'sign_in_page.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final driver = app.driver;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
      children: [
        Text('Профиль', style: display(24, weight: FontWeight.w600)),
        const SizedBox(height: 16),
        if (driver == null)
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                Text(
                  'Вход нужен для стоянки и оплаты. Карту и маршрут можно '
                  'смотреть без него.',
                  style: body(15, color: C.muted, height: 1.5),
                ),
                PrimaryButton(
                  label: 'Войти',
                  onPressed: () => openSignIn(context),
                ),
              ],
            ),
          )
        else ...[
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: [
                InfoRow('Телефон', Text(formatPhone(driver.phone))),
                InfoRow(
                  'Машина',
                  driver.plate == null
                      ? TextButton(
                          onPressed: () => openSignIn(context),
                          child: const Text('Добавить номер'),
                        )
                      : PlateBadge(driver.plate!),
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text('История стоянок', style: body(18, weight: FontWeight.w600)),
          const SizedBox(height: 12),
          _History(app: app),
          const SizedBox(height: 16),
          TextButton(
            onPressed: () => runAction(context, app.signOut),
            style: TextButton.styleFrom(
              foregroundColor: C.warn,
              minimumSize: const Size.fromHeight(48),
            ),
            child: const Text('Выйти из аккаунта'),
          ),
        ],
      ],
    );
  }
}

class _History extends StatefulWidget {
  const _History({required this.app});

  final AppController app;

  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  late final Future<List<ParkingSession>> _sessions = widget.app.api
      .getHistory();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _sessions,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Text(
          'Не удалось загрузить историю.',
          style: body(15, color: C.muted),
        );
      }
      final sessions = snapshot.data;
      if (sessions == null) {
        return const Center(child: CircularProgressIndicator());
      }
      if (sessions.isEmpty) {
        return Text('Стоянок пока не было.', style: body(15, color: C.muted));
      }
      return AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(
          children: [
            for (final s in sessions)
              InfoRow(
                '${formatDay(s.entryAt)}, '
                '${formatDuration(s.exitAt!.difference(s.entryAt))}',
                Text(formatMoney(s.amount!)),
                last: s == sessions.last,
              ),
          ],
        ),
      );
    },
  );
}
