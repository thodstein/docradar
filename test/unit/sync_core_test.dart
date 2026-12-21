import 'dart:convert';
import 'dart:typed_data';

import 'package:docradar/core/sync/hlc_clock.dart';
import 'package:docradar/core/sync/sync_auth.dart';
import 'package:docradar/core/sync/sync_merge_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HlcClock', () {
    test('ticks are strictly increasing even inside the same millisecond', () {
      final fixed = DateTime.utc(2026, 3, 1, 12, 0, 0, 123);
      final clock = HlcClock(deviceId: 'device-abcdef', now: () => fixed);
      final stamps = List.generate(5, (_) => clock.tick());
      for (var i = 1; i < stamps.length; i++) {
        expect(HlcClock.compare(stamps[i - 1], stamps[i]), lessThan(0));
      }
      expect(stamps.first, startsWith('2026-03-01T12:00:00.123Z-'));
      expect(clock.last, stamps.last);
      final parsed = HlcClock.parse(stamps.last);
      expect(parsed, isNotNull);
      expect(parsed!.wallMs, fixed.millisecondsSinceEpoch);
    });

    test('observing a remote stamp ahead of wall clock keeps local ticks after it', () {
      final fixed = DateTime.utc(2026, 3, 1, 12, 0, 0);
      final clock = HlcClock(deviceId: 'dev-a', now: () => fixed);
      const remote = '2026-03-01T12:05:00.000Z-0002-remote12';
      clock.observe(remote);
      final next = clock.tick();
      expect(HlcClock.compare(remote, next), lessThan(0));
    });

    test('parse rejects malformed stamps', () {
      expect(HlcClock.parse('not-a-stamp'), isNull);
      expect(HlcClock.parse(''), isNull);
    });
  });

  group('SyncAuth', () {
    final key = List<int>.generate(32, (i) => i);
    const device = 'device-1';
    const path = '/api/v1/push';
    final body = utf8.encode(jsonEncode({'items': [1, 2, 3]}));
    final ts = DateTime.utc(2026, 3, 1).millisecondsSinceEpoch;

    test('signature verifies and binds method, path and body', () {
      final sig = SyncAuth.sign(syncKey: key, deviceId: device, tsMs: ts, method: 'POST', path: path, body: body);
      expect(
        SyncAuth.verify(syncKey: key, deviceId: device, tsMs: ts, method: 'POST', path: path, body: body, signature: sig),
        isTrue,
      );
      expect(
        SyncAuth.verify(syncKey: key, deviceId: device, tsMs: ts, method: 'GET', path: path, body: body, signature: sig),
        isFalse,
      );
      expect(
        SyncAuth.verify(syncKey: key, deviceId: device, tsMs: ts, method: 'POST', path: '/api/v1/pull', body: body, signature: sig),
        isFalse,
      );
      expect(
        SyncAuth.verify(syncKey: key, deviceId: device, tsMs: ts, method: 'POST', path: path, body: utf8.encode('{}'), signature: sig),
        isFalse,
      );
      final wrongKey = List<int>.generate(32, (i) => 255 - i);
      expect(
        SyncAuth.verify(syncKey: wrongKey, deviceId: device, tsMs: ts, method: 'POST', path: path, body: body, signature: sig),
        isFalse,
      );
    });

    test('constant time compare and freshness window', () {
      expect(SyncAuth.constantTimeEquals('abc', 'abc'), isTrue);
      expect(SyncAuth.constantTimeEquals('abc', 'abd'), isFalse);
      expect(SyncAuth.constantTimeEquals('abc', 'ab'), isFalse);
      final now = DateTime.utc(2026, 3, 1, 12, 0, 0);
      expect(SyncAuth.isFresh(now.subtract(const Duration(minutes: 2)).millisecondsSinceEpoch, now: now), isTrue);
      expect(SyncAuth.isFresh(now.subtract(const Duration(minutes: 10)).millisecondsSinceEpoch, now: now), isFalse);
      expect(SyncAuth.isFresh(now.add(const Duration(minutes: 10)).millisecondsSinceEpoch, now: now), isFalse);
    });

    test('random pairing code is numeric with requested length', () {
      final code = SyncAuth.randomCode(length: 8);
      expect(code.length, 8);
      expect(RegExp(r'^\d{8}$').hasMatch(code), isTrue);
    });
  });

  group('PairCrypto (X25519 + AES-256-GCM)', () {
    test('both sides derive the same shared key and exchange encrypted payload', () async {
      final a = await PairCrypto.generateKeyPair();
      final b = await PairCrypto.generateKeyPair();
      final keyA = await PairCrypto.sharedKey(seed: a.seed, remotePublicKeyB64: b.publicKeyB64);
      final keyB = await PairCrypto.sharedKey(seed: b.seed, remotePublicKeyB64: a.publicKeyB64);
      expect(keyA, keyB);
      expect(keyA.length, 32);

      final box = await PairCrypto.encryptJson(
        keyA,
        {'vault_id': 'v-1', 'sync_key': base64Encode(List<int>.filled(32, 7))},
        aad: utf8.encode('pair'),
      );
      final clear = await PairCrypto.decryptJson(keyB, nonceB64: box.nonceB64, cipherB64: box.cipherB64, macB64: box.macB64, aad: utf8.encode('pair'));
      expect(clear['vault_id'], 'v-1');
      expect(base64Decode(clear['sync_key'] as String), List<int>.filled(32, 7));

      // Wrong AAD must fail authentication.
      await expectLater(
        PairCrypto.decryptJson(keyB, nonceB64: box.nonceB64, cipherB64: box.cipherB64, macB64: box.macB64, aad: utf8.encode('tampered')),
        throwsA(anything),
      );
    });

    test('publicKeyFromSeed matches generated public key', () async {
      final a = await PairCrypto.generateKeyPair();
      expect(await PairCrypto.publicKeyFromSeed(a.seed), a.publicKeyB64);
    });
  });

  group('Sync DTO serialisation', () {
    test('ChangelogEntry and HandshakeInfo round-trip through JSON', () {
      const entry = ChangelogEntry(
        seqId: 42,
        hlcTs: '2026-03-01T12:00:00.000Z-0001-dev',
        entityType: 'documents',
        entityId: 'doc-1',
        operation: 'upsert',
        payload: {'title': 'Паспорт', 'doc_number': '123'},
        originDeviceId: 'dev-a',
      );
      final decoded = ChangelogEntry.fromJson(jsonDecode(jsonEncode(entry.toJson())) as Map<String, dynamic>);
      // seqId is assigned by the receiving server, so it is not part of the wire format.
      expect(decoded.seqId, isNull);
      expect(decoded.entityType, 'documents');
      expect(decoded.operation, 'upsert');
      expect(decoded.payload['title'], 'Паспорт');
      expect(decoded.originDeviceId, 'dev-a');

      const hs = HandshakeInfo(
        schemaVersion: 4,
        latestHlc: '2026-03-01T12:00:00.000Z-0001-dev',
        pendingBlobsCount: 2,
        vaultId: 'vault-1',
        vaultKcv: 'kcv',
        deviceId: 'dev-a',
        deviceName: 'Ноутбук',
      );
      final hs2 = HandshakeInfo.fromJson(jsonDecode(jsonEncode(hs.toJson())) as Map<String, dynamic>);
      expect(hs2.schemaVersion, 4);
      expect(hs2.vaultId, 'vault-1');
      expect(hs2.deviceName, 'Ноутбук');
      expect(hs2.latestHlc, hs.latestHlc);
    });

    test('PushAck and ApplyResult keep counts', () {
      const ack = PushAck(appliedCount: 3, conflictsCount: 1, ackHlc: 'hlc');
      expect(ack.toJson(), {'applied_count': 3, 'conflicts_count': 1, 'ack_hlc': 'hlc'});
      const res = ApplyResult(appliedCount: 2, conflictCount: 0, ackHlc: 'hlc2');
      expect(res.appliedCount, 2);
      expect(res.conflicts, isEmpty);
    });
  });

  test('Uint8List payloads survive utf8 body hashing', () {
    final bytes = Uint8List.fromList([0, 1, 2, 255, 254]);
    final sig = SyncAuth.sign(syncKey: List<int>.filled(32, 1), deviceId: 'd', tsMs: 1, method: 'put', path: '/x', body: bytes);
    expect(sig.length, 64);
  });
}
