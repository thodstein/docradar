import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:docradar/core/crypto/blob_store.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/crypto/recovery_key.dart';
import 'package:docradar/core/crypto/vault_manager.dart';
import 'package:docradar/core/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  final crypto = DefaultCryptoService();
  late Directory tmpRoot;

  setUp(() {
    tmpRoot = Directory.systemTemp.createTempSync('docradar_test_');
  });

  tearDown(() {
    try {
      if (tmpRoot.existsSync()) tmpRoot.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('Recovery Key', () {
    test('generates 24 BIP-39 words and round-trips 256-bit entropy', () {
      final entropy = randomBytes(32);
      final words = generateRecoveryWords(entropy);
      expect(words.split(' ').length, 24);
      final decoded = recoveryWordsToEntropy(words.toUpperCase().replaceAll(' ', '   '));
      expect(decoded, entropy);
    });

    test('rejects a wrong checksum and unknown words', () {
      final words = generateRecoveryWords(randomBytes(32)).split(' ');
      expect(() => recoveryWordsToEntropy('${words.take(23).join(' ')} abandon'), throwsA(isA<RecoveryKeyFormatException>()));
      expect(() => recoveryWordsToEntropy(words.take(12).join(' ')), throwsA(isA<RecoveryKeyFormatException>()));
      words[3] = 'notaword';
      expect(() => recoveryWordsToEntropy(words.join(' ')), throwsA(isA<RecoveryKeyFormatException>()));
    });
  });

  group('DefaultCryptoService', () {
    test('AES-256-GCM wrap / unwrap round-trip and tamper detection', () async {
      final kek = randomBytes(32);
      final dek = randomBytes(32);
      final wrapped = await crypto.wrapKey(dek, kek, aad: [1, 2, 3]);
      expect(await crypto.unwrapKey(wrapped, kek, aad: [1, 2, 3]), dek);
      expect(() => crypto.unwrapKey(wrapped, randomBytes(32), aad: [1, 2, 3]), throwsA(isA<CryptoException>()));
      expect(() => crypto.unwrapKey(wrapped, kek, aad: [9]), throwsA(isA<CryptoException>()));
    });

    test('deriveKek is deterministic for the same password and salt', () async {
      final salt = randomBytes(16);
      final a = await crypto.deriveKek('correct horse battery staple', salt, params: KdfParams.fast);
      final b = await crypto.deriveKek('correct horse battery staple', salt, params: KdfParams.fast);
      final c = await crypto.deriveKek('wrong password', salt, params: KdfParams.fast);
      expect(a, b);
      expect(a, isNot(c));
      expect(a.length, 32);
    });

    test('HKDF is deterministic and purpose-separated', () {
      final dek = randomBytes(32);
      final a = crypto.hkdf(dek, 'sqlcipher');
      final b = crypto.hkdf(dek, 'sqlcipher');
      final c = crypto.hkdf(dek, 'sync');
      final long = crypto.hkdf(dek, 'x', length: 64);
      expect(a, b);
      expect(a, isNot(c));
      expect(long.length, 64);
      expect(long.sublist(0, 32), isNot(a));
    });

    test('wraps DEK with the Recovery Key phrase', () async {
      final dek = randomBytes(32);
      final rk = crypto.generateRecoveryKey();
      final wrapped = await crypto.wrapDekWithRecoveryKey(dek, rk);
      expect(await crypto.unwrapDekWithRecoveryKey(wrapped, rk), dek);
      expect(() => crypto.unwrapDekWithRecoveryKey(wrapped, crypto.generateRecoveryKey()), throwsA(isA<CryptoException>()));
    });
  });

  group('VaultManager', () {
    VaultManager create() => VaultManager(
          crypto: crypto,
          vaultDir: Directory(p.join(tmpRoot.path, 'vault')),
          kdfParams: KdfParams.fast,
        );

    test('create, unlock with password, lock, wrong password', () async {
      final vault = create();
      expect(vault.hasVault, isFalse);
      final created = await vault.createVault('Master#Pass123');
      expect(await vault.biometricsEnabled, isFalse);
      expect(vault.isUnlocked, isTrue);
      expect(created.recoveryKey.split(' ').length, 24);
      final metaFile = vault.metaFile;
      expect(metaFile.existsSync(), isTrue);
      // The metadata file must not contain the password or the plaintext DEK.
      final metaText = metaFile.readAsStringSync();
      expect(metaText.contains('Master#Pass123'), isFalse);
      final dekHex = vault.dek.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      expect(metaText.toLowerCase().contains(dekHex), isFalse);

      final dekBefore = Uint8List.fromList(vault.dek);
      vault.lock();
      expect(vault.isUnlocked, isFalse);
      expect(() => vault.dek, throwsA(isA<CryptoException>()));
      expect(() => vault.unlockWithPassword('wrong password'), throwsA(isA<CryptoException>()));
      await vault.unlockWithPassword('Master#Pass123');
      expect(vault.dek, dekBefore);
    });

    test('recovery flow: unlock with key, reset password, regenerate key', () async {
      final vault = create();
      final created = await vault.createVault('Master#Pass123');
      final dek = Uint8List.fromList(vault.dek);
      vault.lock();

      expect(() => vault.unlockWithRecoveryKey('not a key'), throwsA(isA<RecoveryKeyFormatException>()));
      await vault.unlockWithRecoveryKey(created.recoveryKey);
      expect(vault.dek, dek);
      vault.lock();

      await vault.resetMasterPasswordWithRecoveryKey(created.recoveryKey, 'NewMaster#456');
      expect(vault.isUnlocked, isTrue);
      expect(vault.dek, dek);
      vault.lock();
      expect(() => vault.unlockWithPassword('Master#Pass123'), throwsA(isA<CryptoException>()));
      await vault.unlockWithPassword('NewMaster#456');
      expect(vault.dek, dek);

      final newRecovery = await vault.regenerateRecoveryKey();
      expect(newRecovery, isNot(created.recoveryKey));
      final newDek = Uint8List.fromList(vault.dek);
      vault.lock();
      await vault.resetMasterPasswordWithRecoveryKey(newRecovery, 'Third#Master789');
      expect(vault.dek, newDek);
    });

    test('change master password keeps DEK and invalidates old password', () async {
      final vault = create();
      await vault.createVault('OldMaster#123');
      final dek = Uint8List.fromList(vault.dek);
      vault.lock();
      expect(() => vault.changeMasterPassword('Another#1234', currentPassword: 'bad password'), throwsA(isA<CryptoException>()));
      await vault.changeMasterPassword('Another#1234', currentPassword: 'OldMaster#123');
      expect(vault.meta!.wrappedDek.cipherB64, isNotEmpty);
      vault.lock();
      expect(() => vault.unlockWithPassword('OldMaster#123'), throwsA(isA<CryptoException>()));
      await vault.unlockWithPassword('Another#1234');
      expect(vault.dek, dek);

      final bg = await vault.biometricsEnabled;
      await vault.enableBiometrics();
      expect(await vault.biometricsEnabled, isTrue);
      vault.lock();
      expect(bg, isFalse);
      expect(await vault.unlockWithBiometrics(), isTrue);
      expect(vault.dek, dek);
    });
  });

  group('BlobStore (chunked AES-256-GCM)', () {
    test('encrypts and decrypts an 11 MiB file in 64 KiB chunks', () async {
      final vault = VaultManager(crypto: crypto, vaultDir: Directory(p.join(tmpRoot.path, 'vault')), kdfParams: KdfParams.fast);
      await vault.createVault('Master#Pass123');
      final store = BlobStore(blobsDir: vault.blobsDir, tempDir: vault.tempDir);
      final rng = Random(42);
      final plain = Uint8List(11 * 1024 * 1024 + 12345);
      for (var i = 0; i < plain.length; i++) {
        plain[i] = rng.nextInt(256);
      }
      final src = File(p.join(tmpRoot.path, 'plain_big.bin'))..writeAsBytesSync(plain);
      final stored = await store.encryptFile(src, vault.dek);
      expect(stored.plainBytes, plain.length);
      expect(stored.sha256, crypto.computeSha256(plain));
      expect(stored.sizeBytes, greaterThan(plain.length));
      // Header 16 bytes + per-chunk overhead (4 length + 16 tag) across >176 chunks.
      final chunks = (plain.length / (64 * 1024)).ceil();
      expect(stored.sizeBytes, 16 + plain.length + chunks * 20);

      // The ciphertext must not contain plaintext magic / runs from the source.
      final enc = store.blobFile(stored.blobUuid).readAsBytesSync();
      expect(enc.sublist(0, 4), [0x44, 0x52, 0x42, 0x31]); // "DRB1"
      expect(enc.sublist(16, 32), isNot(plain.sublist(0, 16)));

      // Wrong key fails integrity.
      expect(
        () => store.decryptBytes(stored.blobUuid, randomBytes(32)),
        throwsA(isA<CryptoException>()),
      );

      final out = await store.decryptToTemp(stored.blobUuid, vault.dek, filename: 'restored.bin', expectedSha256: stored.sha256);
      expect(out.readAsBytesSync(), plain);
      expect(p.isWithin(vault.tempDir.path, out.path), isTrue);
      store.deleteTempFile(out);
      expect(out.existsSync(), isFalse);
      expect(vault.tempDir.listSync(), isEmpty);

      // Tampering with a ciphertext chunk is detected.
      final tampered = Uint8List.fromList(enc);
      tampered[80] ^= 0xFF;
      store.blobFile(stored.blobUuid).writeAsBytesSync(tampered);
      expect(
        () => store.decryptBytes(stored.blobUuid, vault.dek),
        throwsA(isA<CryptoException>()),
      );
    });

    test('header format and AAD binding reject cross-blob swaps', () async {
      final dek = randomBytes(32);
      final store = BlobStore(blobsDir: Directory(p.join(tmpRoot.path, 'blobs')), tempDir: Directory(p.join(tmpRoot.path, 'tmp')));
      final src = File(p.join(tmpRoot.path, 'small.txt'))..writeAsStringSync('Секретный документ № 42');
      final a = await store.encryptFile(src, dek);
      final b = await store.encryptFile(src, dek);
      expect(a.blobUuid, isNot(b.blobUuid));
      // Copy blob A's bytes under blob B's UUID: AAD mismatch must fail.
      store.blobFile(b.blobUuid).writeAsBytesSync(store.blobFile(a.blobUuid).readAsBytesSync());
      expect(() => store.decryptBytes(b.blobUuid, dek), throwsA(isA<CryptoException>()));
      expect(await store.decryptBytes(a.blobUuid, dek, expectedSha256: a.sha256), isNotEmpty);
    });

    test('cleanupTemp wipes every decrypted artifact', () async {
      final store = BlobStore(blobsDir: Directory(p.join(tmpRoot.path, 'blobs')), tempDir: Directory(p.join(tmpRoot.path, 'tmp')));
      store.tempDir.createSync(recursive: true);
      File(p.join(store.tempDir.path, 'leak.pdf')).writeAsStringSync('plain');
      Directory(p.join(store.tempDir.path, 'nested')).createSync();
      await store.cleanupTemp();
      expect(store.tempDir.listSync(), isEmpty);
    });
  });

  group('SQLCipher database', () {
    test('opens an encrypted database with PRAGMA key and stores no plaintext', () async {
      final vaultDir = Directory(p.join(tmpRoot.path, 'dbvault'));
      final db = AppDatabase.openEncrypted(File(p.join(vaultDir.path, 'vault_test.db')), randomBytes(32));
      final version = await db.cipherVersion();
      addTearDown(db.close);
      // ignore: avoid_print
      if (version.isEmpty) {
        fail('SQLCipher is not active: PRAGMA cipher_version returned empty');
      }
      expect(version, isNotEmpty);
      await db.customStatement('CREATE TABLE t (id TEXT PRIMARY KEY, secret TEXT)');
      await db.customStatement("INSERT INTO t VALUES ('1', 'Секретная строка 12345')");
      final row = await db.customSelect('SELECT secret FROM t').getSingle();
      expect(row.read<String>('secret'), 'Секретная строка 12345');
      await db.close();
      final raw = File(p.join(vaultDir.path, 'vault_test.db')).readAsBytesSync();
      final rawText = String.fromCharCodes(raw);
      expect(rawText.contains('Секретная строка'), isFalse);
    });
  });
}
