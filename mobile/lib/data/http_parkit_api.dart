import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models.dart';
import 'parkit_api.dart';
import 'token_store.dart';

typedef _Json = Map<String, dynamic>;

/// The real backend (`backend/` in this repository) over HTTP and WebSocket.
class HttpParkitApi implements ParkitApi {
  /// [server] is an address like `http://192.168.1.10:8000`.
  HttpParkitApi(
    Uri server, {
    required this.tokens,
    this.retryDelay = const Duration(seconds: 2),
    this.silenceLimit = const Duration(seconds: 20),
  }) : _base = server.replace(
         path: '${server.path.replaceFirst(RegExp(r'/+$'), '')}/api/v1',
       );

  static const _timeout = Duration(seconds: 10);

  final Uri _base;

  /// Where the sign-in is kept between launches.
  final TokenStore tokens;

  /// Pause before a lost live connection is opened again.
  final Duration retryDelay;

  /// A live connection without messages for this long is opened again. A phone
  /// that changes networks is not told that the old connection is dead. Nothing
  /// is lost: the backend sends the whole state on connect.
  final Duration silenceLimit;

  final _client = http.Client();
  final _sessions = StreamController<ParkingSession?>.broadcast();
  StreamSubscription<_Json>? _sessionFeed;
  ParkingSession? _session;
  String? _token;
  Duration? _clockOffset;

  Uri _url(String path) => _base.replace(path: '${_base.path}$path');

  // Clock

  @override
  DateTime now() => DateTime.now().add(_clockOffset ?? Duration.zero);

  /// A late message makes the offset too small and old data look fresh, so only
  /// a larger offset is accepted. [reset] is for the first message of a new
  /// connection, which cannot be late: it also follows a changed phone clock.
  void _syncClock(_Json message, {bool reset = false}) {
    final offset = _time(message['server_time'])!.difference(DateTime.now());
    final known = _clockOffset;
    if (reset || known == null || offset > known) _clockOffset = offset;
  }

  // Requests

