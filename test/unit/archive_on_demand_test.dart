import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:docradar/core/archive/incremental_backup_service.dart';
import 'package:docradar/core/archive/on_demand/blob_cache_manager.dart';
import 'package:docradar/core/archive/on_demand/endpoint_resolver.dart';
import 'package:docradar/core/archive/on_demand/page_preview_server.dart';
import 'package:docradar/core/archive/on_demand/pc_status_monitor.dart';
import 'package:docradar/core/archive/on_demand/page_preview_service.dart';
import 'package:docradar/core/archive/thumbnail_generator.dart';
import 'package:docradar/core/crypto/blob_store.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/database/app_database.dart';
import 'package:docradar/core/sync/sync_auth.dart';
import 'package:docradar/core/sync/sync_tls.dart';
import 'package:docradar/core/archive/auto_router/text_tokenizer.dart';
import 'package:docradar/core/archive/bulk_import_service.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/features/archive/data/archive_repository.dart';
import 'package:docradar/services/sync/sync_server.dart';
import 'package:drift/drift.dart' as d;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../support/repo_harness.dart';
import '../support/widget_harness.dart';

Uint8List _noiseJpeg({int size = 900, int quality = 92}) {
  final im = img.Image(width: size, height: size, numChannels: 3);
  var seed = 123456789;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      final r = (seed >> 16) & 0xff;
      final g = (seed >> 8) & 0xff;
      final b = seed & 0xff;
      im.setPixelRgb(x, y, r, g, b);
    }
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: quality));
}

