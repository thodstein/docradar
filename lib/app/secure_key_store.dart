import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/crypto/vault_manager.dart';

/// OS-backed key storage: Android Keystore via EncryptedSharedPreferences and
/// Windows Credential Manager (flutter_secure_storage). Only the biometric
/// wrapped DEK ever goes here — never passwords or recovery keys.
class FlutterSecureKeyStore implements SecureKeyStore {
  FlutterSecureKeyStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}
