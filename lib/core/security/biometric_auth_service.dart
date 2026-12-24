import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Outcome of a biometric unlock / confirmation attempt.
enum BiometricUnlockStatus {
  success,
  cancelled,
  failed,
  fallbackToPassword,
  invalidated,
  unavailable,
}

class BiometricUnlockResult {
  const BiometricUnlockResult(this.status, {this.dek});

  final BiometricUnlockStatus status;

  /// Unwrapped DEK; only present for [BiometricUnlockStatus.success].
  final Uint8List? dek;

  bool get isSuccess => status == BiometricUnlockStatus.success;
}

/// Platform contract behind [BiometricAuthService].
///
/// The production implementation uses `local_auth` for a Class 3 biometric
/// prompt and a dedicated `flutter_secure_storage` instance backed by an
/// Android Keystore biometric key for the wrapped DEK.
abstract interface class BiometricPlatform {
  /// True when the secure-storage implementation itself shows a biometric
  /// prompt on read/write (Android AES-GCM Keystore biometric key), so the
  /// service must not call [authenticate] separately and double-prompt.
  bool get promptOnStorage;

  Future<bool> isAvailable();
  Future<bool> authenticate(String reason);
  Future<String?> readWrappedDek();
  Future<void> writeWrappedDek(String value);
  Future<void> deleteWrappedDek();
  Future<bool> readEnabledFlag();
  Future<void> writeEnabledFlag(bool enabled);
  Future<void> deleteEnabledFlag();
}

/// Thrown by a platform storage read when the user cancels the system
/// biometric prompt (must not invalidate the stored binding).
class BiometricPromptCancelled implements Exception {
  const BiometricPromptCancelled();
}

/// Default platform implementation. On Android the wrapped DEK is encrypted
/// with a hardware AES-GCM Keystore key (`AndroidOptions.biometric`) and the
/// marker lives in ordinary secure storage so startup never triggers a prompt.
class LocalAuthBiometricPlatform implements BiometricPlatform {
  LocalAuthBiometricPlatform({
    LocalAuthentication? localAuth,
    FlutterSecureStorage? metaStorage,
    FlutterSecureStorage? biometricStorage,
  }) : _localAuth = localAuth ?? LocalAuthentication(),
       _meta = metaStorage ?? const FlutterSecureStorage(),
       _bio =
           biometricStorage ??
           const FlutterSecureStorage(
             aOptions: AndroidOptions.biometric(
               enforceBiometrics: true,
               // A fresh Keystore cipher + BiometricPrompt on every read/write;
               // caching the cipher would silently skip the prompt on the
               // second unlock within the same process.
               requireBiometricsPerOperation: true,
               resetOnError: false,
               biometricType: AndroidBiometricType.strongBiometricOnly,
               biometricPromptTitle: 'Разблокировать DocRadar',
               biometricPromptSubtitle: 'Подтвердите личность',
               biometricPromptNegativeButton: 'Мастер-пароль',
             ),
           );

  static const String enabledKey = 'docradar.biometric.enabled.v2';
  static const String wrappedDekKey = 'biometric_wrapped_dek';
  static const String legacyWrappedKey = 'docradar.biometric.dek.v1';

  final LocalAuthentication _localAuth;
  final FlutterSecureStorage _meta;
  final FlutterSecureStorage _bio;

  bool get _supportedOs => Platform.isAndroid || Platform.isIOS;

  @override
  bool get promptOnStorage => Platform.isAndroid;