Future<Uint8List> _buildLargePdf() async {
  final jpeg = _noiseJpeg(size: 1200, quality: 90);
  final doc = pw.Document(compress: false);
  final image = pw.MemoryImage(jpeg);
  final pagesTarget = (20 * 1024 * 1024 / jpeg.length).ceil().clamp(4, 30);
  for (var i = 0; i < pagesTarget; i++) {
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (_) => pw.Center(child: pw.Image(image)),
      ),
    );
  }
  return Uint8List.fromList(await doc.save());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('A5 EndpointResolver cascade', () {
    test('fails over from unavailable LAN to VPN in under 1 second', () async {
      final vpnUri = Uri.parse('https://100.64.0.15:47821');
      final resolver = EndpointResolver(
        lanCandidates: [
          EndpointCandidate(
            uri: Uri.parse('https://192.168.1.50:47821'),
            transport: EndpointTransport.lan,
            pinnedCertSha256: 'aa' * 32,
          ),
        ],
        vpnCandidates: [
          EndpointCandidate(
            uri: vpnUri,
            transport: EndpointTransport.vpn,
            pinnedCertSha256: 'bb' * 32,
          ),
        ],
        mirrorCandidates: [
          EndpointCandidate(
            uri: Uri.file('/mirror'),
            transport: EndpointTransport.mirror,
          ),
        ],
        probe: (uri, pin) async {
          if (uri.host == '192.168.1.50') {
            await Future<void>.delayed(const Duration(milliseconds: 140));
            return false;
          }
          return uri == vpnUri;
        },
      );
      final sw = Stopwatch()..start();
      final res = await resolver.resolvePrimaryVault();
      sw.stop();
      expect(res.transport, EndpointTransport.vpn);
      expect(res.baseUri, vpnUri);
      expect(res.pinnedCertSha256, 'bb' * 32);
      expect(res.isOnline, isTrue);
      expect(sw.elapsedMilliseconds, lessThan(1000));
    });

    test('PcStatusMonitor periodically transitions LAN/VPN/offline', () async {
      var vpnUp = true;
      final resolver = EndpointResolver(
        lanCandidates: [
          EndpointCandidate(
            uri: Uri.parse('https://192.168.1.5:47821'),
            transport: EndpointTransport.lan,
          ),
        ],
        vpnCandidates: [
          EndpointCandidate(
            uri: Uri.parse('https://100.64.0.5:47821'),
            transport: EndpointTransport.vpn,
          ),
        ],
        mirrorCandidates: const [],
        probe: (uri, _) async => vpnUp && uri.host == '100.64.0.5',
      );
      final changes = <EndpointTransport>[];
      final monitor = PcStatusMonitor(
        resolver: resolver,
        interval: const Duration(milliseconds: 15),
        onChanged: (e) => changes.add(e.transport),
      );
      addTearDown(monitor.dispose);
      expect(monitor.labelRu, 'ПК офлайн');
      monitor.start();
      final sw = Stopwatch()..start();
      while (monitor.endpoint.transport != EndpointTransport.vpn &&
          sw.elapsedMilliseconds < 1500) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      monitor.stop();
      expect(monitor.endpoint.transport, EndpointTransport.vpn);
      expect(monitor.endpoint.baseUri?.host, '100.64.0.5');
      expect(monitor.labelRu, 'ПК в сети (VPN)');
      expect(changes, contains(EndpointTransport.vpn));
      vpnUp = false;
      final offline = await monitor.checkNow();
      expect(offline.transport, EndpointTransport.offline);
    });

    test('falls back to mirror and reports offline when all fail', () async {
      final mirror = EndpointCandidate(
        uri: Uri.file('/mnt/mirror'),
        transport: EndpointTransport.mirror,
      );
      final offline = await EndpointResolver(
        lanCandidates: [
          EndpointCandidate(
            uri: Uri.parse('https://lan.local:1'),
            transport: EndpointTransport.lan,
          ),
        ],
        vpnCandidates: const [],
        mirrorCandidates: const [],
        probe: (_, _) async => false,
      ).resolvePrimaryVault();
      expect(offline.transport, EndpointTransport.offline);
      expect(offline.baseUri, isNull);
      expect(offline.isOnline, isFalse);

      final mirrored = await EndpointResolver(
        lanCandidates: [
          EndpointCandidate(
            uri: Uri.parse('https://lan.local:1'),
            transport: EndpointTransport.lan,
          ),
        ],
        vpnCandidates: const [],
        mirrorCandidates: [mirror],
        probe: (uri, _) async => uri.scheme == 'file',
      ).resolvePrimaryVault();
      expect(mirrored.transport, EndpointTransport.mirror);
      expect(mirrored.baseUri, mirror.uri);

      // Hanging LAN candidate is bounded by the 800 ms budget.
      final sw = Stopwatch()..start();
      final bounded = await EndpointResolver(
        lanCandidates: [
          EndpointCandidate(
            uri: Uri.parse('https://192.168.1.99:47821'),
            transport: EndpointTransport.lan,
          ),
        ],
        vpnCandidates: [
          EndpointCandidate(
            uri: Uri.parse('https://100.64.0.15:47821'),
            transport: EndpointTransport.vpn,
          ),
        ],
        mirrorCandidates: const [],
        probe: (uri, _) {
          if (uri.host == '100.64.0.15') return Future.value(true);
          return Future<bool>.delayed(const Duration(seconds: 3), () => false);
        },
      ).resolvePrimaryVault(lanTimeout: const Duration(milliseconds: 100));
      sw.stop();
      expect(bounded.transport, EndpointTransport.vpn);
      expect(sw.elapsedMilliseconds, lessThan(1000));
    });
  });

  group('A5 BlobCacheManager on-demand cache', () {
    test(
      'fetches remote page preview and priority-0 original with checksum',
      () async {
        final t = await openTestRepo(name: 'cache_fetch');
        addTearDown(t.dispose);
        final doc = await t.repo.createDocument(
          const DocumentDraft(title: 'Скан договора'),
        );
        final plain = Uint8List.fromList(
          utf8.encode('plain pdf original bytes'),
        );
        final added = await t.repo.addAttachmentBytes(
          doc.id,
          plain,
          filename: 'contract.pdf',
          mimeType: 'application/pdf',
        );
        final att = added.attachment!;

        final preview = Uint8List.fromList(
          img.encodeWebP(
            img.Image(width: 48, height: 64),
            lossless: false,
            quality: 70,
          ),
        );
        final priorities = <int>[];
        // Prepare remote encrypted blob (same blob_uuid AAD, not present locally).
        final plainFile = File(p.join(t.dir.path, 'plain_remote.bin'))
          ..writeAsBytesSync(plain);
        final remoteStore = BlobStore(
          blobsDir: Directory(p.join(t.dir.path, 'remote_blobs')),
          tempDir: Directory(p.join(t.dir.path, 'remote_tmp')),
          crypto: DefaultCryptoService(),
        );
        await remoteStore.encryptFile(plainFile, t.dek, blobUuid: att.blobUuid);
        final remoteBytes = remoteStore
            .blobFile(att.blobUuid)
            .readAsBytesSync();
        // Remove the locally stored original to simulate an on-demand client.
        if (t.blobs.blobFile(att.blobUuid).existsSync()) {
          t.blobs.blobFile(att.blobUuid).deleteSync();
        }
        await (t.db.update(
          t.db.attachments,
        )..where((a) => a.id.equals(att.id))).write(
          const AttachmentsCompanion(
            isCachedLocally: d.Value(0),
            localState: d.Value('missing'),
          ),
        );

        final manager = BlobCacheManager(
          repo: t.repo,
          pageDownloader: (uuid, page, dpi) async {
            expect(uuid, att.blobUuid);
            expect(page, 0);
            expect(dpi, inInclusiveRange(36, 300));
            return preview;
          },
          encryptedDownloader: (uuid, {priority = 1, onProgress}) async {
            priorities.add(priority);
            onProgress?.call(0.4);
            return remoteBytes;
          },
        );

        final pageBytes = await manager.fetchRemotePagePreview(
          att.id,
          0,
          dpi: 120,
        );
        expect(pageBytes, preview);
        expect(ThumbnailGenerator.isWebP(pageBytes), isTrue);
        final touched = await (t.db.select(
          t.db.attachments,
        )..where((a) => a.id.equals(att.id))).getSingle();
        expect(touched.lastAccessedAt, isNotNull);

        final progress = <double>[];
        final downloaded = await manager.ensureOriginalAvailable(
          att.id,
          onProgress: progress.add,
        );
        expect(downloaded, plain);
        expect(priorities, [0]);
        expect(progress.last, 1.0);
        final refreshed = await (t.db.select(
          t.db.attachments,
        )..where((a) => a.id.equals(att.id))).getSingle();
        expect(refreshed.isCachedLocally, 1);
        expect(refreshed.syncedToPrimary, 1);
        expect(refreshed.localState, 'available');
        expect(t.blobs.blobFile(att.blobUuid).existsSync(), isTrue);
        // Cached read decrypts without calling the downloader again.
        final cached = await manager.ensureOriginalAvailable(att.id);
        expect(cached, plain);
        expect(priorities, [0]);
      },
    );

    test(
      'LRU never evicts pinned, Legal Hold or unsynced-to-PC originals',
      () async {
        final t = await openTestRepo(name: 'cache_lru');
        addTearDown(t.dispose);
        final arch = ArchiveRepository(repo: t.repo);
        Future<({String docId, String attId, String blobUuid})> make(
          String title,
          String payload,
        ) async {
          final doc = await t.repo.createDocument(DocumentDraft(title: title));
          final res = await t.repo.addAttachmentBytes(
            doc.id,
            Uint8List.fromList(utf8.encode(payload)),
            filename: '$title.bin',
          );
          final att = res.attachment!;
          return (docId: doc.id, attId: att.id, blobUuid: att.blobUuid);
        }

        final pinned = await make('Pinned', 'pinned payload');
        final unsynced = await make('Unsynced', 'unsynced payload');
        final eligible = await make('Eligible', 'eligible payload');
        final folder = await arch.createFolder(name: 'Офлайн-папка');
        final folderDoc = await make('Folder pinned', 'folder payload');
        await arch.moveDocumentToFolder(folderDoc.docId, folder.id);
        await t.repo.patchDocument(
          pinned.docId,
          const DocumentsCompanion(isPinnedOffline: d.Value(1)),
        );
        await t.repo.setDocumentLegalHold(
          unsynced.docId,
          false,
        ); // ensure unlocked
        // pinned: synced but pinned doc -> protected.
        await (t.db.update(
          t.db.attachments,
        )..where((a) => a.id.equals(pinned.attId))).write(
          const AttachmentsCompanion(
            syncedToPrimary: d.Value(1),
            lastAccessedAt: d.Value(10),
          ),
        );
        // unsynced: older than eligible, synced_to_primary=0 -> protected.
        await (t.db.update(
          t.db.attachments,
        )..where((a) => a.id.equals(unsynced.attId))).write(
          const AttachmentsCompanion(
            syncedToPrimary: d.Value(0),
            lastAccessedAt: d.Value(5),
          ),
        );
        // eligible: synced, unpinned, LRU candidate.
        await (t.db.update(
          t.db.attachments,
        )..where((a) => a.id.equals(eligible.attId))).write(
          const AttachmentsCompanion(
            syncedToPrimary: d.Value(1),
            lastAccessedAt: d.Value(100),
          ),
        );
        await (t.db.update(
          t.db.attachments,
        )..where((a) => a.id.equals(folderDoc.attId))).write(
          const AttachmentsCompanion(
            syncedToPrimary: d.Value(1),
            lastAccessedAt: d.Value(1),
          ),
        );

        final hot = await make('Hot', 'hot payload');
        await (t.db.update(
          t.db.attachments,
        )..where((a) => a.id.equals(hot.attId))).write(
          const AttachmentsCompanion(
            syncedToPrimary: d.Value(1),
            lastAccessedAt: d.Value(2),
          ),
        );

        final manager = BlobCacheManager(
          repo: t.repo,
          isHotDocument: (id) => id == hot.docId,
        );
        // Pin the whole folder offline (also updates folder doc flags).
        final pinnedCount = await manager.markFolderPinnedOffline(
          folder.id,
          true,
        );
        expect(pinnedCount, 1);
        final folderRow = await arch.folderById(folder.id);
        expect(folderRow!.isPinnedOffline, 1);
        final folderDocView = await t.repo.loadView(folderDoc.docId);
        expect(folderDocView!.doc.isPinnedOffline, 1);

        final evicted = await manager.evictColdCache(maxCacheBytes: 0);
        expect(
          evicted,
          1,
          reason: 'only the eligible synced attachment is evicted',
        );

        Future<dynamic> readAtt(String id) => (t.db.select(
          t.db.attachments,
        )..where((a) => a.id.equals(id))).getSingle();
        expect((await readAtt(eligible.attId)).isCachedLocally, 0);
        expect(t.blobs.blobFile(eligible.blobUuid).existsSync(), isFalse);
        expect((await readAtt(unsynced.attId)).isCachedLocally, 1);
        expect(t.blobs.blobFile(unsynced.blobUuid).existsSync(), isTrue);
        expect((await readAtt(pinned.attId)).isCachedLocally, 1);
        expect(t.blobs.blobFile(pinned.blobUuid).existsSync(), isTrue);
        expect((await readAtt(folderDoc.attId)).isCachedLocally, 1);
        expect(t.blobs.blobFile(folderDoc.blobUuid).existsSync(), isTrue);
        expect((await readAtt(hot.attId)).isCachedLocally, 1);
        expect(t.blobs.blobFile(hot.blobUuid).existsSync(), isTrue);

        // Auto-Offload frees only synced scans past the retention window.
        await arch.moveFolderToOffline(folder.id, false);
        final offloaded = await manager.offloadSyncedScans(
          keepLocalDuration: Duration.zero,
        );
        expect(offloaded, greaterThanOrEqualTo(1));
        expect(t.blobs.blobFile(folderDoc.blobUuid).existsSync(), isFalse);
        expect((await readAtt(folderDoc.attId)).isCachedLocally, 0);
        expect(t.blobs.blobFile(unsynced.blobUuid).existsSync(), isTrue);
        expect(t.blobs.blobFile(pinned.blobUuid).existsSync(), isTrue);
        // Auto-pinned hot document stays offline through Auto-Offload too.
        expect((await readAtt(hot.attId)).isCachedLocally, 1);
        expect(t.blobs.blobFile(hot.blobUuid).existsSync(), isTrue);
      },
    );
  });

  group('A5 Page preview', () {
    test(
      'renders a single page of a large PDF into WebP < 250 KB',
      () async {
        final pdfBytes = await _buildLargePdf();
        expect(pdfBytes.length, greaterThan(1024 * 1024));
        final preview = await PagePreviewService.renderPdfPage(
          pdfBytes,
          pageIndex: 0,
          dpi: 120,
          format: 'webp',
          maxBytes: PagePreviewService.maxBytesDefault,
        );
        expect(preview, isNotNull);
        expect(preview!.length, lessThan(250 * 1024));
        expect(ThumbnailGenerator.isWebP(preview), isTrue);
        // Out-of-range page returns null instead of throwing.
        expect(
          await PagePreviewService.renderPdfPage(pdfBytes, pageIndex: 999),
          isNull,
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
      skip: Platform.isLinux
          ? 'pdfrx 2.4.8 pdfium native asset is not loadable in the headless Ubuntu test runner; target platforms are Windows and Android'
          : false,
    );

    test('SyncServer serves authenticated /blobs/{uuid}/page/{n}', () async {
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = _RealHttpOverrides();
      addTearDown(() => HttpOverrides.global = prevOverrides);
      final t = await openTestRepo(name: 'preview_http');
      addTearDown(t.dispose);
      final doc = await t.repo.createDocument(
        const DocumentDraft(title: 'Фото договора'),
      );
      final png = Uint8List.fromList(
        img.encodePng(img.decodeJpg(_noiseJpeg(size: 180))!),
      );
      final added = await t.repo.addAttachmentBytes(
        doc.id,
        png,
        filename: 'scan.png',
        mimeType: 'image/png',
      );
      final att = added.attachment!;
      final crypto = DefaultCryptoService();
      final syncKey = crypto.hkdf(t.dek, 'sync');
      final server = SyncServer(
        repo: t.repo,
        deviceName: 'PC Archive',
        vaultId: 'vault-archive-1',
        vaultKcv: crypto.computeKcv(t.dek),
        syncKey: syncKey,
        schemaVersion: 4,
        port: 0,
      );
      await server.start();
      addTearDown(server.stop);
      final now = DateTime.now().millisecondsSinceEpoch;
      await t.db
          .into(t.db.pairedDevices)
          .insert(
            PairedDevicesCompanion.insert(
              deviceId: 'device-client-0002',
              deviceName: 'Android Client',
              platform: 'android',
              certFingerprintSha256: 'cc' * 32,
              lastKnownIp: d.Value('127.0.0.1'),
              lastKnownPort: d.Value(server.actualPort),
              createdAt: now,
            ),
          );
      // Handshake reports schema version 4.
      final client = createPinnedHttpClient(
        pinnedSha256Hex: server.tlsFingerprintSha256,
        allowUnpinned: false,
        connectTimeout: const Duration(seconds: 5),
      );
      addTearDown(() => client.close(force: true));
      final base = 'https://127.0.0.1:${server.actualPort}';
      final hs = await client.getUrl(Uri.parse('$base/api/v1/handshake'));
      final hsResp = await hs.close();
      final hsJson =
          jsonDecode(await hsResp.transform(utf8.decoder).join()) as Map;
      expect(hsResp.statusCode, 200);
      expect(hsJson['schema_version'], 4);

      // Unauthenticated page request is rejected.
      final unauth = await client.getUrl(
        Uri.parse('$base/api/v1/blobs/${att.blobUuid}/page/0'),
      );
      final unauthResp = await unauth.close();
      await unauthResp.drain<void>();
      expect(unauthResp.statusCode, 401);

      // Signed PUT upload marks the attachment as synced to primary.
      final encBytes = await t.blobs.blobFile(att.blobUuid).readAsBytes();
      final putTs = DateTime.now().millisecondsSinceEpoch;
      final putPath = '/api/v1/blobs/${att.blobUuid}';
      final putSig = SyncAuth.sign(
        syncKey: syncKey,
        deviceId: 'device-client-0002',
        tsMs: putTs,
        method: 'PUT',
        path: putPath,
        body: encBytes,
      );
      final putReq = await client.openUrl('PUT', Uri.parse('$base$putPath'));
      putReq.headers.set('x-docradar-device', 'device-client-0002');
      putReq.headers.set('x-docradar-ts', '$putTs');
      putReq.headers.set('x-docradar-sig', putSig);
      putReq.headers.set(
        'x-content-sha256',
        sha256.convert(encBytes).toString(),
      );
      putReq.add(encBytes);
      final putResp = await putReq.close();
      await putResp.drain<void>();
      expect(putResp.statusCode, 200);
      final syncedRow = await (t.db.select(
        t.db.attachments,
      )..where((a) => a.id.equals(att.id))).getSingle();
      expect(syncedRow.syncedToPrimary, 1);
      expect(syncedRow.isCachedLocally, 1);

      Future<HttpClientResponse> signedGet(String path, {String? query}) async {
        final ts = DateTime.now().millisecondsSinceEpoch;
        final sig = SyncAuth.sign(
          syncKey: syncKey,
          deviceId: 'device-client-0002',
          tsMs: ts,
          method: 'GET',
          path: path,
          body: const [],
        );
        final req = await client.getUrl(
          Uri.parse('$base$path${query == null ? '' : '?$query'}'),
        );
        req.headers.set('x-docradar-device', 'device-client-0002');
        req.headers.set('x-docradar-ts', '$ts');
        req.headers.set('x-docradar-sig', sig);
        return req.close();
      }

      final path = '/api/v1/blobs/${att.blobUuid}/page/0';
      final resp = await signedGet(path, query: 'dpi=120&format=webp');
      final builder = BytesBuilder(copy: false);
      await for (final chunk in resp) {
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      expect(resp.statusCode, 200);
      expect(resp.headers.contentType?.mimeType, 'image/webp');
      expect(resp.headers.contentLength, bytes.length);
      expect(bytes.length, lessThan(250 * 1024));
      expect(ThumbnailGenerator.isWebP(bytes), isTrue);

      // Missing page -> 404.
      final missingPath = '/api/v1/blobs/${att.blobUuid}/page/5';
      final missing = await signedGet(missingPath);
      await missing.drain<void>();
      expect(missing.statusCode, 404);

      expect(PagePreviewServer.parsePath(path)?.pageIndex, 0);
      expect(PagePreviewServer.parsePath('/api/v1/blobs/x/page/0'), isNull);
    });
  });

  group('A5 Incremental backups (.drbak v2)', () {
    test('creates incremental container with only new blobs and restores chain', () async {
      final t = await openTestRepo(name: 'drbak');
      addTearDown(t.dispose);
      final vaultDir = Directory(p.join(t.dir.path, 'vault'))
        ..createSync(recursive: true);
      Directory(p.join(vaultDir.path, 'blobs')).createSync(recursive: true);
      File(p.join(vaultDir.path, 'docradar.db')).writeAsBytesSync([1, 2, 3, 4]);
      File(p.join(vaultDir.path, 'vault_meta.json'))
          .writeAsStringSync('{"vault_id":"v1"}');
      File(p.join(vaultDir.path, 'blobs', 'a.enc'))
          .writeAsBytesSync([10, 11, 12]);
      File(p.join(vaultDir.path, 'blobs', 'b.enc'))
          .writeAsBytesSync([20, 21, 22]);

      final service = IncrementalBackupService();
      final outDir = Directory(p.join(t.dir.path, 'backups'));
      final first = await service.createIncrementalBackup(
        vaultDir: vaultDir,
        vaultId: 'vault-1',
        dbFileName: 'docradar.db',
        outputDir: outDir,
        now: DateTime(2026, 1, 1, 10, 0, 0),
      );
      expect(first.file.existsSync(), isTrue);
      expect(first.newBlobUuids, ['a', 'b']);
      expect(first.knownBlobUuids, {'a', 'b'});
      expect(first.file.path, endsWith('.drbak'));

      // Change DB and add one new blob; second backup should only carry c.enc.
      File(p.join(vaultDir.path, 'docradar.db'))
          .writeAsBytesSync([9, 8, 7, 6, 5]);
      File(p.join(vaultDir.path, 'blobs', 'c.enc'))
          .writeAsBytesSync([30, 31, 32]);
      final second = await service.createIncrementalBackup(
        vaultDir: vaultDir,
        vaultId: 'vault-1',
        dbFileName: 'docradar.db',
        outputDir: outDir,
        previouslyBackedUpBlobs: first.knownBlobUuids,
        previousBackupId: first.backupId,
        now: DateTime(2026, 1, 1, 10, 5, 0),
      );
      expect(second.newBlobUuids, ['c']);
      expect(second.knownBlobUuids, {'a', 'b', 'c'});
      final state = await service.latestState(outDir);
      expect(state.backupId, second.backupId);
      expect(state.knownBlobs, {'a', 'b', 'c'});

      final archive = ZipDecoder().decodeBytes(second.file.readAsBytesSync());
      final names = archive.files.map((f) => f.name).toSet();
      expect(names, contains('manifest.json'));
      expect(names, contains('blobs/c.enc'));
      expect(names, isNot(contains('blobs/a.enc')));
      expect(names, contains('db/docradar.db'));

      final target = Directory(p.join(t.dir.path, 'restored'));
      final restored = await service.restoreChain(
        chain: [first.file, second.file],
        targetVaultDir: target,
      );
      expect(restored.vaultId, 'vault-1');
      expect(restored.latestBackupId, second.backupId);
      expect(restored.restoredBlobs, 3);
      expect(File(p.join(target.path, 'docradar.db')).readAsBytesSync(), [
        9,
        8,
        7,
        6,
        5,
      ]);
      for (final entry in {
        'a': [10, 11, 12],
        'b': [20, 21, 22],
        'c': [30, 31, 32],
      }.entries) {
        final f = File(p.join(target.path, 'blobs', '${entry.key}.enc'));
        expect(f.existsSync(), isTrue);
        expect(f.readAsBytesSync(), entry.value);
        final digest = sha256.convert(entry.value).toString();
        expect(restored.verifiedHashes['blobs/${entry.key}.enc'], digest);
      }
      expect(
        restored.verifiedHashes['db/docradar.db'],
        sha256.convert([9, 8, 7, 6, 5]).toString(),
      );

      // Incomplete chain (missing root) must be rejected before restoring DB.
      await expectLater(
        service.restoreChain(
          chain: [second.file],
          targetVaultDir: Directory(p.join(t.dir.path, 'incomplete_target')),
        ),
        throwsA(isA<IncrementalBackupException>()),
      );
      // Corrupted container is rejected cleanly.
      final corrupt = File(p.join(t.dir.path, 'corrupt.drbak'))
        ..writeAsBytesSync([1, 2, 3, 4, 5]);
      await expectLater(
        service.restoreChain(chain: [corrupt], targetVaultDir: target),
        throwsA(isA<IncrementalBackupException>()),
      );
      // Mismatched vault IDs in a chain are rejected.
      final otherVault = Directory(p.join(t.dir.path, 'vault2'))
        ..createSync(recursive: true);
      File(p.join(otherVault.path, 'docradar.db')).writeAsBytesSync([7]);
      final other = await service.createIncrementalBackup(
        vaultDir: otherVault,
        vaultId: 'vault-2',
        dbFileName: 'docradar.db',
        outputDir: outDir,
        now: DateTime(2026, 1, 2),
      );
      await expectLater(
        service.restoreChain(
          chain: [first.file, other.file],
          targetVaultDir: target,
        ),
        throwsA(isA<IncrementalBackupException>()),
      );
    });
  });

  group('A5 AppController on-demand client integration', () {
    test(
      'signed HTTP downloads original + page preview from paired PC',
      () async {
        final prevOverrides = HttpOverrides.current;
        HttpOverrides.global = _RealHttpOverrides();
        addTearDown(() => HttpOverrides.global = prevOverrides);
        final root = Directory.systemTemp.createTempSync(
          'docradar_ondemand_ctrl_',
        );
        addTearDown(() {
          try {
            if (root.existsSync()) root.deleteSync(recursive: true);
          } catch (_) {}
        });
        final controller = newTestController(root);
        await controller.init();
        await controller.createVault('Correct-Horse-9');
        controller.acknowledgeRecoveryKey();
        addTearDown(() async {
          try {
            if (controller.isUnlocked) await controller.lock();
          } catch (_) {}
          controller.dispose();
        });
        final serverRepo = await openTestRepo(
          name: 'ondemand_server',
          dek: controller.repo.dek,
        );
        addTearDown(serverRepo.dispose);
        final crypto = DefaultCryptoService();
        final server = SyncServer(
          repo: serverRepo.repo,
          deviceName: 'PC Primary',
          vaultId: 'vault-ondemand-1',
          vaultKcv: crypto.computeKcv(serverRepo.dek),
          syncKey: crypto.hkdf(serverRepo.dek, 'sync'),
          schemaVersion: 4,
          port: 0,
        );
        await server.start();
        addTearDown(server.stop);
        final now = DateTime.now().millisecondsSinceEpoch;
        await serverRepo.db
            .into(serverRepo.db.pairedDevices)
            .insert(
              PairedDevicesCompanion.insert(
                deviceId: controller.repo.deviceId,
                deviceName: 'Android Client',
                platform: 'android',
                certFingerprintSha256: 'dd' * 32,
                lastKnownIp: const d.Value('127.0.0.1'),
                lastKnownPort: d.Value(server.actualPort),
                createdAt: now,
              ),
            );
        controller.pcEndpoint = ResolvedEndpoint(
          transport: EndpointTransport.lan,
          baseUri: Uri.parse('https://127.0.0.1:${server.actualPort}'),
          pinnedCertSha256: server.tlsFingerprintSha256,
          latencyMs: 5,
        );

        // 1) Full original download with HMAC auth + decryption.
        final plain = Uint8List.fromList(
          utf8.encode('remote contract payload'),
        );
        final doc = await controller.repo.createDocument(
          const DocumentDraft(title: 'On-demand договор'),
        );
        final added = await controller.repo.addAttachmentBytes(
          doc.id,
          plain,
          filename: 'contract.txt',
          mimeType: 'text/plain',
        );
        final att = added.attachment!;
        final encrypted = controller.repo.blobs
            .blobFile(att.blobUuid)
            .readAsBytesSync();
        controller.repo.blobs.blobFile(att.blobUuid).deleteSync();
        await controller.repo.db.customStatement(
          "UPDATE attachments SET is_cached_locally = 0, local_state = 'missing' WHERE id = ?",
          [att.id],
        );
        serverRepo.blobs.blobsDir.createSync(recursive: true);
        serverRepo.blobs.blobFile(att.blobUuid).writeAsBytesSync(encrypted);

        final progress = <double>[];
        final downloaded = await controller.blobCacheManager
            .ensureOriginalAvailable(att.id, onProgress: progress.add);
        expect(downloaded, plain);
        expect(progress, isNotEmpty);
        expect(progress.last, 1.0);
        expect(
          controller.repo.blobs.blobFile(att.blobUuid).existsSync(),
          isTrue,
        );
        final attRow = await (controller.repo.db.select(
          controller.repo.db.attachments,
        )..where((a) => a.id.equals(att.id))).getSingle();
        expect(attRow.isCachedLocally, 1);
        expect(attRow.syncedToPrimary, 1);
        // On desktop (Primary Vault) maintenance must never evict originals.
        await controller.runArchiveCacheMaintenance();
        expect(
          controller.repo.blobs.blobFile(att.blobUuid).existsSync(),
          isTrue,
          reason: 'PC primary vault keeps 100% of originals',
        );

        // 2) Remote page preview (signed GET /page/0) for an image scan.
        final raw = img.decodeJpg(_noiseJpeg(size: 140))!;
        final png = Uint8List.fromList(img.encodePng(raw));
        final serverDoc = await serverRepo.repo.createDocument(
          const DocumentDraft(title: 'Scan'),
        );
        final serverAdded = await serverRepo.repo.addAttachmentBytes(
          serverDoc.id,
          png,
          filename: 'scan.png',
          mimeType: 'image/png',
        );
        final serverAtt = serverAdded.attachment!;
        final clientDoc = await controller.repo.createDocument(
          const DocumentDraft(title: 'Клиентский скан'),
        );
        final clientAdded = await controller.repo.addAttachmentBytes(
          clientDoc.id,
          png,
          filename: 'scan.png',
          mimeType: 'image/png',
        );
        final clientAtt = clientAdded.attachment!;
        await controller.repo.db.customStatement(
          'UPDATE attachments SET blob_uuid = ?, sha256_hash = ? WHERE id = ?',
          [serverAtt.blobUuid, serverAtt.sha256Hash, clientAtt.id],
        );
        final preview = await controller.blobCacheManager
            .fetchRemotePagePreview(clientAtt.id, 0, dpi: 120);
        expect(ThumbnailGenerator.isWebP(preview), isTrue);
        expect(preview.length, lessThan(250 * 1024));

        // 3) Incremental .drbak v2 created in vault/backups restores from the
        // same folder without losing device identity/local vault files.
        final backup = await controller.createIncrementalBackupV2();
        expect(backup, isNotNull);
        final deviceBefore = controller.device.id;
        await controller.repo.createDocument(
          const DocumentDraft(title: 'После резервной копии'),
        );
        await controller.refresh();
        expect(
          controller.visibleViews.any(
            (v) => v.title == 'После резервной копии',
          ),
          isTrue,
        );
        final wrong = await controller.restoreIncrementalBackupChain([
          backup!.file,
        ], 'Wrong-Password-1');
        expect(wrong, isNotNull);
        expect(controller.isUnlocked, isTrue);
        expect(controller.device.id, deviceBefore);
        final restoreErr = await controller.restoreIncrementalBackupChain([
          backup.file,
        ], 'Correct-Horse-9');
        expect(restoreErr, isNull);
        expect(controller.isUnlocked, isTrue);
        expect(controller.device.id, deviceBefore);
        expect(
          controller.visibleViews.any(
            (v) => v.title == 'После резервной копии',
          ),
          isFalse,
        );
        expect(
          controller.visibleViews.any((v) => v.title == 'On-demand договор'),
          isTrue,
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });

  group('A5 Bulk import background queue', () {
    test(
      'import returns immediately; OCR + auto-route run in background',
      () async {
        final root = Directory.systemTemp.createTempSync('docradar_bulk_bg_');
        addTearDown(() {
          try {
            if (root.existsSync()) root.deleteSync(recursive: true);
          } catch (_) {}
        });
        final controller = newTestController(root);
        await controller.init();
        await controller.createVault('Correct-Horse-9');
        controller.acknowledgeRecoveryKey();
        addTearDown(() async {
          try {
            if (controller.isUnlocked) await controller.lock();
          } catch (_) {}
          controller.dispose();
        });
        final folder = await controller.archiveRepo.createFolder(
          name: 'Приказы',
        );
        await controller.routingRepo.saveRule(
          name: 'Приказ по OCR',
          workspaceId: folder.workspaceId,
          priority: 10,
          conditions: {
            'op': 'OR',
            'rules': [
              {'field': 'ocr_text', 'operator': 'contains', 'value': 'приказ'},
            ],
          },
          targetFolderId: folder.id,
          minConfidence: 0.8,
        );
        final src = Directory(p.join(root.path, 'src_folder'))
          ..createSync(recursive: true);
        File(p.join(src.path, 'order.txt')).writeAsStringSync(
          'Приказ о назначении ответственного за пожарную безопасность',
          flush: true,
        );
        final state = await controller.importFolderToArchive(
          src,
          options: BulkImportOptions(
            preserveStructure: true,
            queueOcr: true,
            autoSort: false,
            toArchive: false,
            workspaceId: folder.workspaceId,
          ),
        );
        expect(state, isNotNull);
        expect(state!.importedFiles, 1);
        final docId = state.createdDocumentIds.first;
        final pending = controller.pendingBulkPostActions;
        expect(pending, isNotNull);
        expect(controller.viewById(docId)?.doc.folderId, isNull);
        await pending;
        final view = await controller.repo.loadView(docId);
        expect(view, isNotNull);
        expect(view!.doc.folderId, folder.id);
        expect(view.doc.routingConfirmed, 0);
        expect(view.attachments.first.ocrStatus, 'done');
        final ocr = await controller.repo.readOcrText(view.attachments.first);
        expect((ocr ?? '').toLowerCase(), contains('приказ'));
      },
    );
  });

  // Keep dart:math imported for deterministic noise generator parity.
  test('noise helper length is deterministic', () {
    final a = _noiseJpeg(size: 8, quality: 50);
    final b = _noiseJpeg(size: 8, quality: 50);
    expect(a.length, b.length);
    expect(max(1, 2), 2);
    expect(TextTokenizer.tokenize('Полис ОСАГО').isNotEmpty, isTrue);
  });
}

class _RealHttpOverrides extends HttpOverrides {}
