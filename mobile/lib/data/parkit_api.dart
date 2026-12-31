import '../models.dart';

/// A failure whose [message] can be shown to the driver.
class ApiException implements Exception {
  const ApiException(this.message, {this.status});

  final String message;

  /// The HTTP status, if the server answered.
  final int? status;

  @override
  String toString() => message;
}

/// The driver part of the backend API. Paths refer to section 13.2 of
/// docs/06-architecture/architecture.md.
abstract class ParkitApi {
  /// Current backend time. Ages and the parking timer use it, so a wrong clock
  /// on the phone does not distort them.
  DateTime now();

  /// `GET /parkings`
  Future<List<Parking>> getParkings();

  /// `GET /parkings/{id}/layout`
  Future<List<Space>> getLayout(int parkingId);

  /// `GET /parkings/{id}/states`, then WebSocket `/parkings/{id}/live`.
  Stream<StatesUpdate> watchStates(int parkingId);

  /// `POST /auth/sms`
  Future<void> requestSmsCode(String phone);

  /// `POST /auth/sms/verify`
  Future<Driver> verifySmsCode(String phone, String code);

  /// `POST /me/vehicles`
  Future<Driver> addVehicle(String plate);

  /// `GET /me` with the token saved at the last sign-in. Null if nothing is
  /// saved or the server no longer accepts it.
  Future<Driver?> restoreSignIn();

  /// `POST /auth/sign-out`, refused during a session.
  Future<void> signOut();

  /// `GET /me/sessions/current`, then WebSocket `/me/live`.
  Stream<ParkingSession?> watchSession();

  /// `POST /sessions/check-in`, mode B only.
  Future<void> checkIn(int parkingId);

  /// `POST /sessions/{id}/check-out`, mode B only.
  Future<void> checkOut(int sessionId);

  /// `POST /sessions/{id}/payments`. Returns the unfinished attempt if there is
  /// one, so repeated taps do not create a second payment (FR-25). The result
  /// arrives through [watchSession], after the provider's webhook.
  Future<PaymentAttempt> startPayment(int sessionId);

  /// `GET /me/sessions`, finished sessions, newest first (FR-26).
  Future<List<ParkingSession>> getHistory();

  void dispose();
}

/// Events that cameras, the operator, the payment provider and the phone's GPS
/// cause in real life. Only the mock implements it; with a real backend the
/// demo buttons are not shown.
abstract class DemoControls {
  /// Moves the phone this far from the parking.
  void placeDriver(double distanceM);

  bool get cameraOffline;
  set cameraOffline(bool value);

  bool get noFreeSpaces;
  set noFreeSpaces(bool value);

  EntryMode get entryMode;
  set entryMode(EntryMode value);

  /// Code that the mock SMS gateway "sends".
  String get smsCode;

  void occupySpace(int spaceId);
  void entryCameraReadsPlate();
  void exitCameraReadsPlate();

  /// Moves the clock so that the open session has lasted [duration].
  void setParkedDuration(Duration duration);

  /// The provider's webhook.
  void finishPayment(int attemptId, {required bool success});
}
