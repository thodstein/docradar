import 'dart:convert';
import 'dart:io';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/database/app_database.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/services/sync/sync_client.dart';
import 'package:docradar/services/sync/sync_server.dart';
import 'package:drift/drift.dart' as d;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/repo_harness.dart';
import '../support/widget_harness.dart';

const _password = 'Correct-Horse-9';

Directory _tmpRoot() => Directory.systemTemp.createTempSync('docradar_ctrl_');

Future<AppController> _unlockedController(Directory root) async {
  final c = newTestController(root);
  await c.init();
  expect(c.stage, VaultStage.onboarding);
  final key = await c.createVault(_password);
  expect(key, isNotNull);
  c.acknowledgeRecoveryKey();
  expect(c.stage, VaultStage.unlocked);
  return c;
}

Future<void> _disposeController(AppController c) async {
  try {
    if (c.isUnlocked) await c.lock();
  } catch (_) {}
  try {
    await c.stopSyncServer();
  } catch (_) {}
  c.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('vault lifecycle via controller', () {
    test('createVault creates default workspaces; lock wipes state; unlock restores it', () async {
      final root = _tmpRoot();
      final c = await _unlockedController(root);
      addTearDown(() async {
        await _disposeController(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });

      expect(c.workspaces.map((w) => w.name).toList(), ['Личное', 'Работа', 'Семья']);

      final doc = await c.repo.createDocument(DocumentDraft(title: 'Паспорт', dueDate: DateTime(2027, 1, 10)));
      await c.refresh();
      expect(c.visibleViews.map((v) => v.id), contains(doc.id));

      await c.lock();
      expect(c.stage, VaultStage.locked);
      expect(c.views, isEmpty);
      expect(c.workspaces, isEmpty);
      expect(() => c.repo, throwsStateError);

      expect(await c.unlock('wrong-password'), isFalse);
      expect(c.errorMessage, isNotNull);
      expect(await c.unlock(_password), isTrue);
      expect(c.stage, VaultStage.unlocked);
      expect(c.views.map((v) => v.id), contains(doc.id));
      expect(c.workspaces.map((w) => w.name).toList(), ['Личное', 'Работа', 'Семья']);
    });

    test('panicLock wipes state and temp dir', () async {
      final root = _tmpRoot();
      final c = await _unlockedController(root);
      addTearDown(() async {
        await _disposeController(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final tmpDir = Directory(p.join(c.vaultDir.path, 'tmp'));
      tmpDir.createSync(recursive: true);
      final leftover = File(p.join(tmpDir.path, 'view_leak', 'secret.bin'));
      leftover.parent.createSync(recursive: true);
      leftover.writeAsStringSync('plaintext');
      await c.repo.createDocument(const DocumentDraft(title: 'Секрет'));

      await c.panicLock();
      expect(c.stage, VaultStage.locked);
      expect(c.views, isEmpty);
      expect(leftover.existsSync(), isFalse);
    });
  });

  group('private workspaces', () {
    test('PIN gate hides documents; wrong PIN rejected; survives lock/unlock', () async {
      final root = _tmpRoot();
      final c = await _unlockedController(root);
      addTearDown(() async {
        await _disposeController(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });

      final secret = await c.repo.createWorkspace('Секретное');
      final open = c.workspaces.firstWhere((w) => w.name == 'Личное');
      final secretDoc = await c.repo.createDocument(DocumentDraft(workspaceId: secret.id, title: 'Тайный документ'));
      final openDoc = await c.repo.createDocument(DocumentDraft(workspaceId: open.id, title: 'Обычный документ'));

      // Enabling privacy without a PIN and without biometrics is refused.
      await expectLater(
        c.setWorkspacePrivacy(secret, isPrivate: true),
        throwsA(isA<StateError>()),
      );
      // Too-short PIN is refused.
      await expectLater(c.setWorkspacePin(secret.id, '12'), throwsA(isA<StateError>()));

      await c.setWorkspacePrivacy(secret, isPrivate: true, pin: '2468');
      expect(c.hasWorkspacePin(secret.id), isTrue);
      final lockedWs = c.workspaces.firstWhere((w) => w.id == secret.id);
      expect(c.isWorkspaceLocked(lockedWs), isTrue);
      expect(c.visibleViews.map((v) => v.id), [openDoc.id]);
      expect(c.hiddenPrivateViews.map((v) => v.id), [secretDoc.id]);
      expect(c.viewById(secretDoc.id), isNull);
      expect(c.viewById(openDoc.id), isNotNull);
      expect(c.lockedPrivateWorkspaces.map((w) => w.id), [secret.id]);

      // Wrong / empty PIN does not unlock.
      expect(await c.unlockPrivateWorkspace(secret.id), 'Введите PIN-код пространства.');
      expect(await c.unlockPrivateWorkspace(secret.id, pin: '0000'), 'Неверный PIN-код.');
      expect(c.visibleViews.map((v) => v.id), [openDoc.id]);

      // Correct PIN reveals the workspace for this session only.
      expect(await c.unlockPrivateWorkspace(secret.id, pin: ' 2468 '), isNull);
      expect(c.visibleViews.map((v) => v.id), containsAll([secretDoc.id, openDoc.id]));
      expect(c.hiddenPrivateViews, isEmpty);
      expect(c.lockedPrivateWorkspaces, isEmpty);

      // Locking the session clears the in-memory unlock and reloads the PIN hash.
      await c.lock();
      expect(await c.unlock(_password), isTrue);
      expect(c.hasWorkspacePin(secret.id), isTrue);
      final wsAfter = c.workspaces.firstWhere((w) => w.id == secret.id);
      expect(c.isWorkspaceLocked(wsAfter), isTrue);
      expect(c.visibleViews.map((v) => v.id), isNot(contains(secretDoc.id)));
      expect(await c.unlockPrivateWorkspace(secret.id, pin: '2468'), isNull);
      expect(c.visibleViews.map((v) => v.id), contains(secretDoc.id));

      // Only a salted PBKDF2 hash is stored on disk, never the PIN.
      final pinFile = File(p.join(c.vaultDir.path, 'private_workspaces.json'));
      expect(pinFile.existsSync(), isTrue);
      final raw = pinFile.readAsStringSync();
      expect(raw.contains('2468'), isFalse);
      final stored = (jsonDecode(raw) as Map)[secret.id] as Map;
      expect(stored['hash'].toString().length, 64);
      expect(base64Decode(stored['salt'].toString()).length, 16);

      // Turning privacy off clears the flag and the stored PIN.
      await c.setWorkspacePrivacy(c.workspaces.firstWhere((w) => w.id == secret.id), isPrivate: false);
      expect(c.hasWorkspacePin(secret.id), isFalse);
      expect(c.visibleViews.map((v) => v.id), contains(secretDoc.id));
      expect(c.lockedPrivateWorkspaces, isEmpty);
    });

    test('lockAllPrivateWorkspaces hides all unlocked private workspaces again', () async {
      final root = _tmpRoot();
      final c = await _unlockedController(root);
      addTearDown(() async {
        await _disposeController(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final a = await c.repo.createWorkspace('A');
      final b = await c.repo.createWorkspace('B');
      await c.repo.createDocument(DocumentDraft(workspaceId: a.id, title: 'Док A'));
      await c.repo.createDocument(DocumentDraft(workspaceId: b.id, title: 'Док B'));
      await c.refresh();
      await c.setWorkspacePrivacy(c.workspaces.firstWhere((w) => w.id == a.id), isPrivate: true, pin: '1111');
      await c.setWorkspacePrivacy(c.workspaces.firstWhere((w) => w.id == b.id), isPrivate: true, pin: '2222');
      expect(c.lockedPrivateWorkspaces, hasLength(2));
      expect(c.hiddenPrivateViews, hasLength(2));
      expect(await c.unlockPrivateWorkspace(a.id, pin: '1111'), isNull);
      expect(await c.unlockPrivateWorkspace(b.id, pin: '2222'), isNull);
      expect(c.lockedPrivateWorkspaces, isEmpty);
      c.lockAllPrivateWorkspaces();
      expect(c.lockedPrivateWorkspaces, hasLength(2));
      expect(c.hiddenPrivateViews, hasLength(2));
    });
  });

  group('deep links', () {
    test('parses docradar://doc/<id> and docradar://dossier/<id>, ignores others', () async {
      final root = _tmpRoot();
      final c = await _unlockedController(root);
      addTearDown(() async {
        await _disposeController(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });

      expect(c.docUri('abc-123'), 'docradar://doc/abc-123');
      expect(c.parseDeepLink(c.docUri('abc-123')), (entity: 'doc', id: 'abc-123'));
      expect(c.dossierUri('dos-9'), 'docradar://dossier/dos-9');
      expect(c.parseDeepLink(c.dossierUri('dos-9')), (entity: 'dossier', id: 'dos-9'));
      expect(c.parseDeepLink('  docradar://doc/xyz  '), (entity: 'doc', id: 'xyz'));
      expect(c.parseDeepLink('docradar://doc/xyz?tab=files'), (entity: 'doc', id: 'xyz'));

      expect(c.parseDeepLink(null), isNull);
      expect(c.parseDeepLink(''), isNull);
      expect(c.parseDeepLink('docradar://doc'), isNull);
      expect(c.parseDeepLink('docradar://doc/'), isNull);
      expect(c.parseDeepLink('docradar://other/abc'), isNull);
      expect(c.parseDeepLink('https://docradar.app/doc/abc'), isNull);

      expect(c.consumePendingDeepLink(), isNull);
      c.handleDeepLink('docradar://doc/abc-123');
      expect(c.consumePendingDeepLink(), 'docradar://doc/abc-123');
      expect(c.consumePendingDeepLink(), isNull);
    });
  });

  group('sync bookkeeping', () {
    test('pendingChangelogCount tracks unpushed local entries per active device', () async {
      final root = _tmpRoot();
      final c = await _unlockedController(root);
      addTearDown(() async {
        await _disposeController(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });

      await c.repo.createDocument(const DocumentDraft(title: 'Первый'));
      // No paired devices: nothing is pending.
      expect(await c.pendingChangelogCount(), 0);

      // Revoked device only: still nothing pending.
      await c.db!.into(c.db!.pairedDevices).insert(PairedDevicesCompanion.insert(
            deviceId: 'device-revoked-1',
            deviceName: 'Старый',
            platform: 'android',
            certFingerprintSha256: '',
            lastPushedHlc: const d.Value(''),
            isRevoked: const d.Value(1),
            createdAt: DateTime.now().millisecondsSinceEpoch,
          ));
      expect(await c.pendingChangelogCount(), 0);

      await c.db!.into(c.db!.pairedDevices).insert(PairedDevicesCompanion.insert(
            deviceId: 'device-active-2',
            deviceName: 'Телефон',
            platform: 'android',
            certFingerprintSha256: '',
            lastPushedHlc: const d.Value(''),
            isRevoked: const d.Value(0),
            createdAt: DateTime.now().millisecondsSinceEpoch,
          ));
      final initial = await c.pendingChangelogCount();
      expect(initial, greaterThan(0));
      expect(
        initial,
        await _localOriginCount(c),
        reason: 'count equals all local-origin changelog entries when the cursor is empty',
      );

      // Advance the device cursor past everything pushed so far.
      final maxHlc = await _maxLocalHlc(c);
      await c.db!.customStatement(
        "UPDATE paired_devices SET last_pushed_hlc = ? WHERE device_id = 'device-active-2'",
        [maxHlc],
      );
      expect(await c.pendingChangelogCount(), 0);

      // A new local change becomes pending again; a revoked device does not count.
      await c.repo.createDocument(const DocumentDraft(title: 'Второй'));
      expect(await c.pendingChangelogCount(), greaterThan(0));
    });

    test('revokeDevice toggles is_revoked and tolerates missing rows', () async {
      final root = _tmpRoot();
      final c = await _unlockedController(root);
      addTearDown(() async {
        await _disposeController(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });

      await c.db!.into(c.db!.pairedDevices).insert(PairedDevicesCompanion.insert(
            deviceId: 'device-tablet-1',
            deviceName: 'Планшет',
            platform: 'android',
            certFingerprintSha256: '',
            createdAt: DateTime.now().millisecondsSinceEpoch,
          ));
      Future<PairedDevice> row() =>
          (c.db!.select(c.db!.pairedDevices)..where((t) => t.deviceId.equals('device-tablet-1'))).getSingle();
      expect((await row()).isRevoked, 0);
      await c.revokeDevice('device-tablet-1', true);
      expect((await row()).isRevoked, 1);
      expect((await c.refreshPairedDevices()).single.isRevoked, 1);
      await c.revokeDevice('device-tablet-1', false);
      expect((await row()).isRevoked, 0);
      // Unknown id is a no-op.
      await c.revokeDevice('no-such-device', true);
      expect((await row()).isRevoked, 0);
    });

    test('updatePairedDeviceAddress stores host/port; removePairedDevice deletes row', () async {
      final root = _tmpRoot();
      final c = await _unlockedController(root);
      addTearDown(() async {
        await _disposeController(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      await c.db!.into(c.db!.pairedDevices).insert(PairedDevicesCompanion.insert(
            deviceId: 'device-tablet-2',
            deviceName: 'Планшет',
            platform: 'android',
            certFingerprintSha256: '',
            createdAt: DateTime.now().millisecondsSinceEpoch,
          ));
      final device = (await c.refreshPairedDevices()).single;
      await c.updatePairedDeviceAddress(device, host: ' 192.168.1.20 ', port: 47653);
      final updated = (await c.refreshPairedDevices()).single;
      expect(updated.lastKnownIp, '192.168.1.20');
      expect(updated.lastKnownPort, 47653);
      await c.removePairedDevice('device-tablet-2');
      expect(await c.refreshPairedDevices(), isEmpty);
    });
  });

  group('joinVaultFromPairing', () {
    test('refuses to join a foreign vault on a device that already has one', () async {
      final root = _tmpRoot();
      final c = await _unlockedController(root);
      addTearDown(() async {
        await _disposeController(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final beforeId = c.vault.vaultId;
      final link = PairingLink(
        host: '127.0.0.1',
        port: 1,
        code: '123456',
        publicKeyB64: 'k',
        vaultId: 'some-other-vault',
        serverName: 'Компьютер',
      );
      final key = await c.joinVaultFromPairing(link: link, masterPassword: _password);
      expect(key, isNull);
      expect(c.errorMessage, contains('другое хранилище'));
      // Existing vault untouched and still usable.
      expect(c.vault.vaultId, beforeId);
      expect(c.stage, VaultStage.unlocked);
      expect(c.busy, isFalse);
    });

    test('joins via JSON QR payload, stores host device, pulls documents on first sync', () async {
      // TestWidgetsFlutterBinding installs a mock HttpClient that answers every
      // request with 400; lift it for this loopback-only end-to-end test.
      HttpOverrides.global = _RealHttpOverrides();
      addTearDown(() => HttpOverrides.global = _RealHttpOverrides());
      // Host side: a server bound on loopback with its own repo/vault id.
      final serverT = await openTestRepo(name: 'ctrl_join_server', deviceId: 'device-host-0001');
      addTearDown(serverT.dispose);
      final crypto = DefaultCryptoService();
      final vaultId = 'vault-join-1';
      final server = SyncServer(
        repo: serverT.repo,
        deviceName: 'Компьютер-хост',
        vaultId: vaultId,
        vaultKcv: crypto.computeKcv(serverT.dek),
        syncKey: crypto.hkdf(serverT.dek, 'sync'),
        schemaVersion: 2,
        port: 0,
      );
      await server.start();
      addTearDown(server.stop);
      final hostDoc = await serverT.repo.createDocument(DocumentDraft(
        title: 'Загранпаспорт (с хоста)',
        ownerName: 'Иванов',
        dueDate: DateTime(2027, 3, 1),
      ));
      final session = await server.createPairing(hostOverride: '127.0.0.1');
      final link = PairingLink.tryParse(session.payloadJson);
      expect(link, isNotNull);

      // Client side: empty device joins through the controller.
      final root = _tmpRoot();
      final c = newTestController(root);
      await c.init();
      addTearDown(() async {
        await _disposeController(c);
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      expect(c.stage, VaultStage.onboarding);

      final recoveryKey = await c.joinVaultFromPairing(link: link!, masterPassword: _password);
      expect(c.errorMessage, isNull);
      expect(recoveryKey, isNotNull);
      expect(recoveryKey!.split(' ').length, 24);
      c.acknowledgeRecoveryKey();
      expect(c.stage, VaultStage.unlocked);
      expect(c.vault.vaultId, vaultId);
      expect(c.vault.dek, serverT.dek);

      // Host device remembered for future syncs.
      final devices = await c.refreshPairedDevices();
      expect(devices.map((d) => d.deviceId), ['device-host-0001']);
      expect(devices.single.lastKnownIp, '127.0.0.1');
      expect(devices.single.lastKnownPort, server.actualPort);
      expect(devices.single.isRevoked, 0);

      // First sync pulled the host's document into the joined vault.
      final pulled = await c.repo.loadView(hostDoc.id);
      expect(pulled, isNotNull);
      expect(pulled!.title, 'Загранпаспорт (с хоста)');
      expect(c.views.map((v) => v.id), contains(hostDoc.id));

      // Wrong token/payload of a now-consumed session is refused cleanly.
      final root2 = _tmpRoot();
      final c2 = newTestController(root2);
      await c2.init();
      addTearDown(() async {
        await _disposeController(c2);
        try {
          root2.deleteSync(recursive: true);
        } catch (_) {}
      });
      final second = await c2.joinVaultFromPairing(link: link, masterPassword: _password);
      expect(second, isNull);
      expect(c2.errorMessage, isNotNull);
      expect(c2.stage, VaultStage.onboarding);
      expect(c2.vault.hasVault, isFalse, reason: 'half-created vault rolled back');
    }, timeout: const Timeout(Duration(seconds: 90)));
  });
}

/// Real `dart:io` networking (the test binding's mock answers every request
/// with HTTP 400).
class _RealHttpOverrides extends HttpOverrides {}

Future<int> _localOriginCount(AppController c) async {
  final rows = await c.db!.customSelect(
    'SELECT COUNT(*) AS n FROM sync_changelog WHERE origin_device_id = ?',
    variables: [d.Variable(c.repo.deviceId)],
  ).getSingle();
  return (rows.data['n'] as num).toInt();
}

Future<String> _maxLocalHlc(AppController c) async {
  final rows = await c.db!.customSelect(
    'SELECT MAX(hlc_ts) AS m FROM sync_changelog WHERE origin_device_id = ?',
    variables: [d.Variable(c.repo.deviceId)],
  ).getSingle();
  return (rows.data['m'] ?? '').toString();
}
