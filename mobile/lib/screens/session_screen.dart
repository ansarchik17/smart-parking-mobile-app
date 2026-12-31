import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../data/location.dart';
import '../format.dart';
import '../models.dart';
import '../parking_rules.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'payment_page.dart';
import 'sign_in_page.dart';

/// Shows the step of the current session: entry, timer, payment or result.
class SessionScreen extends StatelessWidget {
  const SessionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final session = app.session;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
      children: switch (session?.state) {
        null || SessionState.closed => _noSession(context, app),
        SessionState.open => _open(context, app, session!),
        SessionState.awaitingPayment => _exit(context, app, session!),
        SessionState.paymentFailed => _failed(context, app, session!),
        SessionState.paid => _paid(app, session!),
        SessionState.needsReview => _review(),
      },
    );
  }

  static const _gap = SizedBox(height: 16);

  static Widget _title(String text) =>
      Text(text, style: display(24, weight: FontWeight.w600));

  static Widget _textCard(String title, String text, {Widget? action}) =>
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Text(title, style: body(18, weight: FontWeight.w600)),
            Text(text, style: body(15, color: C.muted, height: 1.5)),
            if (action != null)
              Padding(padding: const EdgeInsets.only(top: 6), child: action),
          ],
        ),
      );

  List<Widget> _noSession(BuildContext context, AppController app) {
    final byCamera = app.parking!.entryMode == EntryMode.plate;
    return [
      _title('Стоянка'),
      _gap,
      if (app.driver?.plate == null)
        _textCard(
          'Войдите, чтобы платить в приложении',
          byCamera
              ? 'Камера на въезде узнаёт машину по номеру. Пока номер не '
                    'добавлен, мы не сможем связать стоянку с вами.'
              : 'Чтобы отметить въезд, нужны номер телефона и номер машины.',
          action: PrimaryButton(
            label: 'Войти',
            onPressed: () => openSignIn(context),
          ),
        )
      else if (byCamera)
        _textCard(
          'Вы сейчас не на парковке',
          'Когда камера на въезде считает номер '
              '${formatPlate(app.driver!.plate!)}, здесь появятся время '
              'стоянки и сумма по тарифу.',
        )
      else
        _checkInCard(context, app),
      _gap,
      if (app.demo case final demo? when app.driver?.plate != null) ...[
        if (byCamera)
          DemoButton(
            label: 'камера на въезде считала номер',
            onPressed: demo.entryCameraReadsPlate,
          ),
        if (byCamera) _gap,
      ],
      SecondaryButton(
        label: 'Найти свободное место',
        onPressed: () => app.openStep(MapStep.map),
      ),
    ];
  }

  /// Mode B. The button works only within 200 m of the parking (FR-19), so the
  /// card says what is missing for that.
  static Widget _checkInCard(BuildContext context, AppController app) {
    final settings = PrimaryButton(
      label: 'Открыть настройки',
      onPressed: app.openLocationSettings,
    );
    final checkIn = PrimaryButton(
      label: 'Я въехал',
      onPressed: app.canCheckIn ? () => runAction(context, app.checkIn) : null,
    );
    final distance = app.distanceToParkingM;
    final accuracy = app.locationAccuracyM;
    final (text, action) = switch (app.locationAccess) {
      LocationAccess.serviceOff => (
        'Геолокация на телефоне выключена. Включите её, чтобы приложение '
            'увидело, что вы у парковки.',
        settings,
      ),
      LocationAccess.deniedForever => (
        'Доступ к местоположению запрещён. Разрешите его для Parkit в '
            'настройках телефона.',
        settings,
      ),
      null || LocationAccess.denied => (
        'Отметить въезд можно не дальше 200 м от парковки. Чтобы это '
            'проверить, нужно ваше местоположение. Оно остаётся на '
            'телефоне и не отправляется на сервер.',
        PrimaryButton(
          label: 'Разрешить геолокацию',
          onPressed: () =>
              runAction(context, () => app.followLocation(ask: true)),
        ),
      ),
      LocationAccess.granted => (
        distance == null || accuracy == null
            ? 'Определяем, где вы…'
            : app.canCheckIn
            ? 'На этой парковке номер не считывается камерой. Отметка '
                  'нужна, чтобы посчитать время стоянки.'
            : accuracy > checkInRadiusM
            ? 'Местоположение пока неточное, ±${formatDistance(accuracy)}. '
                  'Подождите немного. Если вы разрешили только примерное '
                  'местоположение, разрешите точное в настройках.'
            : 'Кнопка заработает, когда вы будете не дальше 200 м от '
                  'парковки. Сейчас до неё ${formatDistance(distance)}.',
        checkIn,
      ),
    };
    return _textCard('Отметьте въезд', text, action: action);
  }

  List<Widget> _open(
    BuildContext context,
    AppController app,
    ParkingSession session,
  ) {
    final parked = app.now.difference(session.entryAt);
    final byCamera = session.entryMode == EntryMode.plate;
    return [
      _title('Стоянка'),
      _gap,
      AppCard(
        highlighted: true,
        child: Column(
          spacing: 16,
          children: [
            SizedBox(
              width: 210,
              height: 210,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CircularProgressIndicator(
                    // The part of the current hour that has passed.
                    value: (parked.inSeconds % 3600) / 3600,
                    strokeWidth: 12,
                    strokeCap: StrokeCap.round,
                    color: C.accentLight,
                    backgroundColor: const Color(0xFF272E4A),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        children: [
                          Text(
                            formatTimer(parked),
                            key: const ValueKey('timer'),
                            style: display(32),
                          ),
                          Text('на парковке', style: body(13, color: C.muted)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 32,
              runSpacing: 12,
              children: [
                if (app.parkedLabel case final label?) _fact(label, 'место'),
                _fact(
                  formatMoney(amountFor(parked, session.tariff)),
                  'к оплате сейчас',
                ),
              ],
            ),
          ],
        ),
      ),
      _gap,
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(
          children: [
            InfoRow(
              'Въезд',
              Text(
                '${formatTime(session.entryAt)}, '
                '${byCamera ? 'камера' : 'отметка в приложении'}',
              ),
            ),
            InfoRow('Номер', PlateBadge(session.plate)),
            InfoRow(
              'Тариф',
              Text('${formatMoney(session.tariff.pricePerHour)} в час'),
            ),
            InfoRow(
              'Округление',
              Text(
                'до ${session.tariff.graceMinutes} мин сверх часа бесплатно',
              ),
              last: true,
            ),
          ],
        ),
      ),
      _gap,
      if (app.demo case final demo?) ...[
        DemoButton(
          label: byCamera
              ? 'прошло 2 ч 10 мин, машина у выезда'
              : 'прошло 2 ч 10 мин',
          onPressed: () {
            demo.setParkedDuration(const Duration(hours: 2, minutes: 10));
            if (byCamera) demo.exitCameraReadsPlate();
          },
        ),
        _gap,
      ],
      if (byCamera)
        Text(
          'Выезд отметит камера, когда считает номер.',
          textAlign: TextAlign.center,
          style: body(13, color: C.muted),
        )
      else
        PrimaryButton(
          label: 'Я выезжаю',
          onPressed: () => runAction(context, app.checkOut),
        ),
    ];
  }

  static Widget _fact(String value, String label) => Column(
    children: [
      Text(value, style: display(18)),
      Text(label, style: body(13, color: C.muted)),
    ],
  );

  List<Widget> _exit(
    BuildContext context,
    AppController app,
    ParkingSession session,
  ) {
    final parked = session.exitAt!.difference(session.entryAt);
    final hours = billableHours(parked, session.tariff);
    const dark = Color(0xFF4A5068);
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Text(label, style: body(15, color: dark)),
          ),
          Text(
            value,
            style: body(15, weight: FontWeight.w700, color: C.bg),
          ),
        ],
      ),
    );
    return [
      _title('Выезд'),
      _gap,
      Text(
        session.entryMode == EntryMode.plate
            ? 'Камера на выезде считала номер ${formatPlate(session.plate)} '
                  'в ${formatTime(session.exitAt!)}.'
            : 'Время выезда ${formatTime(session.exitAt!)} по отметке '
                  'в приложении.',
        style: body(15, color: C.muted, height: 1.5),
      ),
      _gap,
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFFF4F5FA),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Стоянка ${formatDuration(parked)}',
              style: body(14, weight: FontWeight.w500, color: dark),
            ),
            Text(
              formatMoney(session.amount!),
              style: display(42, color: C.bg, height: 1.3),
            ),
            const Divider(color: Color(0xFFC9CCDA), height: 28),
            row('Въезд', formatTime(session.entryAt)),
            row('Выезд', formatTime(session.exitAt!)),
            row(
              '$hours ${plural(hours, 'час', 'часа', 'часов')} по '
              '${formatMoney(session.tariff.pricePerHour)}',
              formatMoney(session.amount!),
            ),
          ],
        ),
      ),
      _gap,
      PrimaryButton(
        label: 'Оплатить ${formatMoney(session.amount!)}',
        icon: Icons.lock_outline_rounded,
        onPressed: () => openPayment(context),
      ),
      const SizedBox(height: 12),
      Text(
        'Карту вы вводите на странице платёжного провайдера. '
        'Тестовый режим: реальные деньги не списываются.',
        textAlign: TextAlign.center,
        style: body(13, color: C.muted, height: 1.5),
      ),
    ];
  }

  static Widget _badge(IconData icon, Color fill, Color color) => Center(
    child: Container(
      width: 96,
      height: 96,
      margin: const EdgeInsets.only(top: 28, bottom: 4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: Border.all(color: color == C.bg ? fill : color, width: 2),
      ),
      child: Icon(icon, size: 52, color: color),
    ),
  );

  List<Widget> _failed(
    BuildContext context,
    AppController app,
    ParkingSession session,
  ) => [
    _badge(Icons.priority_high_rounded, const Color(0xFF3A2530), C.warn),
    _gap,
    Center(child: _title('Оплата не прошла')),
    _gap,
    AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InfoRow('Сумма к оплате', Text(formatMoney(session.amount!))),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(
              'Деньги не списаны. При повторной оплате сумма спишется '
              'один раз.',
              style: body(15, height: 1.5),
            ),
          ),
        ],
      ),
    ),
    _gap,
    Text(
      'Выезд пока закрыт. Оператор видит вашу сессию и может открыть '
      'шлагбаум.',
      textAlign: TextAlign.center,
      style: body(15, color: C.muted, height: 1.5),
    ),
    _gap,
    PrimaryButton(
      label: 'Оплатить ещё раз',
      onPressed: () => openPayment(context),
    ),
  ];

  List<Widget> _paid(AppController app, ParkingSession session) => [
    _badge(Icons.check_rounded, C.free, C.bg),
    _gap,
    Text(
      session.amount == 0 ? 'Платить не нужно' : 'Оплачено',
      textAlign: TextAlign.center,
      style: body(15, color: C.muted),
    ),
    Text(
      formatMoney(session.amount ?? 0),
      textAlign: TextAlign.center,
      style: display(38),
    ),
    const SizedBox(height: 8),
    Text(
      'Выезд разрешён',
      textAlign: TextAlign.center,
      style: body(22, weight: FontWeight.w600),
    ),
    _gap,
    _textCard(
      'Шлагбаум открыт',
      'В пилоте шлагбаум виден на экране оператора.',
    ),
    _gap,
    PrimaryButton(label: 'Готово', onPressed: app.finishSession),
  ];

  List<Widget> _review() => [
    _title('Стоянка'),
    _gap,
    _textCard(
      'Стоянку проверяет оператор',
      'Камера не смогла связать въезд и выезд. Оператор видит вашу сессию '
          'и поможет выехать.',
    ),
  ];
}