  @override
  Future<bool> isAvailable() async {
    if (!_supportedOs) return false;
    try {
      final supported = await _localAuth.isDeviceSupported();
      final canCheck = await _localAuth.canCheckBiometrics;
      final available = await _localAuth.getAvailableBiometrics();
      if (Platform.isAndroid) {
        // E1 requires Class 3 strong biometrics; weak face unlock must not
        // expose the enable/unlock button.
        return supported &&
            canCheck &&
            available.contains(BiometricType.strong);
      }
      return supported && canCheck && available.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _localAuth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } on LocalAuthException catch (e) {
      if (e.code == LocalAuthExceptionCode.temporaryLockout ||
          e.code == LocalAuthExceptionCode.biometricLockout) {
        return false;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> readWrappedDek() async {
    try {
      final value = await _bio.read(key: wrappedDekKey);
      if (value != null && value.isNotEmpty) return value;
      // One-time migration from the legacy key name.
      final legacy = await _meta.read(key: legacyWrappedKey);
      if (legacy != null && legacy.isNotEmpty) {
        await _bio.write(key: wrappedDekKey, value: legacy);
        await _meta.delete(key: legacyWrappedKey);
        return legacy;
      }
      return null;
    } on PlatformException catch (e) {
      if (isPromptFailure(e.code, e.message ?? '', e.details?.toString())) {
        throw const BiometricPromptCancelled();
      }
      // Key permanently invalidated (biometric enrollment changed) or the
      // Keystore entry was wiped by the OS.
      await deleteWrappedDek();
      await deleteEnabledFlag();
      rethrow;
    }
  }

  /// Classifies flutter_secure_storage PlatformException errors. Prompt
  /// cancellations/negative button/lockout/transient auth errors must keep the
  /// stored binding; only real Keystore/key failures invalidate it.
  static bool isPromptFailure(String code, String message, String? details) {
    final raw = '$code $message ${details ?? ''}'.toLowerCase();
    if (raw.contains('biometric authentication error [') ||
        raw.contains('biometric_unavailable') ||
        raw.contains('cancel') ||
        raw.contains('negative') ||
        raw.contains('отмен') ||
        raw.contains('lockout') ||
        raw.contains('timeout') ||
        raw.contains('unable to process')) {
      return true;
    }
    return false;
  }

  @override
  Future<void> writeWrappedDek(String value) =>
      _bio.write(key: wrappedDekKey, value: value);

  @override
  Future<void> deleteWrappedDek() async {
    try {
      await _bio.delete(key: wrappedDekKey);
    } catch (_) {}
    try {
      await _meta.delete(key: legacyWrappedKey);
    } catch (_) {}
  }

  @override
  Future<bool> readEnabledFlag() async {
    try {
      return await _meta.read(key: enabledKey) == '1';
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> writeEnabledFlag(bool enabled) async {
    if (enabled) {
      await _meta.write(key: enabledKey, value: '1');
    } else {
      await _meta.delete(key: enabledKey);
    }
  }

  @override
  Future<void> deleteEnabledFlag() async {
    try {
      await _meta.delete(key: enabledKey);
    } catch (_) {}
  }
}

/// Orchestrates biometric enable/unlock/step-up confirmation with a strict
/// fallback to the master password after five failed attempts and graceful
/// handling of Keystore invalidation.
class BiometricAuthService {
  BiometricAuthService({BiometricPlatform? platform})
    : platform = platform ?? LocalAuthBiometricPlatform();

  final BiometricPlatform platform;

  static const int maxFailedAttempts = 5;
  int _failedAttempts = 0;

  int get failedAttempts => _failedAttempts;
  bool get fallbackToPasswordRequired => _failedAttempts >= maxFailedAttempts;

  bool get promptOnStorage => platform.promptOnStorage;

  Future<bool> isAvailable() async {
    try {
      return await platform.isAvailable();
    } catch (_) {
      return false;
    }
  }

  Future<bool> isEnabled() async {
    try {
      return await platform.readEnabledFlag();
    } catch (_) {
      return false;
    }
  }

  Future<void> enable(Uint8List dek) async {
    if (dek.length != 32) {
      throw ArgumentError.value(dek.length, 'dek', 'expected 32 bytes');
    }
    await platform.writeWrappedDek(base64Encode(dek));
    await platform.writeEnabledFlag(true);
    _failedAttempts = 0;
  }

  /// Re-wraps the existing DEK after a master-password change; does nothing
  /// when biometrics are off.
  Future<void> refresh(Uint8List dek) async {
    if (!await isEnabled()) return;
    await platform.writeWrappedDek(base64Encode(dek));
  }

  Future<void> disable() async {
    await platform.deleteWrappedDek();
    await platform.deleteEnabledFlag();
    _failedAttempts = 0;
  }

  /// Removes a stale/invalidated biometric binding. The user must enter the
  /// master password and re-enable biometrics afterwards.
  Future<void> invalidate() async {
    await platform.deleteWrappedDek();
    await platform.deleteEnabledFlag();
    _failedAttempts = 0;
  }

  void resetAttempts() => _failedAttempts = 0;

  Future<BiometricUnlockResult> unlock() async {
    if (!await isEnabled()) {
      return const BiometricUnlockResult(BiometricUnlockStatus.unavailable);
    }
    if (fallbackToPasswordRequired) {
      return const BiometricUnlockResult(
        BiometricUnlockStatus.fallbackToPassword,
      );
    }
    if (!await isAvailable()) {
      return const BiometricUnlockResult(BiometricUnlockStatus.unavailable);
    }
    if (!platform.promptOnStorage) {
      bool ok;
      try {
        ok = await platform.authenticate('Разблокировать DocRadar');
      } catch (_) {
        ok = false;
      }
      if (!ok) {
        _failedAttempts++;
        return BiometricUnlockResult(
          fallbackToPasswordRequired
              ? BiometricUnlockStatus.fallbackToPassword
              : BiometricUnlockStatus.cancelled,
        );
      }
    }
    String? wrapped;
    try {
      // On Android the secure-storage read itself shows the single
      // BiometricPrompt bound to the hardware Keystore key.
      wrapped = await platform.readWrappedDek();
    } on BiometricPromptCancelled {
      _failedAttempts++;
      return BiometricUnlockResult(
        fallbackToPasswordRequired
            ? BiometricUnlockStatus.fallbackToPassword
            : BiometricUnlockStatus.cancelled,
      );
    } on PlatformException {
      await invalidate();
      return const BiometricUnlockResult(BiometricUnlockStatus.invalidated);
    } catch (_) {
      await invalidate();
      return const BiometricUnlockResult(BiometricUnlockStatus.invalidated);
    }
    if (wrapped == null || wrapped.isEmpty) {
      await invalidate();
      return const BiometricUnlockResult(BiometricUnlockStatus.invalidated);
    }
    try {
      final dek = Uint8List.fromList(base64Decode(wrapped));
      if (dek.length != 32) throw const FormatException('bad dek length');
      _failedAttempts = 0;
      return BiometricUnlockResult(BiometricUnlockStatus.success, dek: dek);
    } catch (_) {
      await invalidate();
      return const BiometricUnlockResult(BiometricUnlockStatus.invalidated);
    }
  }

  /// Step-up confirmation for dangerous actions (removing Legal Hold, viewing
  /// the Recovery Key, bulk deletion, leaving Inspection mode). Returns false
  /// when biometrics are unavailable/disabled or the attempt fails; callers
  /// then fall back to the master-password dialog.
  Future<bool> confirm(String reason) async {
    if (fallbackToPasswordRequired) return false;
    if (!await isEnabled() || !await isAvailable()) return false;
    // On Android, `local_auth` BiometricPrompt allows BIOMETRIC_WEAK. Using
    // the hardware Keystore entry instead enforces strongBiometricOnly for
    // dangerous step-up actions (Legal Hold, Recovery Key, bulk delete).
    if (platform.promptOnStorage) {
      try {
        final wrapped = await platform.readWrappedDek();
        if (wrapped == null || wrapped.isEmpty) return false;
        _failedAttempts = 0;
        return true;
      } on BiometricPromptCancelled {
        return false;
      } on PlatformException catch (e) {
        if (!LocalAuthBiometricPlatform.isPromptFailure(
          e.code,
          e.message ?? '',
          e.details?.toString(),
        )) {
          await invalidate();
        }
        return false;
      } catch (_) {
        return false;
      }
    }
    bool ok;
    try {
      ok = await platform.authenticate(reason);
    } catch (_) {
      ok = false;
    }
    if (!ok) {
      // Cancelling a step-up prompt must not consume the unlock attempt budget.
      return false;
    }
    _failedAttempts = 0;
    return true;
  }
}
