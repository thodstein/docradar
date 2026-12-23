import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/database/app_database.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/services/sync/sync_client.dart';
import 'package:docradar/services/sync/sync_folder_transport.dart';
import 'package:docradar/services/sync/sync_server.dart';
import 'package:drift/drift.dart' as d;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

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
  group('priority-0 cooperative sync pause', () {
    test(
      'SyncFolderTransport waits while paused and resumes afterwards',
      () async {
        final a = await openTestRepo(
          name: 'pause_folder_a',
          deviceId: 'device-pause-a',
        );
        addTearDown(a.dispose);
        final vaultId = 'vault-pause-folder';
        final crypto = DefaultCryptoService();
        final syncKey = crypto.hkdf(a.dek, 'sync');
        final kcv = crypto.computeKcv(a.dek);
        final doc = await a.repo.createDocument(
          const DocumentDraft(title: 'Pause test document'),
        );
        await a.repo.addAttachmentBytes(
          doc.id,
          _bytes(2048, 5),
          filename: 'pause.bin',
        );
        final folder = Directory(p.join(a.dir.path, 'paused_folder'));

        var paused = true;
        final transport = SyncFolderTransport(
          repo: a.repo,
          syncKey: syncKey,
          vaultId: vaultId,
          vaultKcv: kcv,
          deviceName: 'A',
          isPaused: () => paused,
        );
        var done = false;
        SyncFolderResult? result;
        final future = transport
            .syncFolder(folder, downloadPolicy: 'full')
            .then((r) {
              done = true;
              result = r;
              return r;
            });
        await Future<void>.delayed(const Duration(milliseconds: 180));
        expect(
          done,
          isFalse,
          reason: 'sync must wait while priority-0 is active',
        );
        paused = false;
        final res = await future.timeout(const Duration(seconds: 25));
        expect(done, isTrue);
        expect(res.pushedEntries, greaterThan(0));
        expect(res.blobsUploaded, 1);
        expect(result, isNotNull);
      },
      timeout: const Timeout(Duration(seconds: 45)),
    );

    test('SyncClient pauses push/pull/blob loops while paused', () async {
      final serverT = await openTestRepo(
        name: 'pause_client_server',
        deviceId: 'device-pause-server',
      );
      addTearDown(serverT.dispose);
      final crypto = DefaultCryptoService();
      final vaultId = 'vault-pause-client';
      final vaultKcv = crypto.computeKcv(serverT.dek);
      final syncKey = crypto.hkdf(serverT.dek, 'sync');
      final server = SyncServer(
        repo: serverT.repo,
        deviceName: 'Server',
        vaultId: vaultId,
        vaultKcv: vaultKcv,
        syncKey: syncKey,
        schemaVersion: 4,
        port: 0,
      );
      await server.start();
      addTearDown(server.stop);

      final session = await server.createPairing(hostOverride: '127.0.0.1');
      final link = PairingLink.tryParse(session.payloadJson);
      expect(link, isNotNull);
      final joined = await PairingClient.join(
        link: link!,
        deviceId: 'device-pause-client',
        deviceName: 'Client',
        platform: 'android',
      );
      final clientT = await openTestRepo(
        name: 'pause_client',
        deviceId: 'device-pause-client',
        dek: joined.dek,
      );
      addTearDown(clientT.dispose);
      await clientT.db
          .into(clientT.db.pairedDevices)
          .insert(
            PairedDevicesCompanion.insert(
              deviceId: 'device-pause-server',
              deviceName: 'Server',
              platform: 'windows',
              certFingerprintSha256: link.certSha256,
              lastKnownIp: const d.Value('127.0.0.1'),
              lastKnownPort: d.Value(server.actualPort),
              createdAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      final serverDevice = await (clientT.db.select(
        clientT.db.pairedDevices,
      )..where((t) => t.deviceId.equals('device-pause-server'))).getSingle();

      final doc = await clientT.repo.createDocument(
        const DocumentDraft(title: 'Client paused document'),
      );
      await clientT.repo.addAttachmentBytes(
        doc.id,
        _bytes(2048, 9),
        filename: 'client.bin',
      );

      var paused = true;
      final client = SyncClient(
        repo: clientT.repo,
        syncKey: syncKey,
        deviceName: 'Client',
        vaultId: vaultId,
        vaultKcv: vaultKcv,
        isPaused: () => paused,
      );
      var done = false;
      final future = client.syncWith(serverDevice, downloadPolicy: 'full').then(
        (r) {
          done = true;
          return r;
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(
        done,
        isFalse,
        reason: 'sync must wait while priority-0 is active',
      );
      paused = false;
      final res = await future.timeout(const Duration(seconds: 25));
      expect(done, isTrue);
      expect(res.pushedEntries, greaterThan(0));
      expect(res.blobsUploaded, 1);
      expect(res.blobsFailed, 0);
      expect(await serverT.repo.loadView(doc.id), isNotNull);
    }, timeout: const Timeout(Duration(seconds: 60)));
  });
}
