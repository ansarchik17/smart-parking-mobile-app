import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_controller.dart';
import '../data/parkit_api.dart';
import '../format.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Starts a payment and opens the provider's page.
Future<void> openPayment(BuildContext context) async {
  final app = AppScope.of(context);
  final navigator = Navigator.of(context);
  await runAction(context, () async {
    final attempt = await app.startPayment();
    if (attempt.url case final url?) {
      // The result arrives through the session, not from this page.
      final opened = await launchUrl(url, mode: LaunchMode.inAppBrowserView);
      if (!opened) {
        throw const ApiException('Не удалось открыть страницу оплаты.');
      }
      return;
    }
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => PaymentPage(attempt: attempt)),
    );
  });
}

/// Stand-in for the provider's page in the demo without a server. The app itself never asks for card data (NFR-07).
class PaymentPage extends StatelessWidget {
  const PaymentPage({super.key, required this.attempt});

  final PaymentAttempt attempt;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    void finish(bool success) {
      app.demo?.finishPayment(attempt.id, success: success);
      Navigator.of(context).pop();
    }

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            BackHeader(
              title: 'Страница провайдера',
              subtitle: 'Тестовый режим',
              onBack: () => Navigator.of(context).pop(),
            ),
            const SizedBox(height: 24),
            AppCard(
              highlighted: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Text('К оплате', style: body(14, color: C.muted)),
                  Text(formatMoney(attempt.amount), style: display(38)),
                  Text(
                    'Здесь откроется страница платёжного провайдера. '
                    'Пока выберите, какой картой оплатить.',
                    style: body(15, color: C.muted, height: 1.5),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            PrimaryButton(
              label: 'Тестовая карта: оплата пройдёт',
              onPressed: () => finish(true),
            ),
            const SizedBox(height: 12),
            SecondaryButton(
              label: 'Тестовая карта: отказ банка',
              onPressed: () => finish(false),
            ),
          ],
        ),
      ),
    );
  }
}
