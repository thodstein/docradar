import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' as d;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:uuid/uuid.dart';

import '../core/calendar/workday_calculator.dart';
import '../core/crypto/blob_store.dart';
import '../core/crypto/crypto_service.dart';
import '../core/crypto/vault_manager.dart';
import '../core/database/app_database.dart';
import '../core/ocr/ocr_field_parser.dart';
import '../core/pdf/bundle_models.dart';
import '../core/sync/hlc_clock.dart';
import '../core/sync/sync_auth.dart';
import '../core/sync/sync_merge_engine.dart';
import '../core/templates/template_defaults.dart';
import '../core/utils/dr_date.dart';
import '../core/utils/safe_log.dart';
import '../data/document_repository.dart';
import '../data/models.dart';
import '../features/registry/import_wizard.dart';
import '../services/backup_service.dart';
import '../services/desktop_service.dart';
import '../services/export_service.dart';
import '../services/notification_service.dart';
import '../services/ocr_service.dart';
import '../services/pdf_render_service.dart';
import '../services/report_service.dart';
import '../features/reports/xlsx_exporter.dart' show ReportDocumentRow;
import '../services/sync/sync_client.dart';
import '../services/sync/sync_server.dart';
import 'secure_key_store.dart';
import 'settings.dart';

enum VaultStage { loading, onboarding, locked, unlocked }

class ImportItemResult {
  ImportItemResult({
    required this.filename,
    required this.status,
    required this.message,
    this.documentId,
    this.existingDocumentId,
    this.ocrStatus,
    this.qualityScore,
    this.suggestions,
  });

  final String filename;
  final String status; // imported | duplicate | failed
  final String message;
  final String? documentId;
  final String? existingDocumentId;
  final String? ocrStatus;
  final int? qualityScore;
  final OcrSuggestions? suggestions;
}

class OcrJobOutcome {
  const OcrJobOutcome({required this.outcome, required this.suggestions});
  final OcrOutcome outcome;
  final OcrSuggestions? suggestions;
}

/// Central application controller: vault lifecycle, repository, settings,
/// OCR/import pipeline, exports, sync and backups. UI listens via [Listenable].
class AppController extends ChangeNotifier {
  AppController({
    this.rootDirOverride,
    CryptoService? crypto,
    SecureKeyStore? secureStore,
    this.kdfParams,
    this.useLocalAuth = true,
  }) {
    cryptoService = crypto ?? DefaultCryptoService();
    this.secureStore = secureStore ?? FlutterSecureKeyStore();
  }

  final Directory? rootDirOverride;
  final KdfParams? kdfParams;
  final bool useLocalAuth;
  late final CryptoService cryptoService;
  late final SecureKeyStore secureStore;

  VaultStage stage = VaultStage.loading;
  bool busy = false;
  String busyLabel = '';
  double progress = 0;
  String? errorMessage;
  bool cancelRequested = false;

  late AppSettings settings;
  late Directory appDir;
  late File settingsFile;
  late Directory vaultDir;
  late WorkdayCalculator calendar;
  List<CardTemplate> templates = const [];
  late VaultManager vault;
  late DeviceIdentity device;
  late OcrService ocr;
  late BackupService backupService;
  bool ocrEngineAvailable = false;
  bool biometricsAvailable = false;
  bool biometricsEnabled = false;

  AppDatabase? db;
  BlobStore? blobs;
  VaultRepository? _repo;
  HlcClock? _clock;

  VaultRepository get repo {
    final r = _repo;
    if (r == null) throw StateError('Хранилище заблокировано.');
    return r;
  }

  bool get isUnlocked => stage == VaultStage.unlocked && _repo != null;

  List<DocumentView> views = const [];
  List<Workspace> workspaces = const [];
  List<Dossier> dossiers = const [];
  List<Attachment> _allAttachments = const [];
  List<Tag> _allTags = const [];
  List<Tag> tags = const [];
  NotificationPlan? notificationPlan;
  int notificationsScheduled = 0;
  DateTime? lastRefreshAt;

  // Sync state
  SyncServer? syncServer;
  PairingSession? pairingSession;
  bool liveConnected = false;
  SyncLiveConnection? _live;
  Timer? _liveReconnect;
  SyncProgress? syncProgress;
  bool syncing = false;
  bool _syncingLive = false;

  // Import state
  bool importing = false;

  Timer? _refreshDebounce;
  bool _initialized = false;
  StreamSubscription<dynamic>? _linkSub;

