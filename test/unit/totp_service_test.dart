import 'dart:convert';
import 'dart:typed_data';

import 'package:docradar/core/database/app_database.dart';
import 'package:docradar/core/web_server/web_auth_middleware.dart';
import 'package:docradar/core/webauth/totp_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TotpService (RFC 6238)', () {
    // Official RFC 6238 SHA-1 test secret: "12345678901234567890"
    final rfcSecret = TotpService.base32Encode(
      Uint8List.fromList(utf8.encode('12345678901234567890')),
    );

    test('matches RFC 6238 SHA-1 test vectors', () {
      expect(
        TotpService.generateCode(
          rfcSecret,
          now: DateTime.fromMillisecondsSinceEpoch(59 * 1000, isUtc: true),
          digits: 8,
        ),
        '94287082',
      );
      expect(
        TotpService.generateCode(
          rfcSecret,
          now: DateTime.fromMillisecondsSinceEpoch(
            1111111109 * 1000,
            isUtc: true,
          ),
          digits: 8,
        ),
        '07081804',
      );
    });

    test('verifyCode accepts ±1 step window and blocks replay', () {
      final t0 = DateTime.utc(2026, 12, 26, 10, 0, 15);
      final code = TotpService.generateCode(rfcSecret, now: t0);
      final matched = TotpService.verifyCode(
        rfcSecret,
        code,
        now: t0.add(const Duration(seconds: 25)),
        window: 1,
      );
      expect(matched, isNotNull);
      // Replay of the same step must be rejected.
      expect(
        TotpService.verifyCode(
          rfcSecret,
          code,
          now: t0.add(const Duration(seconds: 25)),
          window: 1,
          lastUsedStep: matched,
        ),
        isNull,
      );
      // Code far outside window must fail.
      expect(
        TotpService.verifyCode(
          rfcSecret,
          code,
          now: t0.add(const Duration(minutes: 5)),
          window: 1,
        ),
        isNull,
      );
    });

    test('generateSecret and buildOtpAuthUri produce valid otpauth URI', () {
      final secret = TotpService.generateSecret();
      expect(secret.length, greaterThanOrEqualTo(32));
      expect(TotpService.base32Decode(secret).length, 20);
      final uri = TotpService.buildOtpAuthUri(
        secret: secret,
        issuer: 'DocRadar',
        account: 'WorkPC',
      );
      expect(uri, startsWith('otpauth://totp/DocRadar:WorkPC?secret=$secret'));
      expect(uri, contains('issuer=DocRadar'));
      expect(uri, contains('digits=6'));
      expect(uri, contains('period=30'));
    });

    test('WebAuthService accepts valid TOTP, rejects replay, and shares 5-attempt lockout', () async {
      final db = AppDatabase.memory();
      addTearDown(() => db.close());
      final secret = TotpService.generateSecret();
      final now = DateTime.utc(2026, 12, 26, 12, 0, 10);
      final auth = WebAuthService(
        db: db,
        pinProvider: () => '999888',
        totpSecretProvider: () => secret,
        now: () => now,
      );
      final totp = TotpService.generateCode(secret, now: now);
      final ok = await auth.verifyPin(totp, clientIp: '10.0.0.2');
      expect(ok.ok, isTrue);

      // Replay rejected.
      final replay = await auth.verifyPin(totp, clientIp: '10.0.0.2');
      expect(replay.ok, isFalse);

      // 4 more failures trigger global 429 lockout (1 replay + 4 wrong = 5).
      for (var i = 0; i < 3; i++) {
        final bad = await auth.verifyPin('000000', clientIp: '10.0.0.2');
        expect(bad.ok, isFalse);
      }
      final locked = await auth.verifyPin('000000', clientIp: '10.0.0.2');
      expect(locked.status, 429);
    });
  });
}
