import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Secrets live only in the platform keystore (flutter_secure_storage), never
/// in SQLite, backups, exports or logs.
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecretKeys {
  static const aiKey = 'ai_api_key';
  static const backupPassword = 'drive_backup_password';
  static const lockPin = 'app_lock_pin';
}

class SecureSecretStore implements SecretStore {
  SecureSecretStore() : _s = const FlutterSecureStorage();
  final FlutterSecureStorage _s;

  @override
  Future<String?> read(String key) => _s.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _s.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _s.delete(key: key);
}

/// For tests and for platforms without a keystore.
class MemorySecretStore implements SecretStore {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// "••••abcd" for showing a saved key.
String maskSecret(String s) =>
    s.length <= 4 ? '••••' : '••••${s.substring(s.length - 4)}';
