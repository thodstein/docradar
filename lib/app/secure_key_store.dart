import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart' as ffi;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/crypto/crypto_service.dart';
import '../core/crypto/vault_manager.dart';

final class _DataBlob extends Struct {
  @Uint32()
  external int cbData;
  external Pointer<Uint8> pbData;
}

typedef _CryptProtectNative = Int32 Function(
  Pointer<_DataBlob> dataIn,
  Pointer<Uint16> description,
  Pointer<_DataBlob> entropy,
  Pointer<Void> reserved,
  Pointer<Void> prompt,
  Uint32 flags,
  Pointer<_DataBlob> dataOut,
);
typedef _CryptProtectDart = int Function(
  Pointer<_DataBlob> dataIn,
  Pointer<Uint16> description,
  Pointer<_DataBlob> entropy,
  Pointer<Void> reserved,
  Pointer<Void> prompt,
  int flags,
  Pointer<_DataBlob> dataOut,
);
typedef _CryptUnprotectNative = Int32 Function(
  Pointer<_DataBlob> dataIn,
  Pointer<Pointer<Uint16>> descriptionOut,
  Pointer<_DataBlob> entropy,
  Pointer<Void> reserved,
  Pointer<Void> prompt,
  Uint32 flags,
  Pointer<_DataBlob> dataOut,
);
typedef _CryptUnprotectDart = int Function(
  Pointer<_DataBlob> dataIn,
  Pointer<Pointer<Uint16>> descriptionOut,
  Pointer<_DataBlob> entropy,
  Pointer<Void> reserved,
  Pointer<Void> prompt,
  int flags,
  Pointer<_DataBlob> dataOut,
);
typedef _LocalFreeNative = Pointer<Void> Function(Pointer<Void> mem);
typedef _LocalFreeDart = Pointer<Void> Function(Pointer<Void> mem);

/// Windows DPAPI (CurrentUser scope) helper for the Portable secrets key.
/// A copied `./data` folder cannot be decrypted on another user/machine.
class _Dpapi {
  static final DynamicLibrary _crypt32 = DynamicLibrary.open('crypt32.dll');
  static final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');
  static final _CryptProtectDart _protect = _crypt32
      .lookupFunction<_CryptProtectNative, _CryptProtectDart>(
        'CryptProtectData',
      );
  static final _CryptUnprotectDart _unprotect = _crypt32
      .lookupFunction<_CryptUnprotectNative, _CryptUnprotectDart>(
        'CryptUnprotectData',
      );
  static final _LocalFreeDart _localFree = _kernel32
      .lookupFunction<_LocalFreeNative, _LocalFreeDart>('LocalFree');

  static const int _uiForbidden = 0x1;

  static Uint8List _run(
    Uint8List input,
    int Function(Pointer<_DataBlob>, Pointer<_DataBlob>) call,
  ) {
    final inPtr = input.isEmpty
        ? ffi.calloc<Uint8>(1)
        : ffi.calloc<Uint8>(input.length);
    final inBlob = ffi.calloc<_DataBlob>();
    final outBlob = ffi.calloc<_DataBlob>();
    try {
      inPtr.asTypedList(input.length).setAll(0, input);
      inBlob.ref.cbData = input.length;
      inBlob.ref.pbData = inPtr;
      final ok = call(inBlob, outBlob);
      if (ok == 0) {
        throw StateError('Windows DPAPI operation failed.');
      }
      try {
        return Uint8List.fromList(
          outBlob.ref.pbData.asTypedList(outBlob.ref.cbData),
        );
      } finally {
        if (outBlob.ref.pbData != nullptr) {
          _localFree(outBlob.ref.pbData.cast<Void>());
        }
      }
    } finally {
      ffi.calloc.free(inPtr);
      ffi.calloc.free(inBlob);
      ffi.calloc.free(outBlob);
    }
  }

  static Uint8List protect(Uint8List data) => _run(
    data,
    (inBlob, outBlob) => _protect(
      inBlob,
      nullptr,
      nullptr,
      nullptr,
      nullptr,
      _uiForbidden,
      outBlob,
    ),
  );

  static Uint8List unprotect(Uint8List data) => _run(
    data,
    (inBlob, outBlob) => _unprotect(
      inBlob,
      nullptr,
      nullptr,
      nullptr,
      nullptr,
      _uiForbidden,
      outBlob,
    ),
  );
}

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
/// encrypted with AES-256-GCM; the random 32-byte key is wrapped with Windows
/// DPAPI (CurrentUser) so copying `./data` to another PC/user is useless.
/// All operations are serialized so concurrent writes cannot rotate the key.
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
  Uint8List? _keyCache;
  Future<void> _tail = Future<void>.value();

  Future<T> _serialize<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  void _writeKeyFile(Uint8List key) {
    keyFile.parent.createSync(recursive: true);
    final bytes = Platform.isWindows ? _Dpapi.protect(key) : key;
    final tmp = File('${keyFile.path}.tmp');
    final bak = File('${keyFile.path}.bak');
    tmp.writeAsBytesSync(bytes, flush: true);
    try {
      if (bak.existsSync()) bak.deleteSync();
      if (keyFile.existsSync()) keyFile.renameSync(bak.path);
      tmp.renameSync(keyFile.path);
      if (bak.existsSync()) bak.deleteSync();
    } catch (_) {
      try {
        if (!keyFile.existsSync() && bak.existsSync()) {
          bak.renameSync(keyFile.path);
        }
      } catch (_) {}
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } catch (_) {}
      rethrow;
    }
  }

  Uint8List _key() {
    final cached = _keyCache;
    if (cached != null) return cached;
    Uint8List? key;
    if (keyFile.existsSync()) {
      final raw = keyFile.readAsBytesSync();
      if (Platform.isWindows) {
        if (raw.length == 32) {
          // Legacy unwrapped key from older builds: migrate to DPAPI now.
          key = raw;
          _writeKeyFile(key);
        } else {
          key = _Dpapi.unprotect(raw);
          if (key.length != 32) {
            throw StateError('Некорректный ключ хранилища секретов.');
          }
        }
      } else {
        if (raw.length != 32) {
          throw StateError('Некорректный ключ хранилища секретов.');
        }
        key = raw;
      }
    } else {
      final rnd = Random.secure();
      key = Uint8List.fromList(List<int>.generate(32, (_) => rnd.nextInt(256)));
      _writeKeyFile(key);
    }
    _keyCache = key;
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
          final clear = await _crypto.decryptBytes(raw, _key());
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
    final encrypted = await _crypto.encryptBytes(clear, _key());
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
  Future<void> write(String key, String value) => _serialize(() async {
    final map = Map<String, String>.of(await _load());
    map[key] = value;
    await _save(map);
  });

  @override
  Future<String?> read(String key) =>
      _serialize(() async => (await _load())[key]);

  @override
  Future<void> delete(String key) => _serialize(() async {
    final map = Map<String, String>.of(await _load());
    if (map.remove(key) != null) await _save(map);
  });
}
