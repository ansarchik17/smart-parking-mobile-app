import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:parkit/data/http_parkit_api.dart';
import 'package:parkit/data/parkit_api.dart';
import 'package:parkit/data/token_store.dart';
import 'package:parkit/models.dart';

/// A small local server that answers like the backend.
class _Server {
  _Server(this._http) {
    _http.listen(_handle);
  }

  final HttpServer _http;
  final requests = <String>[];
  final sockets = <WebSocket>[];
  final hellos = StreamController<dynamic>();
  Duration clockAhead = Duration.zero;

  Uri get uri => Uri.parse('http://127.0.0.1:${_http.port}');
  String get now => DateTime.now().toUtc().add(clockAhead).toIso8601String();
  Future<void> close() => _http.close(force: true);

  static const _tariff = {'price_per_hour': 500, 'grace_minutes': 15};

  Map<String, Object?> session(String state) => {
    'session_id': 7,
    'state': state,
    'plate': '777ABA01',
    'entry_mode': 'plate',
    'entry_at': '2026-12-24T06:05:00Z',
    'exit_at': '2026-12-24T08:15:00Z',
    'duration_min': 130,
    'amount': 1000,
    'tariff': _tariff,
  };

  String get states => jsonEncode({
    'type': 'states',
    'server_time': now,
    'updated_at': now,
    'spaces': [
      {
        'space_id': 1,
        'state': 'free',
        'source': 'camera',
        'reason': null,
        'state_time': now,
      },
      {
        'space_id': 2,
        'state': 'unknown',
        'source': 'system',
        'reason': 'stale',
        'state_time': null,
      },
    ],
  });

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path.replaceFirst('/api/v1', '');
    if (path.endsWith('/live')) {
      final socket = await WebSocketTransformer.upgrade(request);
      sockets.add(socket);
      if (path == '/me/live') {
        socket.listen(hellos.add);
        socket.add(jsonEncode({'server_time': now, 'session': null}));
      } else {
        socket.add(states);
      }
      return;
    }
    final body = await utf8.decodeStream(request);
    final auth = request.headers.value('authorization');
    requests.add('${request.method} $path $auth $body');
    final (status, reply) = switch (path) {
      '/parkings' => (
        200,
        [
          {
            'id': 1,
            'name': 'Пилотная парковка',
            'lat': 51.1283,
            'lon': 71,
            'entry_mode': 'app',
            'freshness_limit_s': 30,
            'tariff': _tariff,
          },
        ],
      ),
      '/auth/sms/verify' when body.contains('"1234"') => (
        200,
        {
          'token': 't1',
          'driver': {'phone': '+77011234567', 'plate': null},
        },
      ),
      '/auth/sms/verify' => (400, {'detail': 'Неверный код.'}),
      '/me' when auth == 'Bearer t1' => (
        200,
        {'phone': '+77011234567', 'plate': '777ABA01'},
      ),
      '/me' => (401, {'detail': 'Сначала войдите по номеру.'}),
      '/auth/sign-out' => (204, null),
      '/me/vehicles' => (
        422,
        {
          'detail': [
            {'msg': 'technical'},
          ],
        },
      ),
      '/sessions/7/payments' => (
        200,
        {
          'id': 3,
          'session_id': 7,
          'amount': 1000,
          'payment_url': 'http://provider/3',
        },
      ),
      '/me/sessions' => (
        200,
        [
          session('paid'),
          {...session('closed'), 'amount': null},
        ],
      ),
      _ => (404, {'detail': 'Нет такого метода: $path'}),
    };
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json;
    if (reply != null) request.response.write(jsonEncode(reply));
    await request.response.close();
  }
}

