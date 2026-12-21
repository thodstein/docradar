import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/core/calendar/workday_calculator.dart';
import 'package:docradar/core/crypto/blob_store.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/database/app_database.dart';
import 'package:docradar/core/sync/hlc_clock.dart';
import 'package:docradar/data/document_repository.dart';
import 'package:path/path.dart' as p;

/// In-memory vault repository with isolated blob/temp directories for unit
/// tests (no SQLCipher, no platform channels, no UI).
class TestRepo {
  TestRepo({required this.dir, required this.db, required this.repo, required this.blobs, required this.dek});
  final Directory dir;
  final AppDatabase db;
  final BlobStore blobs;
  final VaultRepository repo;
  final Uint8List dek;

  Future<void> dispose() async {
    try {
      await db.close();
    } catch (_) {}
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {}
  }
}

Uint8List testDek([int seed = 3]) =>
    Uint8List.fromList(List<int>.generate(32, (i) => (i * 7 + seed * 13) & 0xff));

Future<TestRepo> openTestRepo({
  String name = 'repo',
  String deviceId = 'device-test-0001',
  Uint8List? dek,
  DateTime Function()? now,
  bool defaults = true,
}) async {
  final dir = Directory.systemTemp.createTempSync('docradar_repo_${name}_');
  final db = AppDatabase.memory();
  final crypto = DefaultCryptoService();
  final blobStore = BlobStore(
    blobsDir: Directory(p.join(dir.path, 'blobs')),
    tempDir: Directory(p.join(dir.path, 'tmp')),
    crypto: crypto,
  );
  final key = dek ?? testDek();
  final repo = VaultRepository(
    db: db,
    blobs: blobStore,
    crypto: crypto,
    dek: key,
    clock: HlcClock(deviceId: deviceId),
    deviceId: deviceId,
    calendar: WorkdayCalculator.empty(),
    now: now,
  );
  if (defaults) await repo.ensureDefaultWorkspaces();
  return TestRepo(dir: dir, db: db, repo: repo, blobs: blobStore, dek: key);
}

/// Writes [bytes] to a fresh file inside [dir] and returns it.
Future<File> writeTempFile(Directory dir, String name, List<int> bytes) async {
  final f = File(p.join(dir.path, name));
  f.parent.createSync(recursive: true);
  await f.writeAsBytes(bytes, flush: true);
  return f;
}