  Future<dynamic> _send(String method, String path, [_Json? body]) async {
    final request = http.Request(method, _url(path));
    if (_token case final token?) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(_timeout);
    final text = utf8.decode(response.bodyBytes);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return text.isEmpty ? null : jsonDecode(text);
    }
    throw ApiException(
      _errorText(text) ?? 'Ошибка на сервере. Попробуйте ещё раз.',
      status: response.statusCode,
    );
  }

  /// The backend writes text for the driver in `detail`. For malformed requests
  /// it is a list of technical errors, which is not shown.
  static String? _errorText(String body) {
    try {
      final detail = (jsonDecode(body) as _Json)['detail'];
      return detail is String ? detail : null;
    } catch (_) {
      return null;
    }
  }

  /// Messages of a live channel. Reconnects until the listener leaves.
  Stream<_Json> _live(String path, {_Json? hello}) {
    final url = _url(path);
    final wsUrl = url.replace(scheme: url.scheme == 'https' ? 'wss' : 'ws');
    late final StreamController<_Json> out;
    WebSocketChannel? channel;
    var cancelled = false;

    Future<void> run() async {
      while (!cancelled) {
        try {
          final socket = channel = WebSocketChannel.connect(wsUrl);
          await socket.ready.timeout(_timeout);
          if (hello != null) socket.sink.add(jsonEncode(hello));
          var first = true;
          await for (final text in socket.stream.timeout(silenceLimit)) {
            if (cancelled) break;
            final message = jsonDecode(text as String) as _Json;
            _syncClock(message, reset: first);
            first = false;
            out.add(message);
          }
        } catch (_) {
          // No network, or silence. The app shows old data as unknown by itself.
        }
        unawaited(channel?.sink.close().catchError((_) {}));
        if (!cancelled) await Future<void>.delayed(retryDelay);
      }
    }

    out = StreamController<_Json>(
      onListen: run,
      onCancel: () {
        cancelled = true;
        unawaited(channel?.sink.close().catchError((_) {}));
      },
    );
    return out.stream;
  }

  // Availability

  @override
  Future<List<Parking>> getParkings() async => [
    for (final p in await _send('GET', '/parkings') as List)
      Parking(
        id: p['id'] as int,
        name: p['name'] as String,
        location: GeoPoint(
          (p['lat'] as num).toDouble(),
          (p['lon'] as num).toDouble(),
        ),
        entryMode: EntryMode.values.byName(p['entry_mode'] as String),
        tariff: _tariff(p['tariff'] as _Json),
        freshnessLimit: Duration(seconds: p['freshness_limit_s'] as int),
      ),
  ];

  @override
  Future<List<Space>> getLayout(int parkingId) async => [
    for (final s in await _send('GET', '/parkings/$parkingId/layout') as List)
      Space(
        id: s['id'] as int,
        label: s['label'] as String,
        x: (s['x'] as num).toDouble(),
        y: (s['y'] as num).toDouble(),
        distanceFromEntranceM: s['distance_from_entrance_m'] as int,
      ),
  ];

  @override
  Stream<StatesUpdate> watchStates(int parkingId) =>
      _live('/parkings/$parkingId/live').map(
        (message) => StatesUpdate(
          updatedAt: _time(message['updated_at']),
          readings: {
            for (final s in message['spaces'] as List)
              s['space_id'] as int: SpaceReading(
                status: SpaceStatus.values.byName(s['state'] as String),
                source: StateSource.values.byName(s['source'] as String),
                stateTime: _time(s['state_time']),
                reason: s['reason'] as String?,
              ),
          },
        ),
      );

  // Account

  @override
  Future<void> requestSmsCode(String phone) =>
      _send('POST', '/auth/sms', {'phone': phone});

  @override
  Future<Driver> verifySmsCode(String phone, String code) async {
    // The sign-in page does not let the driver continue without consent.
    final body = {'phone': phone, 'code': code, 'consent': true};
    final result = await _send('POST', '/auth/sms/verify', body) as _Json;
    final token = result['token'] as String;
    await _useToken(token);
    try {
      await tokens.write(token);
    } catch (_) {
      // The storage is broken: the driver will have to sign in next time.
    }
    return _driver(result['driver'] as _Json);
  }

  @override
  Future<Driver?> restoreSignIn() async {
    final String? saved;
    try {
      saved = await tokens.read();
    } catch (_) {
      // For example, Android restored the data from a backup of another phone.
      return null;
    }
    if (saved == null) return null;
    _token = saved;
    final _Json me;
    try {
      me = await _send('GET', '/me') as _Json;
    } catch (error) {
      _token = null;
      if (error is ApiException && error.status == 401) {
        await tokens.delete().catchError((_) {});
        return null;
      }
      // Without network the token stays saved for the next launch.
      rethrow;
    }
    await _useToken(saved);
    return _driver(me);
  }

  /// Sends the token with requests and listens to the driver's session.
  Future<void> _useToken(String token) async {
    _token = token;
    await _sessionFeed?.cancel();
    _sessionFeed = _live('/me/live', hello: {'token': token}).listen(
      (message) => _setSession(switch (message['session']) {
        final _Json json => _parseSession(json),
        _ => null,
      }),
    );
  }

  @override
  Future<Driver> addVehicle(String plate) async =>
      _driver(await _send('POST', '/me/vehicles', {'plate': plate}) as _Json);

  @override
  Future<void> signOut() async {
    await _send('POST', '/auth/sign-out');
    _token = null;
    await tokens.delete().catchError((_) {});
    await _sessionFeed?.cancel();
    _sessionFeed = null;
    _setSession(null);
  }

  // Session

  void _setSession(ParkingSession? session) {
    _session = session;
    _sessions.add(session);
  }

  @override
  Stream<ParkingSession?> watchSession() async* {
    yield _session;
    yield* _sessions.stream;
  }

  @override
  Future<void> checkIn(int parkingId) =>
      _send('POST', '/sessions/check-in', {'parking_id': parkingId});

  @override
  Future<void> checkOut(int sessionId) =>
      _send('POST', '/sessions/$sessionId/check-out');

  @override
  Future<PaymentAttempt> startPayment(int sessionId) async {
    final json = await _send('POST', '/sessions/$sessionId/payments') as _Json;
    return PaymentAttempt(
      id: json['id'] as int,
      sessionId: json['session_id'] as int,
      amount: json['amount'] as int,
      url: Uri.parse(json['payment_url'] as String),
    );
  }

  @override
  Future<List<ParkingSession>> getHistory() async => [
    for (final json in await _send('GET', '/me/sessions') as List)
      // A stay that the operator closed may lack an exit or an amount.
      if (json['entry_at'] != null &&
          json['exit_at'] != null &&
          json['amount'] != null)
        _parseSession(json as _Json),
  ];

  @override
  void dispose() {
    _sessionFeed?.cancel();
    _sessions.close();
    _client.close();
  }

  // Parsing

  static const _sessionStates = {
    'open': SessionState.open,
    'awaiting_payment': SessionState.awaitingPayment,
    'paid': SessionState.paid,
    'payment_failed': SessionState.paymentFailed,
    'needs_review': SessionState.needsReview,
    'closed': SessionState.closed,
  };

  static DateTime? _time(Object? value) =>
      value == null ? null : DateTime.parse(value as String);

  static Tariff _tariff(_Json json) => Tariff(
    pricePerHour: json['price_per_hour'] as int,
    graceMinutes: json['grace_minutes'] as int,
  );

  static Driver _driver(_Json json) =>
      Driver(phone: json['phone'] as String, plate: json['plate'] as String?);

  static ParkingSession _parseSession(_Json json) => ParkingSession(
    id: json['session_id'] as int,
    plate: json['plate'] as String? ?? '',
    entryMode: EntryMode.values.byName(json['entry_mode'] as String),
    // Only a case for the operator has no entry, and its times are not shown.
    entryAt: (_time(json['entry_at']) ?? _time(json['exit_at']))!,
    exitAt: _time(json['exit_at']),
    amount: json['amount'] as int?,
    tariff: _tariff(json['tariff'] as _Json),
    state: _sessionStates[json['state']]!,
  );
}