  // ---------------------------------------------------------------------------
  // Initialization
  // ---------------------------------------------------------------------------

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final base = rootDirOverride ?? await getApplicationSupportDirectory();
      appDir = Directory(p.join(base.path, 'DocRadar'));
      appDir.createSync(recursive: true);
      settingsFile = File(p.join(appDir.path, 'settings.json'));
      settings = AppSettings.load(settingsFile);
      vaultDir = Directory(p.join(appDir.path, 'vault'));
      calendar = await _loadCalendar();
      templates = await DefaultTemplates.load();
      vault = VaultManager(
        crypto: cryptoService,
        vaultDir: vaultDir,
        secureStore: secureStore,
        kdfParams: kdfParams,
      );
      device = _loadOrCreateDevice();
      ocr = OcrService(
        tempDirProvider: () async => vaultDir,
        tessDataDirProvider: () async => appDir,
      );
      backupService = BackupService(crypto: cryptoService);
      try {
        ocrEngineAvailable = await ocr.imageEngineAvailable;
      } catch (_) {
        ocrEngineAvailable = false;
      }
      biometricsAvailable = await _canUseBiometrics();
      biometricsEnabled = await vault.biometricsEnabled;
      stage = vault.hasVault ? VaultStage.locked : VaultStage.onboarding;
    } catch (e, st) {
      SafeLog.error('App init failed', error: e, stackTrace: st, name: 'app');
      errorMessage = 'Не удалось инициализировать приложение: ${_friendlyError(e)}';
      stage = VaultStage.onboarding;
    }
    _setupSharing();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Incoming share intents ("Отправить в DocRadar" on Android)
  // ---------------------------------------------------------------------------

  List<String> _pendingSharedPaths = [];

  Directory get _sharedTmpDir => Directory(p.join(appDir.path, 'shared_tmp'));

  void _scrubSharedTmp() {
    try {
      final dir = _sharedTmpDir;
      if (dir.existsSync()) {
        for (final e in dir.listSync()) {
          try {
            e.deleteSync(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  void _setupSharing() {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      _scrubSharedTmp();
      ReceiveSharingIntent.instance.getInitialMedia().then((items) {
        _handleSharedItems(items);
      }).catchError((_) {});
      _linkSub?.cancel();
      _linkSub = ReceiveSharingIntent.instance.getMediaStream().listen(_handleSharedItems, onError: (_) {});
    } catch (e) {
      SafeLog.warn('Share intent init failed: ${e.runtimeType}', name: 'share');
    }
  }

  Future<void> _handleSharedItems(List<SharedMediaFile> items) async {
    if (items.isEmpty) return;
    var needInbox = false;
    for (final item in items) {
      final value = item.path.trim();
      if (value.isEmpty) continue;
      if (item.type == SharedMediaType.text || item.type == SharedMediaType.url) {
        if (parseDeepLink(value) != null) handleDeepLink(value);
        continue;
      }
      final source = File(value);
      if (!source.existsSync()) continue;
      try {
        final dir = _sharedTmpDir;
        dir.createSync(recursive: true);
        final safe = p.basename(value).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
        final copy = File(p.join(dir.path, '${DateTime.now().microsecondsSinceEpoch}_$safe'));
        await source.copy(copy.path);
        _pendingSharedPaths = [..._pendingSharedPaths, copy.path];
        needInbox = true;
      } catch (_) {}
    }
    try {
      await ReceiveSharingIntent.instance.reset();
    } catch (_) {}
    if (needInbox) {
      if (isUnlocked) await _importSharedPending();
      // Let the shell navigate to the Inbox after it is built.
      _pendingDeepLink = 'docradar://inbox';
      notifyListeners();
    }
  }

  Future<void> _importSharedPending() async {
    if (!isUnlocked || _pendingSharedPaths.isEmpty || busy || importing) return;
    final paths = _pendingSharedPaths;
    _pendingSharedPaths = [];
    final files = <File>[];
    for (final path in paths) {
      final f = File(path);
      if (f.existsSync()) files.add(f);
    }
    try {
      if (files.isNotEmpty) await importFiles(files, toInbox: true);
    } finally {
      for (final f in files) {
        try {
          if (f.existsSync()) await f.delete();
        } catch (_) {}
      }
    }
  }

  Future<WorkdayCalculator> _loadCalendar() async {
    try {
      final raw = await rootBundle.loadString('assets/calendars/ru_workdays_2025_2028.json');
      return WorkdayCalculator.fromJsonString(raw);
    } catch (_) {
      try {
        final raw = await rootBundle.loadString('assets/calendars/ru_workdays_2025_2028.json'.replaceFirst('legacy/', ''));
        return WorkdayCalculator.fromJsonString(raw);
      } catch (_) {
        return WorkdayCalculator.empty();
      }
    }
  }

  DeviceIdentity _loadOrCreateDevice() {
    final file = File(p.join(vaultDir.path, 'device.json'));
    try {
      if (file.existsSync()) {
        final map = jsonDecode(file.readAsStringSync()) as Map;
        final id = (map['device_id'] ?? '').toString();
        if (id.isNotEmpty) return DeviceIdentity.fromJson(map.cast<String, dynamic>());
      }
    } catch (_) {}
    final platform = kIsWeb ? 'web' : Platform.operatingSystem;
    final name = switch (platform) {
      'windows' => 'Компьютер Windows',
      'android' => 'Android-устройство',
      'linux' => 'Компьютер Linux',
      _ => 'Устройство',
    };
    final id = const Uuid().v4();
    final identity = DeviceIdentity(id: id, name: name, platform: platform);
    try {
      vaultDir.createSync(recursive: true);
      file.writeAsStringSync(jsonEncode(identity.toJson()));
    } catch (_) {}
    return identity;
  }

  /// Renames this device (persisted in device.json, used in sync and UI).
  Future<void> renameDevice(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    device = DeviceIdentity(id: device.id, name: trimmed, platform: device.platform);
    try {
      final file = File(p.join(vaultDir.path, 'device.json'));
      await file.writeAsString(jsonEncode(device.toJson()), flush: true);
    } catch (_) {}
    notifyListeners();
  }

  Future<bool> _canUseBiometrics() async {
    if (!useLocalAuth) return false;
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    try {
      final auth = LocalAuthentication();
      final supported = await auth.isDeviceSupported();
      final canCheck = await auth.canCheckBiometrics;
      final available = await auth.getAvailableBiometrics();
      return supported && canCheck && available.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _promptBiometrics(String reason) async {
    try {
      final auth = LocalAuthentication();
      return await auth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Busy/error helpers
  // ---------------------------------------------------------------------------

  void _setBusy(bool value, [String label = '']) {
    busy = value;
    busyLabel = label;
    if (!value) progress = 0;
    notifyListeners();
  }

  void clearError() {
    errorMessage = null;
  }

  String _friendlyError(Object e) {
    if (e is CryptoException) return e.message;
    if (e is BlobIntegrityException) return e.message;
    if (e is BackupException) return e.message;
    if (e is SyncServerException) return e.message;
    if (e is SyncClientException) return e.message;
    if (e is BundleExportException) return e.message;
    if (e is FormatException) return e.message;
    if (e is StateError) return e.message;
    return e.toString().replaceFirst('Exception: ', '');
  }

  // ---------------------------------------------------------------------------
  // Vault lifecycle
  // ---------------------------------------------------------------------------

  /// Recovery key that must be shown once right after vault creation or
  /// pairing. Cleared when the user confirms they saved it.
  String? onboardingRecoveryKey;

  void acknowledgeRecoveryKey() {
    onboardingRecoveryKey = null;
    notifyListeners();
  }

  Future<String?> createVault(String password) async {
    if (busy) return null;
    errorMessage = null;
    _setBusy(true, 'Создание защищённого хранилища');
    try {
      final result = await vault.createVault(password);
      onboardingRecoveryKey = result.recoveryKey;
      await _openVault();
      return result.recoveryKey;
    } catch (e) {
      errorMessage = _friendlyError(e);
      return null;
    } finally {
      _setBusy(false);
    }
  }

  Future<bool> unlock(String password) async {
    if (busy) return false;
    errorMessage = null;
    _setBusy(true, 'Расшифровка хранилища');
    try {
      await vault.unlockWithPassword(password);
      await _openVault();
      return true;
    } catch (e) {
      errorMessage = _friendlyError(e);
      return false;
    } finally {
      _setBusy(false);
    }
  }

  Future<bool> unlockWithRecoveryKey(String recoveryKey) async {
    if (busy) return false;
    errorMessage = null;
    _setBusy(true, 'Проверка ключа восстановления');
    try {
      await vault.unlockWithRecoveryKey(recoveryKey);
      await _openVault();
      return true;
    } catch (e) {
      errorMessage = _friendlyError(e);
      return false;
    } finally {
      _setBusy(false);
    }
  }

  Future<bool> unlockWithBiometrics() async {
    if (busy || !biometricsEnabled) return false;
    errorMessage = null;
    if (biometricsAvailable && !await _promptBiometrics('Подтвердите личность, чтобы открыть DocRadar')) {
      errorMessage = 'Биометрическая проверка не пройдена.';
      notifyListeners();
      return false;
    }
    _setBusy(true, 'Открытие хранилища');
    try {
      final ok = await vault.unlockWithBiometrics();
      if (!ok) {
        errorMessage = 'Биометрический ключ устарел. Введите мастер-пароль.';
        return false;
      }
      await _openVault();
      return true;
    } catch (e) {
      errorMessage = _friendlyError(e);
      return false;
    } finally {
      _setBusy(false);
    }
  }

  Future<bool> resetPasswordWithRecoveryKey(String recoveryKey, String newPassword) async {
    if (busy) return false;
    errorMessage = null;
    _setBusy(true, 'Сброс мастер-пароля');
    try {
      await vault.resetMasterPasswordWithRecoveryKey(recoveryKey, newPassword);
      return true;
    } catch (e) {
      errorMessage = _friendlyError(e);
      return false;
    } finally {
      _setBusy(false);
    }
  }

  Future<String?> changeMasterPassword(String current, String next) async {
    errorMessage = null;
    _setBusy(true, 'Смена мастер-пароля');
    try {
      await vault.changeMasterPassword(next, currentPassword: current);
      if (biometricsEnabled) await vault.enableBiometrics();
      return null;
    } catch (e) {
      return _friendlyError(e);
    } finally {
      _setBusy(false);
    }
  }

  Future<String?> regenerateRecoveryKey() async {
    errorMessage = null;
    _setBusy(true, 'Генерация нового ключа восстановления');
    try {
      return await vault.regenerateRecoveryKey();
    } catch (e) {
      errorMessage = _friendlyError(e);
      return null;
    } finally {
      _setBusy(false);
    }
  }

  Future<String?> enableBiometrics() async {
    if (!biometricsAvailable) return 'Биометрия недоступна на этом устройстве.';
    final ok = await _promptBiometrics('Подтвердите личность, чтобы включить быстрый вход');
    if (!ok) return 'Биометрическая проверка не пройдена.';
    try {
      await vault.enableBiometrics();
      biometricsEnabled = true;
      notifyListeners();
      return null;
    } catch (e) {
      return _friendlyError(e);
    }
  }

  Future<void> disableBiometrics() async {
    await vault.disableBiometrics();
    biometricsEnabled = false;
    notifyListeners();
  }

  Future<void> _openVault() async {
    final database = AppDatabase.openEncrypted(vault.dbFile, vault.dbKey);
    final blobStore = BlobStore(
      blobsDir: vault.blobsDir,
      tempDir: Directory(p.join(vaultDir.path, 'tmp')),
      crypto: cryptoService,
    );
    final clock = HlcClock(deviceId: device.id);
    final repository = VaultRepository(
      db: database,
      blobs: blobStore,
      crypto: cryptoService,
      dek: vault.dek,
      clock: clock,
      deviceId: device.id,
      calendar: calendar,
    );
    await database.customSelect('SELECT 1').get();
    await repository.ensureDefaultWorkspaces();
    await blobStore.cleanupTemp();
    db = database;
    blobs = blobStore;
    _clock = clock;
    _repo = repository;
    repository.addListener(_onRepoChanged);

    stage = VaultStage.unlocked;
    await refresh(notify: false);
    await _afterUnlock();
    SafeLog.info('Vault unlocked', name: 'vault');
    notifyListeners();
  }

  Future<void> _afterUnlock() async {
    NotificationService.instance.attachStateDir(appDir);
    await refreshNotifications();
    unawaited(NotificationService.instance.registerBackgroundRefresh());
    unawaited(DesktopService.instance.setPreventClose(settings.trayEnabled && settings.minimizeToTray));
    unawaited(DesktopService.instance.registerPanicHotkey(settings.panicHotkeyEnabled));
    // Import files shared into the app while it was locked.
    if (_pendingSharedPaths.isNotEmpty) {
      unawaited(_importSharedPending());
    }
    // Auto-sync with the paired host on mobile when configured.
    if (!kIsWeb && Platform.isAndroid) {
      unawaited(_autoSyncOnUnlock());
    }
  }

  Future<void> _autoSyncOnUnlock() async {
    try {
      final devices = await pairedDevices();
      final host = devices.where((d) => d.isRevoked == 0 && d.lastKnownIp != null && (d.lastKnownIp ?? '').isNotEmpty).toList();
      if (host.isEmpty) return;
      await syncWithDevice(host.first, silent: true);
    } catch (_) {}
  }

  Future<void> _closeVault({bool wipeTemp = true}) async {
    _refreshDebounce?.cancel();
    _pendingSharedPaths = [];
    _scrubSharedTmp();
    await (_live?.close());
    _live = null;
    _liveReconnect?.cancel();
    _liveReconnect = null;
    await syncServer?.stop();
    syncServer = null;
    pairingSession = null;
    liveConnected = false;
    final repository = _repo;
    if (repository != null) {
      repository.removeListener(_onRepoChanged);
    }
    _repo = null;
    views = const [];
    workspaces = const [];
    dossiers = const [];
    tags = const [];
    _allAttachments = const [];
    _allTags = const [];
    notificationPlan = null;
    try {
      await db?.close();
    } catch (_) {}
    db = null;
    blobs = null;
    onboardingRecoveryKey = null;
    if (wipeTemp) {
      await DatabaseKillSwitch.scrubVaultTemp(vaultDir);
    }
  }

  /// Normal lock: wipes keys, closes the DB, cleans temp files and cancels
  /// scheduled notifications (their bodies contain document titles).
  Future<void> lock() async {
    await _closeVault();
    await NotificationService.instance.cancelAll();
    vault.lock();
    stage = VaultStage.locked;
    errorMessage = null;
    notifyListeners();
  }

  /// Panic Lock: immediately wipes keys, closes DB and network listeners,
  /// removes temp files, cancels notifications and hides the window.
  Future<void> panicLock() async {
    await _closeVault();
    try {
      await NotificationService.instance.cancelAll();
    } catch (_) {}
    try {
      await DatabaseKillSwitch.scrubVaultTemp(vaultDir);
    } catch (_) {}
    vault.lock();
    stage = VaultStage.locked;
    errorMessage = null;
    notifyListeners();
    await DesktopService.instance.panicHide();
  }

  Future<void> retryInit() async {
    _initialized = false;
    stage = VaultStage.loading;
    notifyListeners();
    await init();
  }

  // ---------------------------------------------------------------------------
  // Refresh
  // ---------------------------------------------------------------------------

  void _onRepoChanged() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 120), () {
      unawaited(refresh());
    });
  }

  Future<void> refresh({bool notify = true}) async {
    final repository = _repo;
    if (repository == null) return;
    try {
      final results = await Future.wait([
        repository.loadAllViews(),
        repository.workspaces(),
        repository.allDossiers(),
        repository.allTags(),
        repository.db.select(repository.db.attachments).get(),
      ]);
      views = results[0] as List<DocumentView>;
      workspaces = (results[1] as List<Workspace>).where((w) => w.isDeleted == 0).toList();
      dossiers = (results[2] as List<Dossier>).where((d) => d.isDeleted == 0).toList();
      _allTags = (results[3] as List<Tag>).where((t) => t.isDeleted == 0).toList();
      tags = _allTags;
      _allAttachments = (results[4] as List<Attachment>).where((a) => a.isDeleted == 0).toList();
      lastRefreshAt = DateTime.now();
      if (notify) notifyListeners();
    } catch (e) {
      SafeLog.warn('Refresh failed: ${e.runtimeType}', name: 'app');
    }
  }

  DocumentView? viewById(String id) {
    for (final v in views) {
      if (v.id == id) return v;
    }
    return null;
  }

  List<DocumentView> get inboxViews => views.where((v) => v.isInbox && v.doc.isDeleted == 0).toList();
  List<DocumentView> get trashedViews => views.where((v) => v.doc.isDeleted != 0).toList();
  List<DocumentView> get activeViews => views.where((v) => v.doc.isDeleted == 0 && !v.isInbox).toList();

  List<Attachment> attachmentsFor(String docId) =>
      _allAttachments.where((a) => a.documentId == docId && a.isDeleted == 0).toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  List<Tag> get allTags => _allTags;

  Attachment? attachmentBySha(String sha) {
    for (final a in _allAttachments) {
      if (a.sha256Hash == sha && a.isDeleted == 0) return a;
    }
    return null;
  }

  Future<List<Attachment>> attachmentsBySha(String sha) async {
    final repository = _repo;
    if (repository == null) return const [];
    final list = await (repository.db.select(repository.db.attachments)
          ..where((t) => t.sha256Hash.equals(sha) & t.isDeleted.equals(0)))
        .get();
    return list;
  }

  List<DocumentView> search(String query, {int limit = 12}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final tokens = q.split(RegExp(r'\s+'));
    final out = <DocumentView>[];
    for (final v in views) {
      if (v.doc.isDeleted != 0) continue;
      final hay = '${v.title} ${v.doc.docNumber ?? ''} ${v.doc.ownerName ?? ''} ${v.doc.issuer ?? ''} ${v.tagsLine}'.toLowerCase();
      if (tokens.every(hay.contains)) out.add(v);
      if (out.length >= limit) break;
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------------

  Future<void> updateSettings(void Function(AppSettings s) mutate, {bool reschedule = false}) async {
    mutate(settings);
    await settings.save(settingsFile);
    notifyListeners();
    if (reschedule) {
      await refreshNotifications();
    }
  }

  Future<void> applyDesktopSettings() async {
    final desktop = DesktopService.instance;
    if (!desktop.isDesktop) return;
    await desktop.setTrayEnabled(settings.trayEnabled);
    await desktop.setPreventClose(settings.trayEnabled && settings.minimizeToTray);
    await desktop.registerPanicHotkey(settings.panicHotkeyEnabled);
    if (desktop.autostartSupported) {
      await desktop.setAutostart(settings.autostart);
    }
  }

  Future<void> unlockAdmin() async {
    await applyDesktopSettings();
  }

  // ---------------------------------------------------------------------------
  // Notifications
  // ---------------------------------------------------------------------------

  Future<void> refreshNotifications() async {
    if (!isUnlocked) return;
    final plan = NotificationService.buildPlan(
      views,
      now: DateTime.now(),
      reminderDaysBefore: settings.reminderDaysBefore,
      digestEnabled: settings.dailyDigestEnabled,
      digestHour: settings.digestHour,
      digestMinute: settings.digestMinute,
    );
    notificationPlan = plan;
    try {
      await NotificationService.instance.updateHomeWidget(plan);
    } catch (_) {}
    if (!settings.notificationsEnabled) {
      await NotificationService.instance.cancelAll();
      notificationsScheduled = 0;
      return;
    }
    notificationsScheduled = await NotificationService.instance.applyPlan(plan);
    await NotificationService.instance.maybeShowUrgent(plan);
  }

  Future<void> sendTestNotification() async {
    await NotificationService.instance.requestPermissions();
    await NotificationService.instance.showTest();
  }

  // ---------------------------------------------------------------------------
  // Import & OCR
  // ---------------------------------------------------------------------------

  static String titleFromFilename(String filename) {
    var base = p.basenameWithoutExtension(filename).replaceAll(RegExp(r'[_]+'), ' ').trim();
    base = base.replaceAll(RegExp(r'\s+'), ' ');
    if (base.isEmpty) return 'Документ из входящих';
    if (base.length > 90) base = base.substring(0, 90);
    return base[0].toUpperCase() + base.substring(1);
  }

  /// Imports files into the Inbox (or directly into the registry). Each file is
  /// stored as an encrypted attachment, hashed for duplicate detection and,
  /// when possible, OCR'd to pre-fill card fields.
  Future<List<ImportItemResult>> importFiles(
    List<File> files, {
    bool toInbox = true,
    String? workspaceId,
  }) async {
    if (!isUnlocked || files.isEmpty) return const [];
    importing = true;
    cancelRequested = false;
    final results = <ImportItemResult>[];
    _setBusy(true, 'Обработка файлов: 0 из ${files.length}');
    try {
      for (var i = 0; i < files.length; i++) {
        if (cancelRequested) {
          results.add(ImportItemResult(filename: p.basename(files[i].path), status: 'failed', message: 'Импорт отменён.'));
          continue;
        }
        final file = files[i];
        final name = p.basename(file.path);
        busyLabel = 'Обработка файлов: ${i + 1} из ${files.length} · $name';
        progress = i / files.length;
        notifyListeners();
        try {
          final item = await _importSingle(file, toInbox: toInbox, workspaceId: workspaceId, baseProgress: i / files.length, span: 1 / files.length);
          results.add(item);
        } catch (e) {
          SafeLog.warn('Import failed: ${e.runtimeType}', name: 'import');
          results.add(ImportItemResult(filename: name, status: 'failed', message: _friendlyError(e)));
        }
      }
      await refresh();
      return results;
    } finally {
      importing = false;
      _setBusy(false);
    }
  }

  Future<ImportItemResult> _importSingle(
    File file, {
    required bool toInbox,
    String? workspaceId,
    required double baseProgress,
    required double span,
  }) async {
    final name = p.basename(file.path);
    final mime = VaultRepository.guessMimeType(name);
    final sha = await VaultRepository.hashFile(file);
    final existing = await attachmentsBySha(sha);
    final repository = repo;
    if (existing.isNotEmpty) {
      final dup = existing.first;
      final dupView = viewById(dup.documentId);
      final title = dupView?.title ?? 'другом документе';
      return ImportItemResult(
        filename: name,
        status: 'duplicate',
        message: 'Точный дубликат уже есть в документе «$title».',
        existingDocumentId: dup.documentId,
      );
    }
    final title = titleFromFilename(name);
    final created = await repository.createDocument(
      DocumentDraft(
        workspaceId: workspaceId,
        docType: 'standard',
        title: title,
        isInbox: toInbox,
      ),
      isInbox: toInbox,
    );
    final res = await repository.addAttachmentFile(created.id, file, filename: name, mimeType: mime, role: 'primary');
    if (res.isDuplicate && res.duplicateAttachment != null) {
      await repository.purgeDocument(created.id);
      return ImportItemResult(
        filename: name,
        status: 'duplicate',
        message: 'Точный дубликат уже есть в документе «${res.duplicateView?.title ?? 'реестре'}».',
        existingDocumentId: res.duplicateAttachment!.documentId,
      );
    }
    final att = res.attachment ?? (await repository.loadView(created.id))?.attachments.firstOrNull;
    if (att == null) {
      return ImportItemResult(filename: name, status: 'imported', message: 'Файл добавлен.', documentId: created.id);
    }
    progress = baseProgress + span * 0.25;
    notifyListeners();

    OcrOutcome? outcome;
    OcrSuggestions? suggestions;
    try {
      outcome = await ocr.recognizeFile(
        file,
        filename: name,
        mimeType: mime,
        onProgress: (pr) {
          progress = baseProgress + span * (0.25 + 0.7 * pr.fraction);
          busyLabel = '${pr.stage} · $name';
          notifyListeners();
        },
      );
      final pageCount = outcome.pageCount > 0 ? outcome.pageCount : (PdfRenderService.isImageMime(mime, name) ? 1 : await PdfRenderService.pdfPageCount(await file.readAsBytes()));
      await repository.updateAttachmentOcr(
        att.id,
        ocrText: outcome.text,
        qualityScore: outcome.qualityScore,
        status: outcome.dbStatus,
        pageCount: pageCount > 0 ? pageCount : 1,
      );
      if (outcome.text.trim().isNotEmpty) {
        suggestions = OcrFieldParser(calendar: calendar).parse(outcome.text, today: repository.today);
        await _applySuggestions(created.id, suggestions, fallbackTitle: title, onlyIfInbox: toInbox);
      }
    } catch (e) {
      SafeLog.warn('OCR during import failed: ${e.runtimeType}', name: 'import');
      try {
        await repository.updateAttachmentOcr(att.id, ocrText: '', qualityScore: 0, status: 'failed');
      } catch (_) {}
    }
    final msg = switch (outcome?.status) {
      OcrStatus.done => outcome!.usedTextLayer ? 'Текст извлечён из PDF · качество ${outcome.qualityScore}%' : 'Распознано офлайн · качество ${outcome.qualityScore}%',
      OcrStatus.lowQuality => 'Низкое качество скана: проверьте поля вручную (${outcome!.qualityScore}%).',
      OcrStatus.empty => 'Текст не обнаружен — заполните поля вручную.',
      OcrStatus.engineUnavailable => outcome?.engineMessage ?? 'Движок OCR недоступен на этом устройстве.',
      OcrStatus.failed => outcome?.engineMessage ?? 'Не удалось распознать файл.',
      null => 'Файл сохранён в зашифрованном виде.',
    };
    return ImportItemResult(
      filename: name,
      status: 'imported',
      message: msg,
      documentId: created.id,
      ocrStatus: outcome?.dbStatus,
      qualityScore: outcome?.qualityScore,
      suggestions: suggestions,
    );
  }

  Future<void> _applySuggestions(
    String docId,
    OcrSuggestions s, {
    required String fallbackTitle,
    bool onlyIfInbox = false,
  }) async {
    final repository = repo;
    final current = await repository.loadView(docId);
    if (current == null) return;
    if (onlyIfInbox && !current.isInbox) return;
    final existing = current.doc;
    String pick(String? suggested, String? old) => (old ?? '').trim().isNotEmpty ? old! : (suggested ?? '');
    final docType = (existing.docType == 'standard' && s.suggestedDocType != null) ? s.suggestedDocType! : existing.docType;
    final due = msToDate(existing.dueDate) ?? s.dueDate;
    final issue = msToDate(existing.issueDate) ?? s.issueDate;
    final changes = DocumentsCompanion(
      title: d.Value((s.title ?? '').trim().isNotEmpty && existing.title == fallbackTitle ? s.title!.trim() : existing.title),
      docNumber: d.Value(_emptyToNull(pick(s.docNumber, existing.docNumber))),
      issuer: d.Value(_emptyToNull(pick(s.issuer, existing.issuer))),
      ownerName: d.Value(_emptyToNull(pick(s.ownerName, existing.ownerName))),
      category: d.Value(_emptyToNull(pick(s.suggestedCategory, existing.category))),
      docType: d.Value(docType),
      issueDate: d.Value(issue == null ? null : dateToMs(issue)),
      dueDate: d.Value(due == null ? null : dateToMs(due)),
      deadlineMode: d.Value(existing.deadlineMode == 'calendar' && s.deadlineMode == 'workdays' ? 'workdays' : existing.deadlineMode),
      workdaysCount: d.Value(existing.workdaysCount ?? s.workdaysCount),
      customFieldsJson: d.Value(_mergeCustomFields(existing.customFieldsJson, {
        if (s.inn != null) 'inn': s.inn,
        if (s.ogrn != null) 'ogrn': s.ogrn,
        if (s.vin != null) 'vin': s.vin,
        if (s.vehiclePlate != null) 'vehicle_plate': s.vehiclePlate,
        if (s.passportSeriesNumber != null) 'passport': s.passportSeriesNumber,
        if (s.suggestedTemplateId != null) 'template_id': s.suggestedTemplateId,
      })),
    );
    final hasChanges = (changes.title.present && changes.title.value != existing.title) ||
        (s.docNumber != null && (existing.docNumber ?? '').isEmpty) ||
        (s.issuer != null && (existing.issuer ?? '').isEmpty) ||
        (s.ownerName != null && (existing.ownerName ?? '').isEmpty) ||
        (s.suggestedCategory != null && (existing.category ?? '').isEmpty) ||
        docType != existing.docType ||
        (issue != null && existing.issueDate == null) ||
        (due != null && existing.dueDate == null);
    if (hasChanges) {
      await repository.patchDocument(docId, changes, auditEvent: 'ocr_applied');
    }
  }

  static String _mergeCustomFields(String raw, Map<String, Object?> extra) {
    Map<String, dynamic> map = {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) map = decoded.cast<String, dynamic>();
    } catch (_) {}
    extra.forEach((k, v) {
      if (v != null && v.toString().isNotEmpty) map.putIfAbsent(k, () => v);
    });
    return jsonEncode(map);
  }

  /// Re-runs OCR for a stored attachment (decrypting it into the isolated temp
  /// folder and always deleting the temp file afterwards).
  Future<OcrJobOutcome?> runOcrForAttachment(String attachmentId) async {
    if (!isUnlocked) return null;
    final repository = repo;
    final att = _allAttachments.where((a) => a.id == attachmentId).firstOrNull;
    if (att == null) return null;
    File? tmp;
    try {
      tmp = await repository.blobs.decryptToTemp(att.blobUuid, repository.dek, filename: att.originalFilename, expectedSha256: att.sha256Hash);
      final outcome = await ocr.recognizeFile(tmp, filename: att.originalFilename, mimeType: att.mimeType);
      final pageCount = outcome.pageCount > 0 ? outcome.pageCount : att.pageCount;
      await repository.updateAttachmentOcr(
        att.id,
        ocrText: outcome.text,
        qualityScore: outcome.qualityScore,
        status: outcome.dbStatus,
        pageCount: pageCount,
      );
      OcrSuggestions? suggestions;
      if (outcome.text.trim().isNotEmpty) {
        suggestions = OcrFieldParser(calendar: calendar).parse(outcome.text, today: repository.today);
      }
      return OcrJobOutcome(outcome: outcome, suggestions: suggestions);
    } catch (e) {
      SafeLog.warn('OCR rerun failed: ${e.runtimeType}', name: 'ocr');
      errorMessage = _friendlyError(e);
      return null;
    } finally {
      if (tmp != null) {
        try {
          repository.blobs.deleteTempFile(tmp);
        } catch (_) {}
      }
    }
  }

  Future<String> ocrTextForAttachment(Attachment att) async {
    try {
      return (await repo.readOcrText(att)) ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Applies OCR-derived field suggestions to an existing card (only empty
  /// fields are filled; existing user data is never overwritten).
  Future<void> applyOcrSuggestions(String docId, OcrSuggestions s) async {
    if (!isUnlocked) return;
    await _applySuggestions(docId, s, fallbackTitle: '');
    await refresh();
  }

  /// Adds files as attachments to an existing document, running duplicate
  /// detection and OCR for each file.
  Future<List<ImportItemResult>> addAttachmentsToDocument(String docId, List<File> files, {String role = 'primary'}) async {
    if (!isUnlocked || files.isEmpty) return const [];
    final repository = repo;
    final results = <ImportItemResult>[];
    importing = true;
    cancelRequested = false;
    _setBusy(true, 'Добавление файлов: 0 из ${files.length}');
    try {
      final currentTitle = (await repository.loadView(docId))?.title ?? '';
      for (var i = 0; i < files.length; i++) {
        final file = files[i];
        final name = p.basename(file.path);
        busyLabel = 'Добавление файлов: ${i + 1} из ${files.length} · $name';
        progress = i / files.length;
        notifyListeners();
        try {
          final mime = VaultRepository.guessMimeType(name);
          final sha = await VaultRepository.hashFile(file);
          final existing = await attachmentsBySha(sha);
          if (existing.isNotEmpty) {
            final dup = existing.first;
            results.add(ImportItemResult(
              filename: name,
              status: 'duplicate',
              message: 'Точный дубликат уже есть в документе «${viewById(dup.documentId)?.title ?? currentTitle}».',
              existingDocumentId: dup.documentId,
            ));
            continue;
          }
          final res = await repository.addAttachmentFile(docId, file, filename: name, mimeType: mime, role: role);
          if (res.isDuplicate && res.duplicateAttachment != null) {
            results.add(ImportItemResult(
              filename: name,
              status: 'duplicate',
              message: 'Точный дубликат уже есть в документе «${res.duplicateView?.title ?? currentTitle}».',
              existingDocumentId: res.duplicateAttachment!.documentId,
            ));
            continue;
          }
          final att = res.attachment;
          OcrOutcome? outcome;
          OcrSuggestions? suggestions;
          if (att != null) {
            try {
              final job = await runOcrForAttachment(att.id);
              outcome = job?.outcome;
              suggestions = job?.suggestions;
              if (suggestions != null) await _applySuggestions(docId, suggestions, fallbackTitle: '');
            } catch (_) {}
          }
          results.add(ImportItemResult(
            filename: name,
            status: 'imported',
            message: outcome == null
                ? 'Файл добавлен в зашифрованном виде.'
                : (outcome.status == OcrStatus.done
                    ? 'Распознано · качество ${outcome.qualityScore}%'
                    : (outcome.engineMessage ?? 'Файл добавлен. Текст не распознан.')),
            documentId: docId,
            ocrStatus: outcome?.dbStatus,
            qualityScore: outcome?.qualityScore,
            suggestions: suggestions,
          ));
        } catch (e) {
          SafeLog.warn('Add attachment failed: ${e.runtimeType}', name: 'import');
          results.add(ImportItemResult(filename: name, status: 'failed', message: _friendlyError(e)));
        }
      }
      await refresh();
      return results;
    } finally {
      importing = false;
      _setBusy(false);
    }
  }

  static String? _emptyToNull(String? v) {
    final t = v?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  // ---------------------------------------------------------------------------
  // Import wizard (XLSX / CSV into the registry)
  // ---------------------------------------------------------------------------

  ImportPreview previewImportTable(ImportTable table, Map<String, String> mapping) => ImportWizardParser.buildPreview(table, mapping);

  Future<int> applyImportPreview(ImportPreview preview, {String? workspaceId}) async {
    final repository = repo;
    var created = 0;
    final wm = await repository.workspaces();
    final defaultWs = workspaceId ?? await repository.defaultWorkspaceId();
    for (final row in preview.rows) {
      if (row.errors.isNotEmpty) continue;
      final data = row.data;
      final docType = (data['doc_type'] ?? '').trim().isEmpty ? 'standard' : data['doc_type']!.trim();
      final title = (data['title'] ?? '').trim();
      if (title.isEmpty) continue;
      final ws = data['workspace'];
      String? wsId = defaultWs;
      if (ws != null && ws.trim().isNotEmpty) {
        final match = wm.where((w) => w.name.toLowerCase() == ws.trim().toLowerCase() || w.id == ws.trim());
        if (match.isNotEmpty) wsId = match.first.id;
      }
      final draft = DocumentDraft(
        workspaceId: wsId,
        docType: docType,
        title: title,
        docNumber: data['doc_number'] ?? '',
        externalNumber: data['external_number'] ?? '',
        issuer: data['issuer'] ?? '',
        ownerName: data['owner_name'] ?? '',
        category: data['category'] ?? '',
        issueDate: row.issueDate,
        dueDate: row.dueDate,
        physicalLocation: data['physical_location'] ?? '',
        notes: data['notes'] ?? '',
        estimatedCost: double.tryParse((data['estimated_cost'] ?? '').replaceAll(',', '.').replaceAll(' ', '')),
        tags: (data['tags'] ?? '').split(RegExp(r'[,;]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
      );
      await repository.createDocument(draft);
      created++;
    }
    await refresh();
    return created;
  }

  // ---------------------------------------------------------------------------
  // Exports: bundle, reports, labels
  // ---------------------------------------------------------------------------

  ExportService? get exportService => _repo == null ? null : ExportService(repo: repo);

  Future<BuiltBundle> buildBundle(
    List<DocumentView> docs,
    BundlePdfOptions options, {
    int? overrideDpi,
    void Function(BundleBuildProgress)? onProgress,
  }) async {
    if (exportService == null) throw const BundleExportException('Хранилище заблокировано.');
    return exportService!.buildBundle(docs, options: options, onProgress: onProgress, overrideDpi: overrideDpi);
  }

  Future<Uint8List> buildQrLabelPdf({
    required String uri,
    required String title,
    String subtitle = '',
    DateTime? deadline,
    String storageLocation = '',
    int copies = 4,
  }) async {
    if (exportService == null) throw const BundleExportException('Хранилище заблокировано.');
    return exportService!.buildQrLabel(uri: uri, title: title, subtitle: subtitle, deadline: deadline, storageLocation: storageLocation, copies: copies);
  }

  List<ReportDocumentRow> reportRows({bool activeOnly = false, bool includeDone = true}) =>
      ReportService.rowsFromViews(views.where((v) => !v.isInbox).toList(), activeOnly: activeOnly, includeDone: includeDone);

  Future<Uint8List> buildReportPdf(List<ReportDocumentRow> rows, {String title = 'Реестр документов DocRadar', String subtitle = ''}) =>
      const ReportService().buildPdf(rows, title: title, subtitle: subtitle);

  Uint8List buildReportXlsx(List<ReportDocumentRow> rows) => const ReportService().buildXlsx(rows);

  String buildReportIcs(List<ReportDocumentRow> rows, {int reminderDaysBefore = 3}) =>
      const ReportService().buildIcs(rows, reminderDaysBefore: reminderDaysBefore);

  Uint8List buildTasksCsv() => const ReportService().buildTasksCsv(views.where((v) => !v.isInbox).toList());

  // ---------------------------------------------------------------------------
  // Sync
  // ---------------------------------------------------------------------------

  Future<List<PairedDevice>> pairedDevices() async {
    final repository = _repo;
    if (repository == null) return const [];
    final list = await repository.db.select(repository.db.pairedDevices).get();
    return list..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  Future<String?> startSyncServer() async {
    if (!isUnlocked) return 'Хранилище заблокировано.';
    if (syncServer?.isRunning == true) return null;
    errorMessage = null;
    try {
      final server = SyncServer(
        repo: repo,
        deviceName: device.name,
        vaultId: vault.vaultId,
        vaultKcv: vault.kcv,
        syncKey: vault.syncKey,
        schemaVersion: 1,
        port: settings.syncPort,
        onChanged: () => _onRepoChanged(),
        onPairingCompleted: (_) {
          notifyListeners();
        },
      );
      await server.start();
      syncServer = server;
      notifyListeners();
      return null;
    } catch (e) {
      errorMessage = _friendlyError(e);
      notifyListeners();
      return errorMessage;
    }
  }

  Future<void> stopSyncServer() async {
    await syncServer?.stop();
    syncServer = null;
    pairingSession = null;
    notifyListeners();
  }

  Future<PairingSession?> createPairing() async {
    if (syncServer == null) {
      final err = await startSyncServer();
      if (err != null) return null;
    }
    try {
      pairingSession = await syncServer!.createPairing();
      notifyListeners();
      return pairingSession;
    } catch (e) {
      errorMessage = _friendlyError(e);
      notifyListeners();
      return null;
    }
  }

  Future<List<PairedDevice>> refreshPairedDevices() async {
    final list = await pairedDevices();
    notifyListeners();
    return list;
  }

  Future<void> revokeDevice(String deviceId, bool revoked) async {
    await repo.db.customStatement('UPDATE paired_devices SET is_revoked = ? WHERE device_id = ?', [revoked ? 0 : 1, deviceId]);
    SafeLog.info(revoked ? 'Paired device re-enabled' : 'Paired device revoked', name: 'sync');
    notifyListeners();
  }

  Future<void> removePairedDevice(String deviceId) async {
    await syncServer?.removeDevice(deviceId);
    await repo.db.customStatement('DELETE FROM paired_devices WHERE device_id = ?', [deviceId]);
    notifyListeners();
  }

  Future<void> updatePairedDeviceAddress(PairedDevice device, {String? host, int? port}) async {
    await (repo.db.update(repo.db.pairedDevices)..where((t) => t.deviceId.equals(device.deviceId))).write(PairedDevicesCompanion(
      lastKnownIp: host == null ? const d.Value.absent() : d.Value(host.trim()),
      lastKnownPort: port == null ? const d.Value.absent() : d.Value(port),
    ));
    notifyListeners();
  }

  SyncClient _syncClient() => SyncClient(
        repo: repo,
        syncKey: vault.syncKey,
        deviceName: device.name,
        vaultId: vault.vaultId,
        vaultKcv: vault.kcv,
      );

  Future<SyncRunResult?> syncWithDevice(PairedDevice device, {bool silent = false}) async {
    if (!isUnlocked || syncing) return null;
    final wasSyncingLive = _syncingLive;
    if (!silent) {
      syncing = true;
      syncProgress = const SyncProgress(0.02, 'Подготовка синхронизации');
      notifyListeners();
    } else {
      syncing = true;
      _syncingLive = true;
    }
    try {
      final result = await _syncClient().syncWith(
        device,
        onProgress: (pr) {
          if (!silent) {
            syncProgress = pr;
            notifyListeners();
          }
        },
      );
      SafeLog.info('Sync finished: pushed=${result.pushedEntries} pulled=${result.pulledEntries}', name: 'sync');
      await refresh();
      notifyListeners();
      return result;
    } catch (e) {
      errorMessage = _friendlyError(e);
      SafeLog.warn('Sync failed: ${_friendlyError(e)}', name: 'sync');
      if (!silent) {
        syncProgress = null;
      }
      notifyListeners();
      return null;
    } finally {
      syncing = false;
      _syncingLive = wasSyncingLive && silent;
      if (!silent) syncProgress = null;
      notifyListeners();
    }
  }

  Future<int> pendingChangelogCount() async {
    final repository = _repo;
    if (repository == null) return 0;
    final rows = await repository.db.customSelect('SELECT COUNT(*) AS c FROM sync_changelog').getSingle();
    return (rows.data['c'] as num?)?.toInt() ?? 0;
  }

  Future<List<SyncConflictRow>> recentConflicts({int limit = 50}) async {
    final repository = _repo;
    if (repository == null) return const [];
    final rows = await repository.db.customSelect('SELECT * FROM sync_conflicts ORDER BY created_at DESC LIMIT ?', variables: [d.Variable(limit)]).get();
    return rows.map((r) {
      final m = r.data;
      Object? localValue;
      Object? remoteValue;
      try {
        localValue = jsonDecode((m['local_value_json'] ?? 'null').toString());
      } catch (_) {}
      try {
        remoteValue = jsonDecode((m['remote_value_json'] ?? 'null').toString());
      } catch (_) {}
      return SyncConflictRow(
        id: (m['id'] ?? '').toString(),
        entityType: (m['entity_type'] ?? '').toString(),
        entityId: (m['entity_id'] ?? '').toString(),
        fieldName: (m['field_name'] ?? '').toString(),
        localValue: localValue,
        remoteValue: remoteValue,
        remoteDeviceName: (m['remote_device_name'] ?? '').toString(),
        isResolved: ((m['resolved'] as num?)?.toInt() ?? 0) == 1,
        createdAt: (m['created_at'] as num?)?.toInt() ?? 0,
      );
    }).toList();
  }

  static const _conflictTables = <String, ({String table, List<String> pk})>{
    'workspace': (table: 'workspaces', pk: ['id']),
    'document': (table: 'documents', pk: ['id']),
    'action_item': (table: 'action_items', pk: ['id']),
    'attachment': (table: 'attachments', pk: ['id']),
    'tag': (table: 'tags', pk: ['id']),
    'document_tag': (table: 'document_tags', pk: ['document_id', 'tag_id']),
    'link': (table: 'document_links', pk: ['id']),
    'dossier': (table: 'dossiers', pk: ['id']),
    'dossier_req': (table: 'dossier_requirements', pk: ['id']),
    'audit': (table: 'audit_entries', pk: ['id']),
    'preset': (table: 'saved_presets', pk: ['id']),
  };

  /// Resolves a conflict by keeping either the local value or re-applying the
  /// remote value with a fresh HLC so it wins the next merge deterministically.
  Future<void> resolveConflict(SyncConflictRow conflict, {required bool useRemote}) async {
    final repository = repo;
    if (useRemote) {
      final spec = _conflictTables[conflict.entityType];
      if (spec != null && conflict.fieldName != '*') {
        try {
          final pkValues = spec.pk.length == 1 ? [conflict.entityId] : conflict.entityId.split('|');
          final where = spec.pk.map((c) => '$c = ?').join(' AND ');
          final rows = await repository.db.customSelect('SELECT * FROM ${spec.table} WHERE $where LIMIT 1', variables: [for (final v in pkValues) d.Variable(v)]).get();
          if (rows.isNotEmpty) {
            final local = Map<String, dynamic>.from(rows.first.data);
            final tick = _clock!.tick();
            final field = conflict.fieldName;
            final payload = <String, dynamic>{...local};
            if (local.containsKey(field)) payload[field] = conflict.remoteValue;
            Map<String, dynamic> fieldHlcs = {};
            try {
              final raw = local['field_hlcs_json'];
              if (raw is String && raw.isNotEmpty) fieldHlcs = (jsonDecode(raw) as Map).cast<String, dynamic>();
            } catch (_) {}
            if (local.containsKey('field_hlcs_json')) {
              fieldHlcs[field] = tick;
              payload['field_hlcs_json'] = jsonEncode(fieldHlcs);
            }
            payload['hlc_updated_at'] = tick;
            final entry = ChangelogEntry(
              hlcTs: tick,
              entityType: conflict.entityType,
              entityId: conflict.entityId,
              operation: 'upsert',
              payload: payload,
              originDeviceId: device.id,
            );
            await repository.db.transaction(() => SyncMergeEngine().applyEntries(repository.db, [entry], localDeviceId: device.id, remoteDeviceName: conflict.remoteDeviceName, clock: _clock));
          }
        } catch (e) {
          SafeLog.warn('Conflict resolution failed: ${e.runtimeType}', name: 'sync');
        }
      } else if (conflict.remoteValue is Map) {
        final payload = (conflict.remoteValue as Map).cast<String, dynamic>();
        final tick = _clock!.tick();
        final entry = ChangelogEntry(
          hlcTs: tick,
          entityType: conflict.entityType,
          entityId: conflict.entityId,
          operation: 'upsert',
          payload: {...payload, 'hlc_updated_at': tick},
          originDeviceId: device.id,
        );
        await repository.db.transaction(() => SyncMergeEngine().applyEntries(repository.db, [entry], localDeviceId: device.id, remoteDeviceName: conflict.remoteDeviceName, clock: _clock));
      }
    }
    await repository.db.customStatement('UPDATE sync_conflicts SET resolved = 1 WHERE id = ?', [conflict.id]);
    try {
      await repository.db.rebuildFts();
    } catch (_) {}
    await refresh();
  }

  Future<void> connectLiveSync() async {
    if (!isUnlocked) return;
    final devices = await pairedDevices();
    final active = devices.where((d) => d.isRevoked == 0 && (d.lastKnownIp ?? '').isNotEmpty && (d.lastKnownPort ?? 0) > 0).toList();
    await _live?.close();
    _liveReconnect?.cancel();
    _live = null;
    liveConnected = false;
    if (active.isEmpty) {
      notifyListeners();
      return;
    }
    final target = active.first;
    final conn = SyncLiveConnection();
    _live = conn;
    await conn.connect(
      host: target.lastKnownIp!,
      port: target.lastKnownPort!,
      deviceId: device.id,
      syncKey: vault.syncKey,
      onChanged: () async {
        if (!isUnlocked || _syncingLive || syncing) return;
        _syncingLive = true;
        try {
          await syncWithDevice(target, silent: true);
        } finally {
          _syncingLive = false;
        }
      },
      onState: (connected) {
        liveConnected = connected;
        notifyListeners();
      },
    );
    notifyListeners();
  }

  Future<void> disconnectLiveSync() async {
    _liveReconnect?.cancel();
    _liveReconnect = null;
    await _live?.close();
    _live = null;
    liveConnected = false;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Join a vault via pairing QR (second device)
  // ---------------------------------------------------------------------------

  Future<String?> joinVaultFromPairing({required PairingLink link, required String masterPassword}) async {
    if (busy) return null;
    errorMessage = null;
    _setBusy(true, 'Сопряжение с компьютером');
    try {
      final joined = await PairingClient.join(
        link: link,
        deviceId: device.id,
        deviceName: device.name,
        platform: device.platform,
      );
      final result = await vault.createVaultFromDek(masterPassword, joined.dek, vaultId: joined.vaultId);
      onboardingRecoveryKey = result.recoveryKey;
      await _openVault();
      SafeLog.info('Joined vault via pairing', name: 'sync');
      // Pair back to the host so the server accepts signed requests from us.
      final fingerprint = SyncAuth.sha256Hex(joined.dek);
      final existing = await (repo.db.select(repo.db.pairedDevices)..where((t) => t.deviceId.equals(joined.serverDeviceId))).getSingleOrNull();
      await repo.db.into(repo.db.pairedDevices).insertOnConflictUpdate(PairedDevicesCompanion.insert(
            deviceId: joined.serverDeviceId,
            deviceName: joined.serverDeviceName,
            platform: joined.serverPlatform,
            certFingerprintSha256: fingerprint,
            lastKnownIp: d.Value(joined.host),
            lastKnownPort: d.Value(joined.port),
            lastPulledHlc: d.Value(existing?.lastPulledHlc ?? ''),
            lastPushedHlc: d.Value(existing?.lastPushedHlc ?? ''),
            lastSyncAt: d.Value(existing?.lastSyncAt ?? 0),
            isRevoked: const d.Value(0),
            createdAt: existing?.createdAt ?? DateTime.now().millisecondsSinceEpoch,
          ));
      // Force first sync to pull everything.
      final deviceRow = await (repo.db.select(repo.db.pairedDevices)..where((t) => t.deviceId.equals(joined.serverDeviceId))).getSingle();
      await syncWithDevice(deviceRow, silent: true);
      await refresh();
      notifyListeners();
      return result.recoveryKey;
    } catch (e) {
      errorMessage = _friendlyError(e);
      // Roll back a half-created vault so the user can retry cleanly.
      try {
        if (stage != VaultStage.unlocked && vault.hasVault) {
          vault.metaFile.deleteSync();
        }
      } catch (_) {}
      return null;
    } finally {
      _setBusy(false);
    }
  }

  // ---------------------------------------------------------------------------
  // Backups
  // ---------------------------------------------------------------------------

  Future<File?> createBackup({bool uploadWebDav = false}) async {
    if (!isUnlocked || busy) return null;
    errorMessage = null;
    _setBusy(true, 'Создание резервной копии');
    File? created;
    try {
      final repository = repo;
      try {
        await repository.db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
      } catch (_) {}
      created = await backupService.createBackup(
        vaultDir: vaultDir,
        dek: vault.dek,
        vaultId: vault.vaultId,
        dbFileName: p.basename(vault.dbFile.path),
        onStage: (s) {
          busyLabel = s;
          notifyListeners();
        },
      );
      await updateSettings((s) => s.lastBackupAt = DateTime.now().millisecondsSinceEpoch);
      if (uploadWebDav) {
        final pwd = await secureStore.read('docradar.webdav.password');
        if (settings.webdavUrl.isEmpty || pwd == null) {
          errorMessage = 'Локальная копия создана, но WebDAV не настроен (укажите сервер и пароль в разделе «Резервные копии»).';
        } else {
          await backupService.uploadWebDav(
            backup: created,
            url: settings.webdavUrl,
            user: settings.webdavUser,
            password: pwd,
            folder: settings.webdavFolder,
            retention: settings.webdavRetention,
            onStage: (s) {
              busyLabel = s;
              notifyListeners();
            },
          );
        }
      }
      return created;
    } catch (e) {
      errorMessage = _friendlyError(e);
      return created;
    } finally {
      _setBusy(false);
    }
  }

  Future<void> saveWebDavPassword(String password) => secureStore.write('docradar.webdav.password', password);
  Future<String?> readWebDavPassword() => secureStore.read('docradar.webdav.password');

  /// Restores a backup into the (locked) vault. Returns a message on error.
  Future<String?> restoreBackup(File backup, String password) async {
    if (busy) return 'Дождитесь завершения текущей операции.';
    errorMessage = null;
    _setBusy(true, 'Восстановление из резервной копии');
    try {
      final dek = await backupService.unlockBackup(backup, password);
      // Ensure everything is closed before touching vaultDir.
      if (isUnlocked) {
        await _closeVault();
        vault.lock();
        stage = VaultStage.locked;
      }
      await backupService.restoreBackup(
        backup: backup,
        dek: dek,
        vaultDir: vaultDir,
        onStage: (s) {
          busyLabel = s;
          notifyListeners();
        },
      );
      dek.fillRange(0, dek.length, 0);
      // Rebind the vault manager to the replaced directory.
      vault = VaultManager(crypto: cryptoService, vaultDir: vaultDir, secureStore: secureStore, kdfParams: kdfParams);
      device = _loadOrCreateDevice();
      await vault.unlockWithPassword(password);
      await _openVault();
      return null;
    } catch (e) {
      errorMessage = _friendlyError(e);
      return errorMessage;
    } finally {
      _setBusy(false);
    }
  }

  Future<void> deleteLocalBackup(String name) async {
    await backupService.deleteLocalBackup(vaultDir, name);
    notifyListeners();
  }

  Future<void> pickBackupIntoVault(File source) async {
    await backupService.keepLocalCopy(source, vaultDir);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Deep links (docradar://doc/<id>, docradar://dossier/<id>)
  // ---------------------------------------------------------------------------

  String docUri(String docId) => 'docradar://doc/$docId';

  ({String entity, String id})? parseDeepLink(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != 'docradar') return null;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length >= 2 && (segments[0] == 'doc' || segments[0] == 'dossier')) {
      return (entity: segments[0], id: segments[1]);
    }
    return null;
  }

  String? _pendingDeepLink;
  String? consumePendingDeepLink() {
    final v = _pendingDeepLink;
    _pendingDeepLink = null;
    return v;
  }

  void handleDeepLink(String? raw) {
    if (raw == null || raw.isEmpty) return;
    _pendingDeepLink = raw;
    notifyListeners();
  }

  @override
  void dispose() {
    _refreshDebounce?.cancel();
    _liveReconnect?.cancel();
    _linkSub?.cancel();
    super.dispose();
  }
}

/// Extra wiping helpers used by Panic Lock.
class DatabaseKillSwitch {
  static Future<void> scrubVaultTemp(Directory vaultDir) async {
    final tmp = Directory(p.join(vaultDir.path, 'tmp'));
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        if (tmp.existsSync()) {
          for (final entity in tmp.listSync()) {
            try {
              entity.deleteSync(recursive: true);
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
  }
}

/// View model for a sync conflict shown in the UI.
class SyncConflictRow {
  const SyncConflictRow({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.fieldName,
    required this.localValue,
    required this.remoteValue,
    required this.remoteDeviceName,
    required this.isResolved,
    required this.createdAt,
  });

  final String id;
  final String entityType;
  final String entityId;
  final String fieldName;
  final Object? localValue;
  final Object? remoteValue;
  final String remoteDeviceName;
  final bool isResolved;
  final int createdAt;

  String get entityTitleRu => switch (entityType) {
        'document' => 'Документ',
        'workspace' => 'Рабочее пространство',
        'action_item' => 'Пункт предписания',
        'attachment' => 'Вложение',
        'tag' => 'Тег',
        'document_tag' => 'Тег документа',
        'link' => 'Связь документов',
        'dossier' => 'Досье',
        'dossier_req' => 'Требование досье',
        'audit' => 'Запись аудита',
        'preset' => 'Пресет',
        _ => entityType,
      };

  String get fieldTitleRu => switch (fieldName) {
        '*' => 'строка целиком',
        'is_deleted' => 'удаление',
        'title' => 'название',
        'due_date' => 'срок',
        'issue_date' => 'дата выдачи',
        'owner_name' => 'владелец',
        'status_override' => 'статус',
        'physical_location' => 'место хранения',
        _ => fieldName,
      };

  static String displayValue(Object? v) {
    if (v == null) return '—';
    if (v is Map) {
      final keys = ['title', 'name', 'description', 'text'];
      for (final k in keys) {
        if (v[k] != null) return v[k].toString();
      }
      return '${v.length} полей';
    }
    final s = v.toString();
    return s.length > 140 ? '${s.substring(0, 140)}…' : s;
  }
}
