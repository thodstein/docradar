import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bonsoir/bonsoir.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/database/app_database.dart';
import 'package:docradar/core/sync/sync_tls.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/services/sync/sync_client.dart';
import 'package:docradar/services/sync/sync_discovery.dart';
import 'package:docradar/services/sync/sync_folder_transport.dart';
import 'package:docradar/services/sync/sync_remote_store.dart';
import 'package:docradar/services/sync/sync_server.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:drift/drift.dart' as d;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:webdav_client/webdav_client.dart' as dav;

import '../support/repo_harness.dart';

Uint8List _bytes(int length, [int seed = 1]) {
  final out = Uint8List(length);
  var x = seed * 2654435761 & 0x7fffffff;
  for (var i = 0; i < length; i++) {
    x = (x * 1103515245 + 12345) & 0x7fffffff;
    out[i] = (x >> 16) & 0xff;
  }
  return out;
}

void main() {
  group('PairingLink', () {
    test('parses JSON QR payload from spec 9.2', () {
      final payload = jsonEncode({
        'v': 1,
        'vault_id': 'vault-abc',
        'ips': ['192.168.1.42', '10.0.0.5'],
        'port': 47653,
        'cert_sha256': 'deadbeef' * 8,
        'token': 'a' * 64,
        'code': '123456',
        'k': 'pubkey-b64',
        'n': 'Компьютер',
      });
      final link = PairingLink.tryParse(payload);
      expect(link, isNotNull);
      expect(link!.host, '192.168.1.42');
      expect(link.port, 47653);
      expect(link.vaultId, 'vault-abc');
      expect(link.publicKeyB64, 'pubkey-b64');
      expect(link.token, 'a' * 64);
      expect(link.code, '123456', reason: 'code is kept verbatim for the pairing AAD');
      expect(link.certSha256, 'deadbeef' * 8);
      expect(link.serverName, 'Компьютер');
    });

    test('falls back to host field when ips is empty', () {
      final link = PairingLink.tryParse(jsonEncode({
        'vault_id': 'v',
        'ips': <String>[],
        'host': '10.0.0.9',
        'port': '47653',
        'token': 'tok',
        'code': '123456',
        'k': 'pk',
      }));
      expect(link, isNotNull);
      expect(link!.host, '10.0.0.9');
      expect(link.port, 47653);
      expect(link.serverName, 'Компьютер');
      expect(link.code, '123456');
    });

    test('legacy docradar://pair URI round-trips and has empty token/cert', () {
      const legacy = PairingLink(
        host: '192.168.1.5',
        port: 47653,
        code: '654321',
        publicKeyB64: 'abc==',
        vaultId: 'vault-1',
        serverName: 'Ноутбук',
      );
      final parsed = PairingLink.tryParse(legacy.toUriString());
      expect(parsed, isNotNull);
      expect(parsed!.host, '192.168.1.5');
      expect(parsed.port, 47653);
      expect(parsed.code, '654321');
      expect(parsed.publicKeyB64, 'abc==');
      expect(parsed.vaultId, 'vault-1');
      expect(parsed.token, '');
      expect(parsed.certSha256, '');
      expect(parsed.serverName, 'Ноутбук');
    });

    test('rejects invalid inputs', () {
      expect(PairingLink.tryParse(''), isNull);
      expect(PairingLink.tryParse('not a payload'), isNull);
      expect(PairingLink.tryParse(jsonEncode({'vault_id': 'v', 'ips': ['h'], 'port': 1, 'k': 'k'})), isNull, reason: 'token required');
      expect(PairingLink.tryParse(jsonEncode({'vault_id': 'v', 'ips': ['h'], 'port': 1, 'token': 't', 'k': 'k'})), isNull, reason: 'code required');
      expect(PairingLink.tryParse(jsonEncode({'vault_id': 'v', 'ips': ['h'], 'port': 0, 'token': 't', 'code': 'c', 'k': 'k'})), isNull);
      expect(PairingLink.tryParse('docradar://pair?h=1.2.3.4&p=1&c=1'), isNull, reason: 'missing k and v');
      expect(PairingLink.tryParse('https://example.com/'), isNull);
    });
  });

  group('download policy', () {
    test('full downloads all, on_demand none, hybrid only hot documents', () async {
      final t = await openTestRepo(now: () => DateTime(2026, 6, 1, 10));
      addTearDown(t.dispose);
      t.repo.todayProvider = () => DateTime(2026, 6, 1);

      final hotDoc = await t.repo.createDocument(DocumentDraft(
        title: 'Просроченный',
        dueDate: DateTime(2026, 5, 1),
        bufferDays: const [60, 30, 7, 1],
      ));
      final coldDoc = await t.repo.createDocument(DocumentDraft(
        title: 'Далёкий',
        dueDate: DateTime(2027, 12, 31),
        bufferDays: const [60, 30, 7, 1],
      ));
      final hotAtt = await t.repo.addAttachmentBytes(hotDoc.id, _bytes(64, 1), filename: 'hot.txt');
      final coldAtt = await t.repo.addAttachmentBytes(coldDoc.id, _bytes(64, 2), filename: 'cold.txt');
      final hotUuid = hotAtt.attachment!.blobUuid;
      final coldUuid = coldAtt.attachment!.blobUuid;

      final full = await downloadPolicyFilter(t.repo, 'full');
      expect(full(hotUuid), isTrue);
      expect(full(coldUuid), isTrue);
      expect(full('unknown'), isTrue);

      final onDemand = await downloadPolicyFilter(t.repo, 'on_demand');
      expect(onDemand(hotUuid), isFalse);
      expect(onDemand(coldUuid), isFalse);

      final hybrid = await downloadPolicyFilter(t.repo, 'hybrid');
      expect(hybrid(hotUuid), isTrue);
      expect(hybrid(coldUuid), isFalse);

      final hot = await hotDocumentBlobUuids(t.repo);
      expect(hot, contains(hotUuid));
      expect(hot, isNot(contains(coldUuid)));
    });
  });

  group('SyncFolderTransport', () {
    test('encrypted delta + blob exchange between two devices (on_demand respected)', () async {
      final a = await openTestRepo(name: 'folder_a', deviceId: 'device-a-0001');
      final b = await openTestRepo(name: 'folder_b', deviceId: 'device-b-0002', dek: a.dek);
      final c = await openTestRepo(name: 'folder_c', deviceId: 'device-c-0003', dek: a.dek);
      addTearDown(() async {
        await a.dispose();
        await b.dispose();
        await c.dispose();
      });
      final vaultId = 'vault-folder-1';
      final syncKey = DefaultCryptoService().hkdf(a.dek, 'sync');
      final kcv = DefaultCryptoService().computeKcv(a.dek);

      SyncFolderTransport transport(TestRepo r, String name) => SyncFolderTransport(
            repo: r.repo,
            syncKey: syncKey,
            vaultId: vaultId,
            vaultKcv: kcv,
            deviceName: name,
          );

      final folder = Directory(p.join(a.dir.path, 'shared_folder'));
      final doc = await a.repo.createDocument(DocumentDraft(
        title: 'Секретный паспорт',
        ownerName: 'Иванов',
        dueDate: DateTime(2026, 7, 1),
      ));
      final payload = _bytes(4096, 7);
      final att = await a.repo.addAttachmentBytes(doc.id, payload, filename: 'скан.txt');
      final blobUuid = att.attachment!.blobUuid;

      final tA = transport(a, 'A');
      final tB = transport(b, 'B');
      final tC = transport(c, 'C');

      final resA = await tA.syncFolder(folder, downloadPolicy: 'full');
      expect(resA.pushedEntries, greaterThan(0));
      expect(resA.blobsUploaded, 1);
      expect(resA.blobsFailed, 0);

      // Shared folder contains only ciphertext: no plaintext title/owner in any file.
      final manifest = File(p.join(folder.path, 'vault_manifest.json')).readAsStringSync();
      final manifestMap = jsonDecode(manifest) as Map<String, dynamic>;
      expect(manifestMap['vault_id'], vaultId);
      expect(manifestMap['vault_kcv'], kcv);
      expect(manifestMap['devices'].keys, contains('device-a-0001'));
      for (final f in folder.listSync(recursive: true).whereType<File>()) {
        final raw = latin1.decode(f.readAsBytesSync(), allowInvalid: true);
        expect(raw.contains('Секретный'), isFalse, reason: 'plaintext title leaked in ${f.path}');
        expect(raw.contains('Иванов'), isFalse, reason: 'plaintext owner leaked in ${f.path}');
      }
      expect(File(p.join(folder.path, 'blobs', '$blobUuid.enc')).existsSync(), isTrue);
      final deltaDir = Directory(p.join(folder.path, 'deltas', 'device-a-0001'));
      expect(deltaDir.listSync().whereType<File>().where((f) => f.path.endsWith('.drdelta')), isNotEmpty);
      expect(p.basename(deltaDir.path), 'device-a-0001');

      // Device B pulls everything under 'full'.
      final resB = await tB.syncFolder(folder, downloadPolicy: 'full');
      expect(resB.pulledEntries, greaterThan(0));
      expect(resB.appliedEntries, greaterThan(0));
      expect(resB.blobsDownloaded, 1);
      expect(resB.blobsFailed, 0);
      final bViews = await b.repo.loadAllViews();
      expect(bViews.map((v) => v.title), contains('Секретный паспорт'));
      expect(b.blobs.exists(blobUuid), isTrue);
      final decrypted = await b.blobs.decryptBytes(blobUuid, b.dek);
      expect(decrypted, payload);
      final bAtt = (await b.repo.loadView(doc.id))!.attachments.firstWhere((x) => x.blobUuid == blobUuid);
      expect(bAtt.localState, 'available');

      // B edits the title (a second local change) and publishes it.
      final bView = (await b.repo.loadView(doc.id))!;
      await b.repo.updateDocument(doc.id, b.repo.draftFromView(bView).copyWith(category: 'Документы'));
      final resBPush = await tB.syncFolder(folder, downloadPolicy: 'full');
      expect(resBPush.pushedEntries, greaterThan(0));

      // A pulls B's change and a later sync is a no-op for already applied deltas.
      final resA2 = await tA.syncFolder(folder, downloadPolicy: 'full');
      expect(resA2.pulledEntries, greaterThan(0));
      expect((await a.repo.loadView(doc.id))!.doc.category, 'Документы');
      final resA3 = await tA.syncFolder(folder, downloadPolicy: 'full');
      expect(resA3.pulledEntries, 0);
      expect(resA3.appliedEntries, 0);

      // Device C uses the on-demand policy: metadata arrives, blob stays remote.
      final resC = await tC.syncFolder(folder, downloadPolicy: 'on_demand');
      expect(resC.pulledEntries, greaterThan(0));
      expect(resC.blobsDownloaded, 0);
      final cView = await c.repo.loadView(doc.id);
      expect(cView, isNotNull);
      expect(cView!.attachments, hasLength(1));
      expect(c.blobs.exists(blobUuid), isFalse);
      expect(cView.attachments.first.localState, 'missing');
    });

    test('.drsync export/import round-trips encrypted entries between vaults', () async {
      final a = await openTestRepo(name: 'drsync_a', deviceId: 'device-a-0001');
      final b = await openTestRepo(name: 'drsync_b', deviceId: 'device-b-0002', dek: a.dek);
      final wrong = await openTestRepo(name: 'drsync_w', deviceId: 'device-w-0003', dek: testDek(99));
      addTearDown(() async {
        await a.dispose();
        await b.dispose();
        await wrong.dispose();
      });
      final vaultId = 'vault-drsync-1';
      final syncKey = DefaultCryptoService().hkdf(a.dek, 'sync');
      final kcv = DefaultCryptoService().computeKcv(a.dek);
      final doc = await a.repo.createDocument(const DocumentDraft(title: 'Офлайн-пакет', ownerName: 'Петров'));
      await a.repo.addActionItem(doc.id, description: 'Сделать отчёт', dueDate: DateTime(2026, 9, 1));

      final tA = SyncFolderTransport(repo: a.repo, syncKey: syncKey, vaultId: vaultId, vaultKcv: kcv, deviceName: 'A');
      final tB = SyncFolderTransport(repo: b.repo, syncKey: syncKey, vaultId: vaultId, vaultKcv: kcv, deviceName: 'B');
      final tWrong = SyncFolderTransport(repo: wrong.repo, syncKey: DefaultCryptoService().hkdf(wrong.dek, 'sync'), vaultId: vaultId, vaultKcv: DefaultCryptoService().computeKcv(wrong.dek), deviceName: 'W');

      final archive = File(p.join(a.dir.path, 'exchange.drsync'));
      await tA.exportDeltaArchive(archive);
      expect(archive.existsSync(), isTrue);
      final raw = latin1.decode(archive.readAsBytesSync(), allowInvalid: true);
      expect(raw.contains('Офлайн-пакет'), isFalse, reason: 'archive is encrypted');
      expect(raw.contains('Сделать отчёт'), isFalse);

      final imported = await tB.importDeltaArchive(archive);
      expect(imported.total, greaterThan(0));
      expect(imported.applied, greaterThan(0));
      final bView = await b.repo.loadView(doc.id);
      expect(bView, isNotNull);
      expect(bView!.title, 'Офлайн-пакет');
      expect(bView.actionItems.map((a) => a.description), contains('Сделать отчёт'));

      // A second export with the advanced cursor produces an empty delta.
      final archive2 = File(p.join(a.dir.path, 'exchange2.drsync'));
      await tA.exportDeltaArchive(archive2);
      final importedAgain = await tB.importDeltaArchive(archive2);
      expect(importedAgain.total, 0);

      // Wrong key / other vault refuses to decrypt.
      final archive3 = File(p.join(a.dir.path, 'exchange3.drsync'));
      await a.repo.createDocument(const DocumentDraft(title: 'Ещё один'));
      await tA.exportDeltaArchive(archive3);
      expect(() => tWrong.importDeltaArchive(archive3), throwsA(isA<SyncFolderException>()));
      // Tampered ciphertext is rejected as well.
      final tampered = File(p.join(a.dir.path, 'tampered.drsync'));
      final tamperedBytes = Uint8List.fromList(archive3.readAsBytesSync());
      tamperedBytes[tamperedBytes.length ~/ 2] ^= 0xff;
      await tampered.writeAsBytes(tamperedBytes, flush: true);
      expect(() => tB.importDeltaArchive(tampered), throwsA(isA<SyncFolderException>()));
    });
  });

  group('SyncTlsStore & certificate pinning helpers', () {
    test('generates an ECDSA P-256 self-signed cert, persists it and fingerprints DER', () {
      final dir = Directory.systemTemp.createTempSync('docradar_tls_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final tlsDir = Directory(p.join(dir.path, 'lan_tls'));
      final id = SyncTlsStore.ensure(tlsDir);
      expect(id.certPem, contains('-----BEGIN CERTIFICATE-----'));
      expect(id.privateKeyPem, contains('-----BEGIN PRIVATE KEY-----'));
      expect(id.fingerprintSha256, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(File(p.join(tlsDir.path, 'cert.pem')).readAsStringSync(), id.certPem);
      expect(File(p.join(tlsDir.path, 'key.pem')).readAsStringSync(), id.privateKeyPem);

      // Fingerprint is SHA-256 over the DER bytes of the certificate.
      final der = base64.decode(id.certPem.split(RegExp(r'\r?\n')).where((l) => l.isNotEmpty && !l.startsWith('-----')).join());
      expect(sha256.convert(der).toString(), id.fingerprintSha256);
      expect(SyncTlsIdentity.fingerprintOfPem(id.certPem), id.fingerprintSha256);

      // The identity is reused on the next call (paired devices stay pinned).
      final again = SyncTlsStore.ensure(tlsDir);
      expect(again.fingerprintSha256, id.fingerprintSha256);
      expect(again.certPem, id.certPem);

      // A different identity has a different fingerprint and does not match.
      final other = SyncTlsStore.generate();
      expect(other.fingerprintSha256, isNot(id.fingerprintSha256));
      expect(certificateMatchesPin(der, id.fingerprintSha256), isTrue);
      expect(certificateMatchesPin(der, id.fingerprintSha256.toUpperCase()), isTrue);
      expect(certificateMatchesPin(der, other.fingerprintSha256), isFalse);
      expect(certificateMatchesPin(der, ''), isFalse);

      // BoringSSL accepts the chain + PKCS#8 EC key.
      expect(id.serverContext(), isA<SecurityContext>());
    });

    test('isCertificateRejection recognises handshake/tls failures', () {
      expect(isCertificateRejection(const HandshakeException('bad cert')), isTrue);
      expect(isCertificateRejection(const TlsException('bad cert')), isTrue);
      expect(isCertificateRejection('CERTIFICATE_VERIFY_FAILED'), isTrue);
      expect(isCertificateRejection(Exception('timeout')), isFalse);
      expect(isCertificateRejection(null), isFalse);
    });
  });

  group('SyncServer <-> SyncClient E2E', () {
    test('JSON QR pairing, two-way changelog, 1 MB chunked upload, resumable download, revoke', () async {
      final serverT = await openTestRepo(name: 'e2e_server', deviceId: 'device-server-0001');
      addTearDown(serverT.dispose);
      final dek = serverT.dek;
      final vaultId = 'vault-e2e-1';
      final crypto = DefaultCryptoService();
      final vaultKcv = crypto.computeKcv(dek);
      final syncKey = crypto.hkdf(dek, 'sync');

      final server = SyncServer(
        repo: serverT.repo,
        deviceName: 'Компьютер',
        vaultId: vaultId,
        vaultKcv: vaultKcv,
        syncKey: syncKey,
        schemaVersion: 2,
        port: 0,
      );
      await server.start();
      addTearDown(server.stop);
      expect(server.isRunning, isTrue);
      final port = server.actualPort;
      expect(port, greaterThan(0));

      // Pairing QR from the server: JSON payload, 120 s TTL, one-time token.
      final session = await server.createPairing(hostOverride: '127.0.0.1');
      expect(session.expiresAt.difference(session.createdAt).inSeconds, 120);
      expect(session.token.length, 64);
      expect(session.certSha256, isNotEmpty);
      final tlsPrint = server.tlsFingerprintSha256;
      expect(tlsPrint, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(session.certSha256, tlsPrint, reason: 'QR cert_sha256 is the TLS certificate fingerprint');
      expect(File(p.join(serverT.dir.path, 'lan_tls', 'cert.pem')).existsSync(), isTrue);
      expect(File(p.join(serverT.dir.path, 'lan_tls', 'key.pem')).existsSync(), isTrue);
      final payload = jsonDecode(session.payloadJson) as Map<String, dynamic>;
      expect(payload['ips'], ['127.0.0.1']);
      expect(payload['port'], port);
      expect(payload['token'], session.token);
      expect(payload['cert_sha256'], tlsPrint);
      final link = PairingLink.tryParse(session.payloadJson);
      expect(link, isNotNull);
      expect(link!.host, '127.0.0.1');
      expect(link.port, port);
      expect(link.vaultId, vaultId);
      expect(link.token, session.token);
      expect(link.code, session.code);
      expect(link.certSha256, tlsPrint);
      final legacyLink = PairingLink.tryParse(session.uri);
      expect(legacyLink, isNotNull);
      expect(legacyLink!.certSha256, tlsPrint, reason: 'legacy URI carries the pin in f=');

      // Wrong pairing code is rejected and does not consume the session.
      final wrongLink = PairingLink(
        host: link.host,
        port: link.port,
        code: '000000',
        publicKeyB64: link.publicKeyB64,
        vaultId: link.vaultId,
        serverName: link.serverName,
        certSha256: link.certSha256,
      );
      await expectLater(
        PairingClient.join(link: wrongLink, deviceId: 'device-client-0002', deviceName: 'Телефон', platform: 'android'),
        throwsA(isA<SyncClientException>()),
      );

      // Certificate pinning: a link with a different cert_sha256 is rejected
      // during the TLS handshake and does not consume the pairing session.
      final wrongPinLink = PairingLink(
        host: link.host,
        port: link.port,
        code: link.code,
        publicKeyB64: link.publicKeyB64,
        vaultId: link.vaultId,
        serverName: link.serverName,
        token: link.token,
        certSha256: 'ab' * 32,
      );
      await expectLater(
        PairingClient.join(link: wrongPinLink, deviceId: 'device-client-0002', deviceName: 'Телефон', platform: 'android'),
        throwsA(predicate((e) => e is SyncClientException && e.message.contains('Сертификат'))),
      );
      expect(server.activePairing, isNotNull, reason: 'failed TLS handshake must not consume the session');

      // Joining with the JSON payload (token auth) succeeds and returns the DEK.
      final joined = await PairingClient.join(
        link: link,
        deviceId: 'device-client-0002',
        deviceName: 'Телефон',
        platform: 'android',
      );
      expect(joined.dek, dek);
      expect(joined.vaultId, vaultId);
      expect(joined.vaultKcv, vaultKcv);
      expect(joined.serverDeviceId, 'device-server-0001');
      expect(joined.serverDeviceName, 'Компьютер');

      // The session is one-time: a second join is refused as expired.
      await expectLater(
        PairingClient.join(link: link, deviceId: 'device-client-0003', deviceName: 'Второй', platform: 'android'),
        throwsA(isA<SyncClientException>()),
      );

      // Server recorded the paired device.
      final pairedOnServer = await serverT.db.select(serverT.db.pairedDevices).get();
      expect(pairedOnServer.map((x) => x.deviceId), ['device-client-0002']);
      expect(pairedOnServer.first.lastKnownIp, '127.0.0.1');
      expect(pairedOnServer.first.lastKnownPort, port);

      // Client vault built from the joined DEK.
      final clientT = await openTestRepo(name: 'e2e_client', deviceId: 'device-client-0002', dek: joined.dek);
      addTearDown(clientT.dispose);
      await clientT.db.into(clientT.db.pairedDevices).insert(PairedDevicesCompanion.insert(
            deviceId: 'device-server-0001',
            deviceName: 'Компьютер',
            platform: 'windows',
            certFingerprintSha256: link.certSha256,
            lastKnownIp: d.Value('127.0.0.1'),
            lastKnownPort: d.Value(port),
            createdAt: DateTime.now().millisecondsSinceEpoch,
          ));
      final client = SyncClient(
        repo: clientT.repo,
        syncKey: syncKey,
        deviceName: 'Телефон',
        vaultId: vaultId,
        vaultKcv: vaultKcv,
      );
      Future<PairedDevice> serverDevice() =>
          (clientT.db.select(clientT.db.pairedDevices)..where((t) => t.deviceId.equals('device-server-0001'))).getSingle();

      // Pinning: a wrong or missing pinned certificate refuses to connect.
      final goodDevice = await serverDevice();
      await (clientT.db.update(clientT.db.pairedDevices)..where((t) => t.deviceId.equals('device-server-0001'))).write(PairedDevicesCompanion(certFingerprintSha256: d.Value('cd' * 32)));
      await expectLater(
        client.syncWith(await serverDevice()),
        throwsA(predicate((e) => e is SyncClientException && e.message.contains('Сертификат'))),
      );
      await (clientT.db.update(clientT.db.pairedDevices)..where((t) => t.deviceId.equals('device-server-0001'))).write(const PairedDevicesCompanion(certFingerprintSha256: d.Value('')));
      await expectLater(
        client.syncWith(await serverDevice()),
        throwsA(predicate((e) => e is SyncClientException && e.message.contains('не закреплён'))),
      );
      await (clientT.db.update(clientT.db.pairedDevices)..where((t) => t.deviceId.equals('device-server-0001'))).write(PairedDevicesCompanion(certFingerprintSha256: d.Value(goodDevice.certFingerprintSha256)));

      // --- Direction 1: client -> server, attachment > 1 MB (chunked PUT). ---
      final clientDoc = await clientT.repo.createDocument(DocumentDraft(
        title: 'Договор аренды',
        ownerName: 'Иванов',
        dueDate: DateTime(2026, 8, 15),
      ));
      final bigClientBytes = _bytes(1250000, 11);
      final clientAtt = await clientT.repo.addAttachmentBytes(clientDoc.id, bigClientBytes, filename: 'dogovor.bin');
      final clientBlobUuid = clientAtt.attachment!.blobUuid;
      final clientEncrypted = clientT.blobs.blobFile(clientBlobUuid).readAsBytesSync();
      expect(clientEncrypted.length, greaterThan(1024 * 1024), reason: 'must span more than one 1 MB chunk');

      final push = await client.syncWith(await serverDevice(), downloadPolicy: 'full');
      expect(push.pushedEntries, greaterThan(0));
      expect(push.pulledEntries, greaterThanOrEqualTo(0));
      expect(push.blobsUploaded, 1);
      expect(push.blobsFailed, 0);
      expect(push.warning, isNull);

      final serverDoc = await serverT.repo.loadView(clientDoc.id);
      expect(serverDoc, isNotNull);
      expect(serverDoc!.title, 'Договор аренды');
      expect(serverDoc.attachments.map((a) => a.blobUuid), [clientBlobUuid]);
      expect(serverT.blobs.exists(clientBlobUuid), isTrue);
      expect(serverT.blobs.blobFile(clientBlobUuid).readAsBytesSync(), clientEncrypted);
      expect(File('${serverT.blobs.blobFile(clientBlobUuid).path}.part').existsSync(), isFalse, reason: 'chunk part file promoted');
      final serverDecrypted = await serverT.blobs.decryptBytes(clientBlobUuid, serverT.dek, expectedSha256: clientAtt.attachment!.sha256Hash);
      expect(serverDecrypted, bigClientBytes);
      // Audit entry travelled too.
      expect((await serverT.repo.auditFor(clientDoc.id)).any((e) => e.eventType == 'attachment_added'), isTrue);

      // --- Direction 2: server -> client, > 1 MB attachment with resumed download. ---
      final serverDocOwn = await serverT.repo.createDocument(DocumentDraft(
        title: 'Предписание ГИТ',
        docType: 'prescription',
        dueDate: DateTime(2026, 7, 20),
      ));
      final bigServerBytes = _bytes(1180000, 29);
      final serverAtt = await serverT.repo.addAttachmentBytes(serverDocOwn.id, bigServerBytes, filename: 'predpisanie.bin');
      final serverBlobUuid = serverAtt.attachment!.blobUuid;
      final serverEncrypted = serverT.blobs.blobFile(serverBlobUuid).readAsBytesSync();
      expect(serverEncrypted.length, greaterThan(1024 * 1024));

      // Pre-seed a partial download on the client to exercise Range resume.
      const prefixLen = 300000;
      final part = File('${clientT.blobs.blobFile(serverBlobUuid).path}.part');
      part.parent.createSync(recursive: true);
      await part.writeAsBytes(serverEncrypted.sublist(0, prefixLen), flush: true);

      final pull = await client.syncWith(await serverDevice(), downloadPolicy: 'full');
      expect(pull.pulledEntries, greaterThan(0));
      expect(pull.appliedEntries, greaterThan(0));
      expect(pull.blobsDownloaded, 1);
      expect(pull.blobsFailed, 0);
      final clientServerDoc = (await clientT.repo.loadView(serverDocOwn.id))!;
      expect(clientServerDoc.title, 'Предписание ГИТ');
      expect(clientT.blobs.exists(serverBlobUuid), isTrue);
      expect(part.existsSync(), isFalse, reason: 'partial file finalized');
      final clientDecrypted = await clientT.blobs.decryptBytes(serverBlobUuid, clientT.dek, expectedSha256: serverAtt.attachment!.sha256Hash);
      expect(clientDecrypted, bigServerBytes);
      final clientAttRow = clientServerDoc.attachments.firstWhere((a) => a.blobUuid == serverBlobUuid);
      expect(clientAttRow.localState, 'available');
      final queueRow = await clientT.db.customSelect(
        "SELECT status FROM sync_blob_queue WHERE blob_uuid = ? AND direction = 'download'",
        variables: [d.Variable(serverBlobUuid)],
      ).get();
      expect(queueRow.single.data['status'], 'done');

      // A follow-up sync transfers nothing new.
      final noop = await client.syncWith(await serverDevice(), downloadPolicy: 'full');
      expect(noop.pushedEntries, 0);
      expect(noop.pulledEntries, 0);
      expect(noop.blobsUploaded, 0);
      expect(noop.blobsDownloaded, 0);

      // --- Revoked device can no longer authenticate. ---
      await server.revokeDevice('device-client-0002');
      final revokedRows = await serverT.db.select(serverT.db.pairedDevices).get();
      expect(revokedRows.single.isRevoked, 1);
      await expectLater(client.syncWith(await serverDevice(), downloadPolicy: 'full'), throwsA(isA<SyncClientException>()));

      await server.unrevokeDevice('device-client-0002');
      final afterUnrevoke = await client.syncWith(await serverDevice(), downloadPolicy: 'full');
      expect(afterUnrevoke.blobsFailed, 0);
      expect(afterUnrevoke.warning, isNull);
    }, timeout: const Timeout(Duration(seconds: 120)));
  });

  group('WebDavSyncStore', () {
    test('syncs encrypted deltas and blobs between two devices over WebDAV', () async {
      final a = await openTestRepo(name: 'dav_a', deviceId: 'device-a-0001');
      final b = await openTestRepo(name: 'dav_b', deviceId: 'device-b-0002', dek: a.dek);
      addTearDown(() async {
        await a.dispose();
        await b.dispose();
      });
      final vaultId = 'vault-dav-1';
      final syncKey = DefaultCryptoService().hkdf(a.dek, 'sync');
      final kcv = DefaultCryptoService().computeKcv(a.dek);
      final remote = _FakeDavClient();

      SyncFolderTransport transport(TestRepo r, String name) => SyncFolderTransport(
            repo: r.repo,
            syncKey: syncKey,
            vaultId: vaultId,
            vaultKcv: kcv,
            deviceName: name,
          );
      WebDavSyncStore store({String folder = 'docradar-sync'}) => WebDavSyncStore(
            url: 'https://dav.example/remote.php/dav/files/user',
            user: 'user',
            password: 'secret-password',
            folder: folder,
            client: remote,
          );

      final doc = await a.repo.createDocument(DocumentDraft(title: 'WebDAV договор', ownerName: 'Сидоров', dueDate: DateTime(2026, 8, 15)));
      final payload = _bytes(3000, 11);
      final att = await a.repo.addAttachmentBytes(doc.id, payload, filename: 'dav.txt');
      final blobUuid = att.attachment!.blobUuid;

      final resA = await transport(a, 'A').syncStore(store(), downloadPolicy: 'full');
      expect(resA.pushedEntries, greaterThan(0));
      expect(resA.blobsUploaded, 1);
      expect(resA.blobsFailed, 0);
      expect(remote.files.keys, contains('/docradar-sync/vault_manifest.json'));
      expect(remote.files.keys.contains('/docradar-sync/blobs/$blobUuid.enc'), isTrue);
      expect(
        remote.files.keys.any((k) => k.startsWith('/docradar-sync/deltas/device-a-0001/') && k.endsWith('.drdelta')),
        isTrue,
      );
      // No plaintext names anywhere in the remote paths or content.
      for (final entry in remote.files.entries) {
        expect(entry.key.contains('WebDAV') || entry.key.contains('договор'), isFalse, reason: 'plaintext in remote path ${entry.key}');
        final raw = latin1.decode(entry.value, allowInvalid: true);
        expect(raw.contains('WebDAV договор'), isFalse, reason: 'plaintext title leaked in ${entry.key}');
        expect(raw.contains('Сидоров'), isFalse, reason: 'plaintext owner leaked in ${entry.key}');
      }
      final manifest = jsonDecode(utf8.decode(remote.files['/docradar-sync/vault_manifest.json']!)) as Map<String, dynamic>;
      expect(manifest['vault_id'], vaultId);
      expect(manifest['vault_kcv'], kcv);
      expect((manifest['devices'] as Map).keys, contains('device-a-0001'));

      // Device B pulls everything under 'full'.
      final resB = await transport(b, 'B').syncStore(store(), downloadPolicy: 'full');
      expect(resB.pulledEntries, greaterThan(0));
      expect(resB.appliedEntries, greaterThan(0));
      expect(resB.blobsDownloaded, 1);
      expect(resB.blobsFailed, 0);
      final bViews = await b.repo.loadAllViews();
      expect(bViews.map((v) => v.title), contains('WebDAV договор'));
      expect(await b.blobs.decryptBytes(blobUuid, b.dek), payload);
      final bAtt = (await b.repo.loadView(doc.id))!.attachments.firstWhere((x) => x.blobUuid == blobUuid);
      expect(bAtt.localState, 'available');

      // A follow-up sync is a no-op for already applied deltas and blobs.
      final resB2 = await transport(b, 'B').syncStore(store(), downloadPolicy: 'full');
      expect(resB2.pulledEntries, 0);
      expect(resB2.appliedEntries, 0);
      expect(resB2.blobsDownloaded, 0);
      expect(resB2.blobsFailed, 0);

      // A different vault id is rejected by the manifest check instead of mixing data.
      final otherVault = SyncFolderTransport(
        repo: b.repo,
        syncKey: syncKey,
        vaultId: 'other-vault',
        vaultKcv: kcv,
        deviceName: 'B',
      );
      await expectLater(
        otherVault.syncStore(store(), downloadPolicy: 'full'),
        throwsA(isA<SyncFolderException>().having((e) => e.message, 'message', contains('другому хранилищу'))),
      );

      // The state key is stable and scoped by server/folder.
      final s1 = store();
      expect(store().stateKey, s1.stateKey);
      expect(store(folder: 'another-folder').stateKey, isNot(s1.stateKey));

      // Transport errors abort sync instead of pretending files are missing.
      remote.failNetwork = true;
      await expectLater(
        transport(a, 'A').syncStore(store(), downloadPolicy: 'full'),
        throwsA(isA<SyncFolderException>()),
      );
      remote.failNetwork = false;
    });
  });

  group('SyncDiscoveryService (mDNS _docradar._tcp)', () {
    late BonsoirPlatformInterface original;
    setUp(() {
      original = BonsoirPlatformInterface.instance;
    });
    tearDown(() {
      BonsoirPlatformInterface.instance = original;
    });

    test('broadcasts the running server with vault/device/fingerprint TXT records', () async {
      final platform = _FakeBonsoirPlatform();
      BonsoirPlatformInterface.instance = platform;
      final svc = SyncDiscoveryService();
      addTearDown(svc.dispose);
      expect(await svc.startBroadcast(deviceName: 'ПК в офисе.', port: 0, vaultId: 'v', deviceId: 'd'), isFalse);
      expect(svc.isBroadcasting, isFalse);

      final ok = await svc.startBroadcast(
        deviceName: 'ПК в офисе.',
        port: 47821,
        vaultId: 'vault-1',
        deviceId: 'device-1',
        certFingerprintSha256: 'AABB',
      );
      expect(ok, isTrue);
      expect(svc.isBroadcasting, isTrue);
      final action = platform.lastBroadcast!;
      expect(action.started, isTrue);
      expect(action.service.type, SyncDiscoveryService.serviceType);
      expect(action.service.name, 'ПК в офисе');
      expect(action.service.port, 47821);
      expect(action.service.attributes['vault'], 'vault-1');
      expect(action.service.attributes['device'], 'device-1');
      expect(action.service.attributes['fp'], 'aabb');

      await svc.stopBroadcast();
      expect(svc.isBroadcasting, isFalse);
      expect(action.stopped, isTrue);
    });

    test('discovers services, resolves addresses, prefers IPv4 and honours lost events', () async {
      final platform = _FakeBonsoirPlatform()
        ..services = [
          BonsoirService(
            name: 'Office PC',
            type: SyncDiscoveryService.serviceType,
            port: 47821,
            attributes: const {'vault': 'vault-1', 'device': 'device-1', 'fp': 'AABBCC'},
          ),
          BonsoirService(
            name: 'Phone',
            type: SyncDiscoveryService.serviceType,
            hostAddresses: const ['fe80::1%en0', '192.168.1.20'],
            port: 47822,
            attributes: const {'vault': 'vault-1', 'device': 'device-2'},
          ),
          BonsoirService(
            name: 'Broken',
            type: SyncDiscoveryService.serviceType,
            port: 0,
            attributes: const {},
          ),
        ];
      BonsoirPlatformInterface.instance = platform;
      final svc = SyncDiscoveryService();
      addTearDown(svc.dispose);

      final found = await svc.discover(timeout: const Duration(milliseconds: 120));
      expect(found.length, 2);
      // Sorted by name: Office PC then Phone.
      expect(found[0].name, 'Office PC');
      expect(found[0].host, '10.0.0.5');
      expect(found[0].port, 47821);
      expect(found[0].vaultId, 'vault-1');
      expect(found[0].deviceId, 'device-1');
      expect(found[0].certFingerprintSha256, 'aabbcc');
      expect(found[1].name, 'Phone');
      expect(found[1].host, '192.168.1.20');
      expect(found[1].port, 47822);
      expect(found[1].vaultId, 'vault-1');
      expect(found[1].deviceId, 'device-2');
      expect(found[1].certFingerprintSha256, isNull);
      expect(platform.discoveryStopped, isTrue);
      expect(platform.resolveCalls, 1);

      // Lost event removes a previously resolved service.
      platform.services = [platform.services[1]];
      platform.lostNames.add('Office PC');
      final afterLost = await svc.discover(timeout: const Duration(milliseconds: 120));
      expect(afterLost.map((d) => d.name), ['Phone']);
    });

    test('returns an empty list instead of throwing when the platform plugin is missing', () async {
      BonsoirPlatformInterface.instance = _ThrowingBonsoirPlatform();
      final svc = SyncDiscoveryService();
      addTearDown(svc.dispose);
      expect(await svc.discover(timeout: const Duration(milliseconds: 30)), isEmpty);
      expect(await svc.startBroadcast(deviceName: 'X', port: 1234, vaultId: 'v', deviceId: 'd'), isFalse);
      expect(svc.isBroadcasting, isFalse);
    });
  });
}

class _FakeDavStatus {
  _FakeDavStatus(this.statusCode);
  final int statusCode;
}

class _FakeDavError implements Exception {
  _FakeDavError(this.statusCode, [this.message = 'fake dav error'])
    : response = _FakeDavStatus(statusCode);
  final int statusCode;
  final String message;
  final _FakeDavStatus response;
  @override
  String toString() => message;
}

class _FakeDavClient extends dav.Client {
  _FakeDavClient()
      : super(
          uri: 'https://dav.example/remote.php/dav/files/user/',
          c: dav.WdDio(),
          auth: dav.Auth(user: '', pwd: ''),
        );

  final Map<String, Uint8List> files = {};
  final Set<String> dirs = {'/'};
  bool failNetwork = false;

  String _norm(String path) {
    var s = path.trim();
    if (!s.startsWith('/')) s = '/$s';
    while (s.length > 1 && s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  @override
  Future<void> ping([CancelToken? cancelToken]) async {}

  @override
  Future<void> mkdirAll(String path, [CancelToken? cancelToken]) async {
    final p0 = _norm(path);
    if (p0 == '/') return;
    var cur = '';
    for (final part in p0.split('/').where((s) => s.isNotEmpty)) {
      cur += '/$part';
      dirs.add(cur);
    }
  }

  @override
  Future<List<dav.File>> readDir(String path, [CancelToken? cancelToken]) async {
    if (failNetwork) throw _FakeDavError(503, 'network down');
    final p0 = _norm(path);
    if (!dirs.contains(p0)) throw _FakeDavError(404, '404 $p0');
    final prefix = p0 == '/' ? '/' : '$p0/';
    final out = <dav.File>[];
    final seen = <String>{};
    for (final d in dirs) {
      if (d == p0 || !d.startsWith(prefix)) continue;
      final rest = d.substring(prefix.length);
      if (rest.contains('/') || !seen.add(rest)) continue;
      out.add(dav.File()
        ..name = rest
        ..path = d
        ..isDir = true);
    }
    for (final e in files.entries) {
      if (!e.key.startsWith(prefix)) continue;
      final rest = e.key.substring(prefix.length);
      if (rest.contains('/') || !seen.add(rest)) continue;
      out.add(dav.File()
        ..name = rest
        ..path = e.key
        ..isDir = false
        ..size = e.value.length);
    }
    return out;
  }

  @override
  Future<List<int>> read(String path, {void Function(int count, int total)? onProgress, CancelToken? cancelToken}) async {
    if (failNetwork) throw _FakeDavError(503, 'network down');
    final data = files[_norm(path)];
    if (data == null) throw _FakeDavError(404, '404 ${_norm(path)}');
    return data.toList();
  }

  @override
  Future<void> write(String path, Uint8List data, {void Function(int count, int total)? onProgress, CancelToken? cancelToken}) async {
    final p0 = _norm(path);
    final slash = p0.lastIndexOf('/');
    if (slash > 0) await mkdirAll(p0.substring(0, slash));
    files[p0] = Uint8List.fromList(data);
  }

  @override
  Future<void> writeFromFile(String localFilePath, String path, {void Function(int count, int total)? onProgress, CancelToken? cancelToken}) async {
    await write(path, File(localFilePath).readAsBytesSync());
  }
}

class _FakeBroadcastAction extends BonsoirAction<BonsoirBroadcastEvent> {
  _FakeBroadcastAction(this.service);
  final BonsoirService service;
  final StreamController<BonsoirBroadcastEvent> _controller = StreamController<BonsoirBroadcastEvent>.broadcast();
  bool started = false;
  bool stopped = false;

  @override
  Stream<BonsoirBroadcastEvent>? get eventStream => _controller.stream;
  @override
  bool get isReady => started;
  @override
  bool get isStopped => stopped;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> start() async => started = true;
  @override
  Future<void> stop() async => stopped = true;
}

class _FakeDiscoveryAction extends BonsoirAction<BonsoirDiscoveryEvent> with ServiceResolver {
  _FakeDiscoveryAction(this.type, this.platform);
  final String type;
  final _FakeBonsoirPlatform platform;
  final StreamController<BonsoirDiscoveryEvent> _controller = StreamController<BonsoirDiscoveryEvent>.broadcast();
  bool _started = false;
  bool _stopped = false;

  @override
  Stream<BonsoirDiscoveryEvent>? get eventStream => _controller.stream;
  @override
  bool get isReady => _started && !_stopped;
  @override
  bool get isStopped => _stopped;
  @override
  Future<void> initialize() async {}

  @override
  Future<void> start() async {
    _started = true;
    scheduleMicrotask(() {
      if (_stopped) return;
      for (final s in platform.services) {
        if (platform.emitWithoutAddresses.contains(s.name)) {
          _controller.add(BonsoirDiscoveryServiceFoundEvent(service: s.overwriteHostAddresses()));
        } else {
          _controller.add(BonsoirDiscoveryServiceFoundEvent(service: s));
        }
      }
      for (final name in platform.lostNames) {
        final s = platform.resolved[name];
        if (s != null) _controller.add(BonsoirDiscoveryServiceLostEvent(service: s));
      }
    });
  }

  @override
  Future<void> stop() async {
    _stopped = true;
  }

  @override
  FutureOr<void> resolveService(BonsoirService service) {
    platform.resolveCalls++;
    final addresses = switch (service.name) {
      'Office PC' => const ['10.0.0.5'],
      'Phone' => const ['fe80::1%en0', '192.168.1.20'],
      _ => const <String>[],
    };
    final resolved = service.overwriteHostAddresses(hostAddresses: addresses);
    platform.resolved[service.name] = resolved;
    _controller.add(BonsoirDiscoveryServiceResolvedEvent(service: resolved));
  }

  @override
  FutureOr<bool> supportsMdnsHostname() => false;
}

class _FakeBonsoirPlatform extends BonsoirPlatformInterface {
  List<BonsoirService> services = const [];
  final Set<String> emitWithoutAddresses = {};
  final Set<String> lostNames = {};
  final Map<String, BonsoirService> resolved = {};
  int resolveCalls = 0;
  bool discoveryStopped = false;
  _FakeBroadcastAction? lastBroadcast;

  @override
  BonsoirAction<BonsoirBroadcastEvent> createBroadcastAction(BonsoirService service, {bool printLogs = kDebugMode}) {
    return lastBroadcast = _FakeBroadcastAction(service);
  }

  @override
  BonsoirAction<BonsoirDiscoveryEvent> createDiscoveryAction(String type, {bool printLogs = kDebugMode}) {
    return _TrackingDiscoveryAction(_FakeDiscoveryAction(type, this), this);
  }
}

/// Wraps a fake discovery action so tests can observe `stop()` calls.
/// Forwards all [ServiceResolver] calls to the inner action.
class _TrackingDiscoveryAction extends BonsoirAction<BonsoirDiscoveryEvent> with ServiceResolver {
  _TrackingDiscoveryAction(this.inner, this.platform);
  final _FakeDiscoveryAction inner;
  final _FakeBonsoirPlatform platform;

  @override
  Stream<BonsoirDiscoveryEvent>? get eventStream => inner.eventStream;
  @override
  bool get isReady => inner.isReady;
  @override
  bool get isStopped => inner.isStopped;
  @override
  Future<void> initialize() => inner.initialize();
  @override
  Future<void> start() => inner.start();
  @override
  Future<void> stop() async {
    platform.discoveryStopped = true;
    await inner.stop();
  }

  @override
  FutureOr<void> resolveService(BonsoirService service) => inner.resolveService(service);

  @override
  FutureOr<bool> supportsMdnsHostname() => inner.supportsMdnsHostname();
}

class _ThrowingBonsoirPlatform extends BonsoirPlatformInterface {
  @override
  BonsoirAction<BonsoirBroadcastEvent> createBroadcastAction(BonsoirService service, {bool printLogs = kDebugMode}) {
    throw UnimplementedError('no plugin in tests');
  }

  @override
  BonsoirAction<BonsoirDiscoveryEvent> createDiscoveryAction(String type, {bool printLogs = kDebugMode}) {
    throw UnimplementedError('no plugin in tests');
  }
}