void main() {
  late _Server server;
  late MemoryTokenStore tokens;
  late HttpParkitApi api;

  setUp(() async {
    server = _Server(await HttpServer.bind('127.0.0.1', 0));
    tokens = MemoryTokenStore();
    api = HttpParkitApi(server.uri, tokens: tokens);
  });

  tearDown(() async {
    api.dispose();
    await server.close();
  });

  Future<void> signIn() => api.verifySmsCode('+77011234567', '1234');

  test(
    'states use the server clock, even if the phone clock is wrong',
    () async {
      server.clockAhead = const Duration(hours: 3);
      final update = await api.watchStates(1).first;
      expect(update.readings[1]!.status, SpaceStatus.free);
      expect(update.readings[2]!.stateTime, null);
      final age = api.now().difference(update.updatedAt!);
      expect(age.abs(), lessThan(const Duration(seconds: 1)));
    },
  );

  test('a late message does not make old data look fresh', () async {
    final updates = StreamIterator(api.watchStates(1));
    await updates.moveNext();
    server.clockAhead = const Duration(seconds: -60);
    server.sockets.single.add(server.states);
    await updates.moveNext();
    final age = api.now().difference(updates.current.updatedAt!);
    expect(age, greaterThan(const Duration(seconds: 55)));
    await updates.cancel();
  });

  test('live channel reconnects after a break and after silence', () async {
    api.dispose();
    api = HttpParkitApi(
      server.uri,
      tokens: tokens,
      retryDelay: const Duration(milliseconds: 20),
      silenceLimit: const Duration(milliseconds: 300),
    );
    final updates = StreamIterator(api.watchStates(1));
    await updates.moveNext();
    await server.sockets.last.close();
    expect(await updates.moveNext(), true);
    expect(server.sockets.length, 2);
    // Now the server is silent, but the connection is open.
    expect(await updates.moveNext(), true);
    expect(server.sockets.length, 3);
    await updates.cancel();
  });

  test('session arrives after sign-in with a token', () async {
    final sessions = <ParkingSession?>[];
    final failed = Completer<ParkingSession>();
    final subscription = api.watchSession().listen((session) {
      sessions.add(session);
      if (session != null) failed.complete(session);
    });
    await signIn();
    expect(server.requests.single, contains('"consent":true'));
    expect(await server.hellos.stream.first, '{"token":"t1"}');
    expect(sessions, everyElement(null));
    server.sockets.single.add(
      jsonEncode({
        'server_time': server.now,
        'session': server.session('payment_failed'),
      }),
    );
    final session = await failed.future;
    expect(session.state, SessionState.paymentFailed);
    expect(session.amount, 1000);
    await subscription.cancel();
  });

  test('payment and history are read, the token is sent', () async {
    await signIn();
    final attempt = await api.startPayment(7);
    expect(attempt.url, Uri.parse('http://provider/3'));
    expect(server.requests.last, contains('Bearer t1'));
    // The stay without an amount cannot be shown and is left out.
    expect((await api.getHistory()).single.state, SessionState.paid);
  });

  test('a parking is read with its place on the map', () async {
    final parking = (await api.getParkings()).single;
    expect(parking.location.lat, 51.1283);
    expect(parking.location.lon, 71.0, reason: 'a whole number is fine too');
    expect(parking.entryMode, EntryMode.app);
  });

  test('sign-in is kept between launches until sign-out', () async {
    await signIn();
    expect(tokens.token, 't1');
    // The app is closed and opened again.
    api.dispose();
    api = HttpParkitApi(server.uri, tokens: tokens);
    expect((await api.restoreSignIn())?.plate, '777ABA01');
    expect(server.requests.last, startsWith('GET /me Bearer t1'));

    await api.signOut();
    expect(tokens.token, null);
    expect(await api.restoreSignIn(), null);
  });

  test('a token that the server no longer accepts is forgotten', () async {
    tokens.token = 'old';
    expect(await api.restoreSignIn(), null);
    expect(server.requests.single, startsWith('GET /me Bearer old'));
    expect(tokens.token, null);
  });

  test('without network the token stays for the next launch', () async {
    tokens.token = 't1';
    final offline = HttpParkitApi(
      Uri.parse('http://127.0.0.1:1'),
      tokens: tokens,
    );
    addTearDown(offline.dispose);
    await expectLater(
      offline.restoreSignIn(),
      throwsA(isNot(isA<ApiException>())),
    );
    expect(tokens.token, 't1');
  });

  test('driver sees the text of the server, but not technical errors', () {
    Matcher message(Matcher text) =>
        throwsA(isA<ApiException>().having((e) => e.message, 'message', text));
    expect(api.verifySmsCode('+7', '0'), message(equals('Неверный код.')));
    expect(api.addVehicle('1'), message(contains('Ошибка на сервере')));
  });
}
