import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../utils/safe_log.dart';
import 'crypto_service.dart';
import 'recovery_key.dart';

/// Pluggable OS secure storage (Android Keystore / Windows Credential Manager).
abstract interface class SecureKeyStore {
  Future<void> write(String key, String value);
  Future<String?> read(String key);
  Future<void> delete(String key);
}

class MemorySecureKeyStore implements SecureKeyStore {
  final Map<String, String> _values = {};
  @override
  Future<void> write(String key, String value) async => _values[key] = value;
  @override
  Future<String?> read(String key) async => _values[key];
  @override
  Future<void> delete(String key) async => _values.remove(key);
}

class VaultMeta {
  VaultMeta({
    required this.vaultId,
    required this.schemaVersion,
    required this.createdAt,
    required this.kdf,
    required this.saltB64,
    required this.wrappedDek,
    required this.recoveryWrappedDek,
    required this.vaultKcv,
  });

  final String vaultId;
  final int schemaVersion;
  final int createdAt;
  final KdfParams kdf;
  final String saltB64;
  final WrappedKey wrappedDek;
  final WrappedKey recoveryWrappedDek;
  final String vaultKcv;

  Map<String, dynamic> toJson() => {
    'v': 1,
    'vault_id': vaultId,
    'schema_version': schemaVersion,
    'created_at': createdAt,
    'kdf': kdf.toJson(),
    'salt_b64': saltB64,
    'wrapped_dek': wrappedDek.toJson(),
    'recovery_wrapped_dek': recoveryWrappedDek.toJson(),
    'vault_kcv': vaultKcv,
  };

  factory VaultMeta.fromJson(Map<String, dynamic> json) => VaultMeta(
    vaultId: json['vault_id'] as String,
    schemaVersion: (json['schema_version'] as num?)?.toInt() ?? 1,
    createdAt: (json['created_at'] as num?)?.toInt() ?? 0,
    kdf: KdfParams.fromJson(
      ((json['kdf'] as Map?) ?? const {}).cast<String, dynamic>(),
    ),
    saltB64: json['salt_b64'] as String,
    wrappedDek: WrappedKey.fromJson(
      (json['wrapped_dek'] as Map).cast<String, dynamic>(),
    ),
    recoveryWrappedDek: WrappedKey.fromJson(
      (json['recovery_wrapped_dek'] as Map).cast<String, dynamic>(),
    ),
    vaultKcv: json['vault_kcv'] as String,
  );

  Uint8List get salt => Uint8List.fromList(base64Decode(saltB64));
}

class CreateVaultResult {
  const CreateVaultResult({required this.meta, required this.recoveryKey});
  final VaultMeta meta;
  final String recoveryKey;
}

/// Owns the on-disk vault identity, unlocks the 256-bit DEK and derives
/// purpose-specific subkeys (database, sync deltas, backups).
class VaultManager {
  VaultManager({
    required this.crypto,
    required this.vaultDir,
    SecureKeyStore? secureStore,
    KdfParams? kdfParams,
    Uuid? uuid,
  }) : secureStore = secureStore ?? MemorySecureKeyStore(),
       kdfParams = kdfParams ?? KdfParams.production,
       _uuid = uuid ?? const Uuid();

  final CryptoService crypto;
  final Directory vaultDir;
  final SecureKeyStore secureStore;
  final KdfParams kdfParams;
  final Uuid _uuid;

  static const _biometricKey = 'docradar.biometric.dek.v1';
  static const _vaultSchemaVersion = 1;

  Uint8List? _dek;
  VaultMeta? _meta;

  bool get hasVault => metaFile.existsSync();
  VaultMeta? get meta => _meta ?? (hasVault ? _readMeta() : null);
  bool get isUnlocked => _dek != null;
  Uint8List get dek {
    final key = _dek;
    if (key == null) throw const CryptoException('Хранилище заблокировано.');
    return key;
  }

  String get vaultId => meta?.vaultId ?? '';
  String get kcv => meta?.vaultKcv ?? '';

  File get metaFile => File(p.join(vaultDir.path, 'vault_meta.json'));
  File get dbFile => File(
    p.join(
      vaultDir.path,
      'vault_${vaultId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}.db',
    ),
  );
  Directory get blobsDir => Directory(p.join(vaultDir.path, 'blobs'));
  Directory get tempDir => Directory(p.join(vaultDir.path, 'tmp'));
  File get deviceFile => File(p.join(vaultDir.path, 'device.json'));

