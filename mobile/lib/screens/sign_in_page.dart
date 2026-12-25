import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../data/parkit_api.dart';
import '../format.dart';
import '../parking_rules.dart';
import '../theme.dart';
import '../widgets/common.dart';

Future<void> openSignIn(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SignInPage()));

/// Phone and consent, then the SMS code, then the plate (FR-17, NFR-05).
class SignInPage extends StatefulWidget {
  const SignInPage({super.key});

  @override
  State<SignInPage> createState() => _SignInPageState();
}

enum _Step { phone, code, plate }

class _SignInPageState extends State<SignInPage> {
  _Step? _step;
  final _phone = TextEditingController(text: '+7 ');
  final _code = TextEditingController();
  final _plate = TextEditingController();
  final _focus = {for (final step in _Step.values) step: FocusNode()};
  bool _consent = false;
  bool _busy = false;
  String _sentTo = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Already signed in without a car: only the plate is missing.
    _step ??= AppScope.of(context).driver == null ? _Step.phone : _Step.plate;
  }

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    _plate.dispose();
    for (final node in _focus.values) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _next(AppController app) async {
    if (_busy) return;
    setState(() => _busy = true);
    final done = await runAction(context, () async {
      switch (_step!) {
        case _Step.phone:
          final phone = normalizePhone(_phone.text);
          if (phone == null) {
            throw const ApiException(
              'Введите номер полностью: +7 7XX XXX XX XX',
            );
          }
          await app.api.requestSmsCode(phone);
          _sentTo = phone;
        case _Step.code:
          await app.verifySmsCode(_sentTo, _code.text.trim());
        case _Step.plate:
          final plate = normalizePlate(_plate.text);
          if (plate == null) {
            throw const ApiException('Введите номер в виде 777 ABA 01');
          }
          await app.addVehicle(plate);
      }
    });
    if (!mounted) return;
    // A returning driver already has a plate.
    final finished = switch (_step!) {
      _Step.phone => false,
      _Step.code => app.driver?.plate != null,
      _Step.plate => true,
    };
    if (done && finished) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      if (done) _step = _Step.values[_step!.index + 1];
    });
    if (done) {
      // Move the keyboard to the field of the next step.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _focus[_step]!.requestFocus(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final (title, text) = switch (_step!) {
      _Step.phone => (
        'Вход',
        'Отправим код в SMS. Карта и маршрут работают и без входа.',
      ),
      _Step.code => ('Код из SMS', 'Отправили на ${formatPhone(_sentTo)}.'),
      _Step.plate => (
        'Номер машины',
        'По нему камера на въезде и выезде узнаёт вашу машину.',
      ),
    };
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            BackHeader(title: title, onBack: () => Navigator.of(context).pop()),
            const SizedBox(height: 20),
            Text(text, style: body(15, color: C.muted, height: 1.5)),
            const SizedBox(height: 16),
            switch (_step!) {
              _Step.phone => TextField(
                key: const ValueKey('phone'),
                controller: _phone,
                focusNode: _focus[_step],
                autofocus: true,
                keyboardType: TextInputType.phone,
                style: body(18),
                decoration: const InputDecoration(labelText: 'Телефон'),
              ),
              _Step.code => TextField(
                key: const ValueKey('code'),
                controller: _code,
                focusNode: _focus[_step],
                autofocus: true,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                style: display(24),
                decoration: const InputDecoration(labelText: 'Код'),
              ),
              _Step.plate => TextField(
                key: const ValueKey('plate'),
                controller: _plate,
                focusNode: _focus[_step],
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                style: body(18, weight: FontWeight.w600),
                decoration: const InputDecoration(
                  labelText: 'Госномер',
                  hintText: '777 ABA 01',
                ),
              ),
            },
            const SizedBox(height: 12),
            if (_step == _Step.phone)
              CheckboxListTile(
                value: _consent,
                onChanged: (value) => setState(() => _consent = value ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  'Согласен на обработку номера телефона и номера машины',
                  style: body(14, height: 1.4),
                ),
              ),
            if (_step == _Step.code && app.demo != null)
              Text(
                'Демо: SMS не отправляется, код ${app.demo!.smsCode}',
                style: body(14, color: C.accentLight),
              ),
            const SizedBox(height: 16),
            PrimaryButton(
              label: switch (_step!) {
                _Step.phone => 'Получить код',
                _Step.code => 'Войти',
                _Step.plate => 'Сохранить',
              },
              onPressed: _busy || (_step == _Step.phone && !_consent)
                  ? null
                  : () => _next(app),
            ),
            if (_step == _Step.code)
              TextButton(
                onPressed: () => setState(() {
                  _code.clear();
                  _step = _Step.phone;
                }),
                child: const Text('Изменить номер'),
              ),
          ],
        ),
      ),
    );
  }
}
