import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps the driver's sign-in between launches of the app.
abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> delete();
}

/// The phone's protected storage: Keychain on iOS, Keystore on Android. The
/// token gives access to the driver's phone, plate and sessions (NFR-05).
class SecureTokenStore implements TokenStore {
  static const _key = 'driver_token';
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String token) => _storage.write(key: _key, value: token);

  @override
  Future<void> delete() => _storage.delete(key: _key);
}

/// Forgets everything when the app stops. For tests.
class MemoryTokenStore implements TokenStore {
  MemoryTokenStore([this.token]);

  String? token;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String token) async => this.token = token;

  @override
  Future<void> delete() async => token = null;
}
