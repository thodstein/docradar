import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/app/settings.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/crypto/recovery_key.dart';
import 'package:docradar/core/crypto/vault_manager.dart';
import 'package:docradar/core/security/biometric_auth_service.dart';
import 'package:docradar/services/recovery_key_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _FakeBiometricPlatform implements BiometricPlatform {
  _FakeBiometricPlatform({this.promptOnStorageFlag = false});

  final bool promptOnStorageFlag;
  @override
  bool get promptOnStorage => promptOnStorageFlag;
  int readCalls = 0;

  bool available = true;
  bool authResult = true;
  bool throwOnRead = false;
  String? wrapped;
  bool enabled = false;
  int authCalls = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> authenticate(String reason) async {
    authCalls++;
    return authResult;
  }

  @override
  Future<String?> readWrappedDek() async {
    readCalls++;
    if (throwOnRead) {
      throw PlatformException(code: 'KeyPermanentlyInvalidatedException');
    }
    return wrapped;
  }

  @override
  Future<void> writeWrappedDek(String value) async => wrapped = value;

  @override
  Future<void> deleteWrappedDek() async => wrapped = null;

  @override
  Future<bool> readEnabledFlag() async => enabled;

  @override
  Future<void> writeEnabledFlag(bool value) async => enabled = value;

  @override
  Future<void> deleteEnabledFlag() async => enabled = false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final crypto = DefaultCryptoService();
  late Directory tmpRoot;

  setUp(() {
    tmpRoot = Directory.systemTemp.createTempSync('docradar_e1_');
  });

  tearDown(() {
    try {
      if (tmpRoot.existsSync()) tmpRoot.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('E1 BiometricAuthService', () {
    test('enable wraps DEK, unlock returns it and refresh rewraps', () async {
      final platform = _FakeBiometricPlatform();
      final service = BiometricAuthService(platform: platform);
      final dek = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      expect(await service.isEnabled(), isFalse);
      await service.enable(dek);
      expect(await service.isEnabled(), isTrue);
      expect(platform.wrapped, base64Encode(dek));
      final result = await service.unlock();
      expect(result.status, BiometricUnlockStatus.success);
      expect(result.dek, dek);
      final next = Uint8List.fromList(List<int>.filled(32, 7));
      await service.refresh(next);
      expect(platform.wrapped, base64Encode(next));
      await service.disable();
      expect(await service.isEnabled(), isFalse);
      expect(platform.wrapped, isNull);
    });

    test('5 failed attempts force master-password fallback', () async {
      final platform = _FakeBiometricPlatform()..authResult = false;
      final service = BiometricAuthService(platform: platform);
      await service.enable(Uint8List(32));
      for (var i = 0; i < 4; i++) {
        final r = await service.unlock();
        expect(r.status, BiometricUnlockStatus.cancelled);
      }
      final fifth = await service.unlock();
      expect(fifth.status, BiometricUnlockStatus.fallbackToPassword);
      expect(service.fallbackToPasswordRequired, isTrue);
      final sixth = await service.unlock();
      expect(sixth.status, BiometricUnlockStatus.fallbackToPassword);
      expect(platform.authCalls, 5);
      expect(await service.confirm('danger'), isFalse);
    });

    test(
      'Keystore invalidation removes binding and requires password',
      () async {
        final platform = _FakeBiometricPlatform()..throwOnRead = true;
        final service = BiometricAuthService(platform: platform);
        await service.enable(Uint8List(32));
        final result = await service.unlock();
        expect(result.status, BiometricUnlockStatus.invalidated);
        expect(await service.isEnabled(), isFalse);
        expect(platform.wrapped, isNull);
      },
    );

    test('confirm performs step-up biometric check', () async {
      final platform = _FakeBiometricPlatform();
      final service = BiometricAuthService(platform: platform);
      await service.enable(Uint8List(32));
      expect(await service.confirm('Снять Legal Hold'), isTrue);
      platform.authResult = false;
      expect(await service.confirm('Снять Legal Hold'), isFalse);
    });

    test(
      'strong-storage platforms confirm via Keystore read, not local_auth',
      () async {
        final platform = _FakeBiometricPlatform(promptOnStorageFlag: true);
        final service = BiometricAuthService(platform: platform);
        await service.enable(Uint8List(32));
        final before = platform.readCalls;
        expect(await service.confirm('Снять Legal Hold'), isTrue);
        expect(platform.readCalls, before + 1);
        expect(platform.authCalls, 0);
        platform.wrapped = null;
        expect(await service.confirm('Снять Legal Hold'), isFalse);

        // Prompt cancellations/negative button/lockout keep the binding.
        expect(
          LocalAuthBiometricPlatform.isPromptFailure(
            'Exception encountered',
            'Biometric authentication error [13]: Отмена',
            null,
          ),
          isTrue,
        );
        expect(
          LocalAuthBiometricPlatform.isPromptFailure(
            'Exception encountered',
            'Biometric authentication error [7]: Lockout',
            null,
          ),
          isTrue,
        );
        expect(
          LocalAuthBiometricPlatform.isPromptFailure(
            'Exception encountered',
            'Key permanently invalidated',
            'KeyPermanentlyInvalidatedException',
          ),
          isFalse,
        );
      },
    );
  });

  group('E1 RecoveryKeyService', () {
    VaultManager newVault() => VaultManager(
      crypto: crypto,
      vaultDir: Directory(p.join(tmpRoot.path, 'vault')),
      kdfParams: KdfParams.fast,
    );

    test(
      '24-word phrase, DEK wrap, password reset and record decryption',
      () async {
        final vault = newVault();
        final created = await vault.createVault('Master#Pass123');
        final service = RecoveryKeyService(vault: vault, crypto: crypto);
        expect(created.recoveryKey.split(' ').length, 24);
        expect(await service.verifyPhrase(created.recoveryKey), isTrue);
        expect(
          await service.verifyPhrase(RecoveryKeyService.generatePhrase()),
          isFalse,
        );
        final dek = Uint8List.fromList(vault.dek);
        final record = await crypto.encryptBytes(
          Uint8List.fromList(utf8.encode('Секретная запись № 42')),
          dek,
        );
        vault.lock();
        expect(await vault.verifyPassword('Master#Pass123'), isTrue);
        expect(await vault.verifyPassword('Wrong#Pass123'), isFalse);
        await service.resetMasterPassword(created.recoveryKey, 'NewMaster#456');
        expect(vault.isUnlocked, isTrue);
        expect(vault.dek, dek);
        final clear = await crypto.decryptBytes(record, vault.dek);
        expect(utf8.decode(clear), 'Секретная запись № 42');
        vault.lock();
        expect(
          () => vault.unlockWithPassword('Master#Pass123'),
          throwsA(isA<CryptoException>()),
        );
        await vault.unlockWithPassword('NewMaster#456');
        expect(vault.dek, dek);
        final rotated = await service.rotate();
        expect(rotated, isNot(created.recoveryKey));
        expect(await service.verifyPhrase(rotated), isTrue);
      },
    );

    test(
      'QR payload round-trips and printable PDF sheet is generated',
      () async {
        final vault = newVault();
        final created = await vault.createVault('Master#Pass123');
        final service = RecoveryKeyService(vault: vault, crypto: crypto);
        final payload = RecoveryKeyService.qrPayload(created.recoveryKey);
        expect(payload, startsWith('docradar://recovery?words='));
        expect(
          RecoveryKeyService.phraseFromQr(payload),
          created.recoveryKey.toLowerCase(),
        );
        expect(
          RecoveryKeyService.phraseFromQr(created.recoveryKey),
          created.recoveryKey.toLowerCase(),
        );
        expect(RecoveryKeyService.phraseFromQr('not a recovery key'), isNull);
        final pdf = await service.buildRecoverySheetPdf(
          created.recoveryKey,
          generatedAt: DateTime(2026, 12, 24),
        );
        expect(pdf.length, greaterThan(1000));
        expect(ascii.decode(pdf.sublist(0, 4)), '%PDF');
        expect(
          RecoveryKeyService.buildTextSheet(created.recoveryKey),
          contains('Лист экстренного доступа'),
        );
        expect(
          () => service.buildRecoverySheetPdf('too short'),
          throwsA(isA<RecoveryKeyFormatException>()),
        );
      },
    );
  });

  group('E1 AppSettings defaults', () {
    test('secure defaults and new fields survive JSON round-trip', () {
      final s = AppSettings();
      expect(s.secureScreen, isTrue);
      expect(s.pauseAutoLockMinutes, 1);
      expect(s.trashRetentionDays, 90);
      expect(s.telegramEnabled, isFalse);
      expect(s.webAccessEnabled, isFalse);
      expect(s.webAccessPort, 47821);
      expect(s.webIdleTimeoutMinutes, 10);
      final restored = AppSettings.fromJson({
        ...s.toJson(),
        'secure_screen_version': 2,
        'secure_screen': false,
        'pause_auto_lock_minutes': 0,
        'trash_retention_days': 30,
        'telegram_enabled': true,
        'telegram_chat_id': '123',
        'web_access_enabled': true,
        'web_access_port': 48000,
        'web_access_pin': '123456',
        'web_access_mode': 'named',
        'web_access_domain': 'docs.example.ru',
        'web_idle_timeout_minutes': 30,
      });
      expect(restored.secureScreen, isFalse);
      expect(restored.pauseAutoLockMinutes, 0);
      expect(restored.trashRetentionDays, 30);
      expect(restored.telegramEnabled, isTrue);
      expect(restored.telegramChatId, '123');
      expect(restored.webAccessEnabled, isTrue);
      expect(restored.webAccessPort, 48000);
      expect(restored.webAccessPin, '123456');
      expect(restored.webAccessMode, 'named');
      expect(restored.webAccessDomain, 'docs.example.ru');
      expect(restored.webIdleTimeoutMinutes, 30);
      // Missing secure_screen and legacy v1 settings migrate to FLAG_SECURE on.
      expect(AppSettings.fromJson(const {}).secureScreen, isTrue);
      expect(
        AppSettings.fromJson(const {
          'secure_screen': false,
          'secure_screen_version': 1,
        }).secureScreen,
        isTrue,
      );
      expect(
        AppSettings.fromJson(const {
          'secure_screen': false,
          'secure_screen_version': 2,
        }).secureScreen,
        isFalse,
      );
    });
  });
}