  VaultMeta _readMeta() => VaultMeta.fromJson(
    (jsonDecode(metaFile.readAsStringSync()) as Map).cast<String, dynamic>(),
  );

  Future<void> _writeMeta(VaultMeta meta) async {
    vaultDir.createSync(recursive: true);
    final tmp = File('${metaFile.path}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(meta.toJson()),
      flush: true,
    );
    if (metaFile.existsSync()) await metaFile.delete();
    await tmp.rename(metaFile.path);
    _meta = meta;
  }

  Future<CreateVaultResult> createVault(String masterPassword) async {
    if (masterPassword.length < 8) {
      throw const CryptoException(
        'Мастер-пароль должен содержать минимум 8 символов.',
      );
    }
    if (hasVault) {
      throw const CryptoException('Хранилище уже создано.');
    }
    final vaultId = _uuid.v4();
    final salt = randomBytes(16);
    final dek = randomBytes(32);
    final recoveryKey = crypto.generateRecoveryKey();
    final kek = await crypto.deriveKek(masterPassword, salt, params: kdfParams);
    final wrapped = await crypto.wrapKey(dek, kek);
    _wipe(kek);
    final recoveryWrapped = await crypto.wrapDekWithRecoveryKey(
      dek,
      recoveryKey,
    );
    final meta = VaultMeta(
      vaultId: vaultId,
      schemaVersion: _vaultSchemaVersion,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      kdf: kdfParams,
      saltB64: base64Encode(salt),
      wrappedDek: wrapped,
      recoveryWrappedDek: recoveryWrapped,
      vaultKcv: crypto.computeKcv(dek),
    );
    await _writeMeta(meta);
    blobsDir.createSync(recursive: true);
    tempDir.createSync(recursive: true);
    _dek = Uint8List.fromList(dek);
    _wipe(dek);
    SafeLog.info('Vault created', name: 'vault');
    return CreateVaultResult(meta: meta, recoveryKey: recoveryKey);
  }

  /// Creates a local vault identity around an existing DEK. Used when a second
  /// device joins a vault through the pairing QR flow: both devices keep the
  /// same 256-bit DEK, so their SQLCipher, sync and backup subkeys match.
  Future<CreateVaultResult> createVaultFromDek(
    String masterPassword,
    Uint8List dek, {
    String? vaultId,
  }) async {
    if (masterPassword.length < 8) {
      throw const CryptoException(
        'Мастер-пароль должен содержать минимум 8 символов.',
      );
    }
    if (hasVault) {
      throw const CryptoException('Хранилище уже создано.');
    }
    if (dek.length != 32) {
      throw const CryptoException('Некорректный ключ хранилища.');
    }
    final vid = (vaultId != null && vaultId.isNotEmpty) ? vaultId : _uuid.v4();
    final salt = randomBytes(16);
    final recoveryKey = crypto.generateRecoveryKey();
    final kek = await crypto.deriveKek(masterPassword, salt, params: kdfParams);
    final wrapped = await crypto.wrapKey(dek, kek);
    _wipe(kek);
    final recoveryWrapped = await crypto.wrapDekWithRecoveryKey(
      dek,
      recoveryKey,
    );
    final meta = VaultMeta(
      vaultId: vid,
      schemaVersion: _vaultSchemaVersion,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      kdf: kdfParams,
      saltB64: base64Encode(salt),
      wrappedDek: wrapped,
      recoveryWrappedDek: recoveryWrapped,
      vaultKcv: crypto.computeKcv(dek),
    );
    await _writeMeta(meta);
    blobsDir.createSync(recursive: true);
    tempDir.createSync(recursive: true);
    _dek = Uint8List.fromList(dek);
    SafeLog.info('Vault joined via pairing', name: 'vault');
    return CreateVaultResult(meta: meta, recoveryKey: recoveryKey);
  }

