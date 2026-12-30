import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkit/app_controller.dart';
import 'package:parkit/data/mock_parkit_api.dart';
import 'package:parkit/data/parkit_api.dart';
import 'package:parkit/models.dart';

const _phone = '+77011234567';

/// A phone that kept the sign-in from the last launch.
class _SignedInBefore extends MockParkitApi {
  @override
  Future<Driver?> restoreSignIn() async =>
      const Driver(phone: _phone, plate: '777ABA01');
}

void main() {
  late MockParkitApi api;
  late AppController app;

  /// Runs [body] with a fake clock and a started controller.
  void run(void Function(FakeAsync async) body) => fakeAsync((async) {
    final start = DateTime(2026, 12, 24, 10);
    api = MockParkitApi(clock: () => start.add(async.elapsed));
    app = AppController(api)..start();
    async.flushMicrotasks();
    body(async);
    app.dispose();
    async.flushMicrotasks();
  });

  void signIn(FakeAsync async) {
    api.requestSmsCode(_phone);
    app
        .verifySmsCode(_phone, api.smsCode)
        .then((_) => app.addVehicle('777ABA01'));
    async.flushMicrotasks();
    expect(app.driver?.plate, '777ABA01');
  }

  PaymentAttempt pay(FakeAsync async) {
    late PaymentAttempt attempt;
    app.startPayment().then((a) => attempt = a);
    async.flushMicrotasks();
    return attempt;
  }

  test('the driver from the last launch is signed in at start', () {
    fakeAsync((async) {
      final app = AppController(_SignedInBefore())..start();
      async.flushMicrotasks();
      expect(app.driver?.plate, '777ABA01');
      app.dispose();
      async.flushMicrotasks();
    });
  });

  test('without updates everything is unknown after 30 seconds', () {
    run((async) {
      expect(app.count(SpaceStatus.free), 12);
      expect(app.count(SpaceStatus.occupied), 6);
      app.startRoute();
      api.cameraOffline = true;
      async.elapse(const Duration(seconds: 1));
      expect(app.stale, true);
      expect(app.count(SpaceStatus.free), 0);
      expect(app.nearestFree, null);
      expect(app.target, null);
    });
  });

  test('route switches only when the target is no longer free', () {
    run((async) {
      app.startRoute();
      expect(app.target?.label, 'A2');
      api.occupySpace(app.target!.id);
      async.flushMicrotasks();
      expect(app.target?.label, 'B2');
      expect(app.routeNotice, contains('Ведём к B2'));

      api.noFreeSpaces = true;
      async.flushMicrotasks();
      expect(app.target, null);
      expect(app.routeNotice, contains('Свободных мест не осталось'));
    });
  });

  test('declined payment can be repeated and is charged once', () {
    run((async) {
      signIn(async);
      api
        ..entryCameraReadsPlate()
        ..setParkedDuration(const Duration(hours: 2, minutes: 10))
        ..exitCameraReadsPlate();
      async.flushMicrotasks();
      expect(app.session?.state, SessionState.awaitingPayment);
      expect(app.session?.amount, 1000);

      final first = pay(async);
      expect(pay(async).id, first.id, reason: 'a repeated tap is one payment');
      api.finishPayment(first.id, success: false);
      async.flushMicrotasks();
      expect(app.session?.state, SessionState.paymentFailed);

      final second = pay(async);
      api
        ..finishPayment(second.id, success: true)
        ..finishPayment(second.id, success: false); // duplicated webhook
      async.flushMicrotasks();
      expect(app.session?.state, SessionState.paid);

      Object? error;
      app.startPayment().then(
        (_) {},
        onError: (Object e) {
          error = e;
        },
      );
      async.flushMicrotasks();
      expect(error, isA<ApiException>());
    });
  });

  test('a free stay needs no payment', () {
    run((async) {
      signIn(async);
      api
        ..entryCameraReadsPlate()
        ..setParkedDuration(const Duration(minutes: 10))
        ..exitCameraReadsPlate();
      async.flushMicrotasks();
      expect(app.session?.state, SessionState.paid);
      expect(app.session?.amount, 0);
    });
  });

  test('check-in works only near the parking', () {
    run((async) {
      signIn(async);
      api.entryMode = EntryMode.app;
      app.refreshParking();
      async.flushMicrotasks();

      Object? error;
      app.checkIn().catchError((Object e) => error = e);
      async.flushMicrotasks();
      expect(error, isA<ApiException>());
      expect(app.session, null);

      app.arrive();
      app.checkIn();
      async.flushMicrotasks();
      expect(app.session?.entryMode, EntryMode.app);
      expect(app.session?.state, SessionState.open);
    });
  });
}
