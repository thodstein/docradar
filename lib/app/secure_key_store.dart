import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/crypto/crypto_service.dart';
import '../core/crypto/vault_manager.dart';

/// OS-backed key storage: Android Keystore via EncryptedSharedPreferences and
/// Windows Credential Manager (flutter_secure_storage). Only the biometric
/// wrapped DEK ever goes here — never passwords or recovery keys.
class FlutterSecureKeyStore implements SecureKeyStore {
  FlutterSecureKeyStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Portable-mode secure store (W1): keeps secrets strictly inside `./data`
/// instead of touching Windows Credential Manager / `%APPDATA%`. Values are
/// encrypted with AES-256-GCM using a random key stored next to the vault
/// (`data/.secrets.key`); the file is written atomically.
class PortableSecureKeyStore implements SecureKeyStore {
  PortableSecureKeyStore({
    required this.file,
    required this.keyFile,
    CryptoService? crypto,
  }) : _crypto = crypto ?? DefaultCryptoService();

  final File file;
  final File keyFile;
  final CryptoService _crypto;
  Map<String, String>? _cache;

  Future<Uint8List> _key() async {
    if (keyFile.existsSync()) {
      final bytes = keyFile.readAsBytesSync();
      if (bytes.length == 32) return bytes;
    }
    final rnd = Random.secure();
    final key = Uint8List.fromList(
      List<int>.generate(32, (_) => rnd.nextInt(256)),
    );
    keyFile.parent.createSync(recursive: true);
    keyFile.writeAsBytesSync(key, flush: true);
    return key;
  }

  Future<Map<String, String>> _load() async {
    final cached = _cache;
    if (cached != null) return cached;
    final map = <String, String>{};
    try {
      if (file.existsSync()) {
        final raw = file.readAsBytesSync();
        if (raw.isNotEmpty) {
          final clear = await _crypto.decryptBytes(raw, await _key());
          final decoded = jsonDecode(utf8.decode(clear));
          if (decoded is Map) {
            decoded.forEach((k, v) => map['$k'] = '$v');
          }
        }
      }
    } catch (_) {
      // Corrupted store: start empty; the user can re-enter WebDAV/Telegram
      // credentials. Never fall back to plaintext or OS storage.
    }
    _cache = map;
    return map;
  }

  Future<void> _save(Map<String, String> map) async {
    file.parent.createSync(recursive: true);
    final clear = Uint8List.fromList(utf8.encode(jsonEncode(map)));
    final encrypted = await _crypto.encryptBytes(clear, await _key());
    final tmp = File('${file.path}.tmp');
    final bak = File('${file.path}.bak');
    await tmp.writeAsBytes(encrypted, flush: true);
    try {
      if (bak.existsSync()) await bak.delete();
      if (file.existsSync()) await file.rename(bak.path);
      await tmp.rename(file.path);
      if (bak.existsSync()) await bak.delete();
    } catch (_) {
      try {
        if (!file.existsSync() && bak.existsSync()) {
          await bak.rename(file.path);
        }
      } catch (_) {}
      rethrow;
    }
    _cache = map;
  }

  @override
  Future<void> write(String key, String value) async {
    final map = Map<String, String>.of(await _load());
    map[key] = value;
    await _save(map);
  }

  @override
  Future<String?> read(String key) async => (await _load())[key];

  @override
  Future<void> delete(String key) async {
    final map = Map<String, String>.of(await _load());
    if (map.remove(key) != null) await _save(map);
  }
}