  Future<void> unlockWithPassword(String masterPassword) async {
    final m = meta;
    if (m == null) throw const CryptoException('Хранилище ещё не создано.');
    final kek = await crypto.deriveKek(masterPassword, m.salt, params: m.kdf);
    Uint8List dek;
    try {
      dek = await crypto.unwrapKey(m.wrappedDek, kek);
    } catch (_) {
      throw const CryptoException('Неверный мастер-пароль.');
    } finally {
      _wipe(kek);
    }
    _verifyAndInstall(dek, m);
  }

  Future<void> unlockWithRecoveryKey(String recoveryKey) async {
    final m = meta;
    if (m == null) throw const CryptoException('Хранилище ещё не создано.');
    Uint8List dek;
    try {
      dek = await crypto.unwrapDekWithRecoveryKey(
        m.recoveryWrappedDek,
        recoveryKey,
      );
    } on RecoveryKeyFormatException {
      rethrow;
    } catch (_) {
      throw const CryptoException(
        'Ключ восстановления не подходит к этому хранилищу.',
      );
    }
    _verifyAndInstall(dek, m);
  }

  /// Installs a DEK obtained through a hardware-backed biometric unlock.
  Future<void> unlockWithDek(Uint8List dek) async {
    final m = meta;
    if (m == null) throw const CryptoException('Хранилище ещё не создано.');
    if (dek.length != 32) {
      throw const CryptoException('Некорректный ключ хранилища.');
    }
    _verifyAndInstall(Uint8List.fromList(dek), m);
  }

  /// Checks the master password without keeping the vault unlocked. Used for
  /// step-up confirmation of dangerous actions.
  Future<bool> verifyPassword(String masterPassword) async {
    final m = meta;
    if (m == null) return false;
    final kek = await crypto.deriveKek(masterPassword, m.salt, params: m.kdf);
    try {
      final dek = await crypto.unwrapKey(m.wrappedDek, kek);
      final ok = crypto.computeKcv(dek) == m.vaultKcv;
      _wipe(dek);
      return ok;
    } catch (_) {
      return false;
    } finally {
      _wipe(kek);
    }
  }

  void _verifyAndInstall(Uint8List dek, VaultMeta m) {
    final kcv = crypto.computeKcv(dek);
    if (kcv != m.vaultKcv) {
      _wipe(dek);
      throw const CryptoException('Проверочный тег хранилища не совпадает.');
    }
    _dek?.let(_wipe);
    _dek = Uint8List.fromList(dek);
    _wipe(dek);
    tempDir.createSync(recursive: true);
    SafeLog.info('Vault unlocked', name: 'vault');
  }

  /// Changes the master password; requires the current password or an
  /// unlocked vault. Generates a fresh salt and re-wraps the same DEK.
  Future<void> changeMasterPassword(
    String newPassword, {
    String? currentPassword,
  }) async {
    if (newPassword.length < 8) {
      throw const CryptoException(
        'Новый мастер-пароль должен содержать минимум 8 символов.',
      );
    }
    final m = meta;
    if (m == null) throw const CryptoException('Хранилище ещё не создано.');
    Uint8List dek;
    if (currentPassword != null) {
      final oldKek = await crypto.deriveKek(
        currentPassword,
        m.salt,
        params: m.kdf,
      );
      try {
        dek = await crypto.unwrapKey(m.wrappedDek, oldKek);
      } catch (_) {
        throw const CryptoException('Текущий мастер-пароль указан неверно.');
      } finally {
        _wipe(oldKek);
      }
    } else {
      dek = Uint8List.fromList(this.dek);
    }
    final newSalt = randomBytes(16);
    final newKek = await crypto.deriveKek(
      newPassword,
      newSalt,
      params: kdfParams,
    );
    final wrapped = await crypto.wrapKey(dek, newKek);
    _wipe(newKek);
    final updated = VaultMeta(
      vaultId: m.vaultId,
      schemaVersion: m.schemaVersion,
      createdAt: m.createdAt,
      kdf: kdfParams,
      saltB64: base64Encode(newSalt),
      wrappedDek: wrapped,
      recoveryWrappedDek: m.recoveryWrappedDek,
      vaultKcv: m.vaultKcv,
    );
    _wipe(dek);
    await _writeMeta(updated);
    // Biometric cache must be refreshed because the KEK changed, not the DEK.
    if (await secureStore.read(_biometricKey) != null) {
      await secureStore.write(_biometricKey, base64Encode(this.dek));
    }
  }

  Future<void> resetMasterPasswordWithRecoveryKey(
    String recoveryKey,
    String newPassword,
  ) async {
    final m = meta;
    if (m == null) throw const CryptoException('Хранилище ещё не создано.');
    if (newPassword.length < 8) {
      throw const CryptoException(
        'Новый мастер-пароль должен содержать минимум 8 символов.',
      );
    }
    Uint8List dek;
    try {
      dek = await crypto.unwrapDekWithRecoveryKey(
        m.recoveryWrappedDek,
        recoveryKey,
      );
    } on RecoveryKeyFormatException {
      rethrow;
    } catch (_) {
      throw const CryptoException(
        'Ключ восстановления не подходит к этому хранилищу.',
      );
    }
    final newSalt = randomBytes(16);
    final newKek = await crypto.deriveKek(
      newPassword,
      newSalt,
      params: kdfParams,
    );
    final wrapped = await crypto.wrapKey(dek, newKek);
    _wipe(newKek);
    final updated = VaultMeta(
      vaultId: m.vaultId,
      schemaVersion: m.schemaVersion,
      createdAt: m.createdAt,
      kdf: kdfParams,
      saltB64: base64Encode(newSalt),
      wrappedDek: wrapped,
      recoveryWrappedDek: m.recoveryWrappedDek,
      vaultKcv: m.vaultKcv,
    );
    _verifyAndInstall(dek, updated);
    _wipe(dek);
    await _writeMeta(updated);
  }

  Future<String> regenerateRecoveryKey() async {
    final m = meta;
    if (m == null) throw const CryptoException('Хранилище ещё не создано.');
    final recoveryKey = crypto.generateRecoveryKey();
    final wrapped = await crypto.wrapDekWithRecoveryKey(dek, recoveryKey);
    await _writeMeta(
      VaultMeta(
        vaultId: m.vaultId,
        schemaVersion: m.schemaVersion,
        createdAt: m.createdAt,
        kdf: m.kdf,
        saltB64: m.saltB64,
        wrappedDek: m.wrappedDek,
        recoveryWrappedDek: wrapped,
        vaultKcv: m.vaultKcv,
      ),
    );
    return recoveryKey;
  }

  Future<void> enableBiometrics() async {
    await secureStore.write(_biometricKey, base64Encode(dek));
  }

  Future<void> disableBiometrics() async {
    await secureStore.delete(_biometricKey);
  }

  Future<bool> get biometricsEnabled async =>
      (await secureStore.read(_biometricKey)) != null;

  Future<bool> unlockWithBiometrics() async {
    final cached = await secureStore.read(_biometricKey);
    final m = meta;
    if (cached == null || m == null) return false;
    try {
      final dek = Uint8List.fromList(base64Decode(cached));
      _verifyAndInstall(dek, m);
      return true;
    } catch (_) {
      return false;
    }
  }

  void lock() {
    final key = _dek;
    if (key != null) _wipe(key);
    _dek = null;
    SafeLog.info('Vault locked', name: 'vault');
  }

  /// Derives a purpose-specific 32-byte subkey from the DEK.
  Uint8List subkey(String purpose) => crypto.hkdf(dek, purpose);

  Uint8List get dbKey => subkey('sqlcipher');
  Uint8List get syncKey => subkey('sync');
  Uint8List get deltaKey => subkey('deltas');
  Uint8List get backupKey => subkey('backup');

  // TZ v2.0 §3.1 HKDF-SHA256 subkey hierarchy.
  Uint8List get vaultBlobsKeyV2 => subkey('docradar-vault-blobs-v2');
  Uint8List get tgPayloadKeyV2 => subkey('docradar-telegram-payload-v2');
  Uint8List get controlAuthSeedV2 => subkey('docradar-control-auth-v2');
  Uint8List get devicePairingSeedV2 => subkey('docradar-device-pairing-v2');
  Uint8List get aiSecretsKeyV2 => subkey('docradar-ai-secrets-storage-v2');

  static void _wipe(Uint8List bytes) {
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = 0;
    }
  }
}

extension _NullableLet<T extends Object> on T? {
  void let(void Function(T value) fn) {
    final v = this;
    if (v != null) fn(v);
  }
}
