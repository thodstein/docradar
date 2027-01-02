import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show Hmac, Pbkdf2, SecretKey;
import 'package:drift/drift.dart' as d;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:uuid/uuid.dart';

import '../core/ai/ai_document_workflows.dart';
import '../core/ai/ai_orchestrator.dart';
import '../core/ai/ai_privacy_gate.dart';
import '../core/app_version.dart';
import '../core/archive/asn_service.dart';
import '../core/archive/auto_router/ai_document_router.dart';
import '../core/omnicore/omnicore_sdk.dart';
import '../core/power/power_models.dart';
import '../core/power/power_scheduler_service.dart';
import '../core/search/fuzzy_bm25_index.dart';
import '../core/telegram/tg_bridge_models.dart';
import '../core/telegram/tg_bridge_service.dart';
import '../core/archive/auto_router/auto_router_engine.dart';
import '../core/archive/auto_router/semantic_clustering_engine.dart';
import '../features/archive/domain/folder_set.dart';
import '../features/dossiers/domain/inspection_checklist.dart';
import '../services/destruction_act_service.dart';
import '../core/webauth/totp_service.dart';
import '../ui/widgets/duplicate_resolution_dialog.dart';
import '../core/archive/bulk_import_service.dart';
import '../core/archive/incremental_backup_service.dart';
import '../core/archive/thumbnail_generator.dart';
import '../core/archive/on_demand/blob_cache_manager.dart';
import '../core/archive/on_demand/endpoint_resolver.dart';
import '../core/archive/on_demand/pc_status_monitor.dart';
import '../core/archive/on_demand/wake_on_lan.dart';
import '../core/calendar/financial_calendar.dart';
import '../core/calendar/traffic_light_evaluator.dart';
import '../core/calendar/workday_calculator.dart';
import '../core/crypto/blob_store.dart';
import '../core/crypto/crypto_service.dart';
import '../core/crypto/vault_manager.dart';
import '../core/documents/cover_letter_generator.dart';
import '../core/documents/requisites_formatter.dart';
import '../core/import/eml_parser.dart';
import '../core/platform/app_paths_resolver.dart';
import '../core/security/biometric_auth_service.dart';
import '../core/security/telegram_notifier.dart';
import '../core/tunnel/cloudflared_downloader.dart';
import '../core/tunnel/tunnel_manager.dart';
import '../core/tunnel/tunnel_state.dart';
import '../core/web_server/web_access_server.dart';
import '../core/web_server/web_auth_middleware.dart' show WebAuthService;
import '../core/database/app_database.dart';
import '../core/ocr/ocr_field_parser.dart';
import '../core/ocr/ocr_quality.dart';
import '../core/pdf/bundle_models.dart';
import '../core/pdf/qr_label_builder.dart';
import '../core/sync/hlc_clock.dart';
import '../core/sync/sync_auth.dart';
import '../core/sync/sync_merge_engine.dart';
import '../core/sync/sync_tls.dart';
import '../core/templates/template_defaults.dart';
import '../core/utils/clipboard_guard.dart';
import '../core/utils/dr_date.dart';
import '../core/utils/platform_links.dart';
import '../core/utils/safe_log.dart';
import '../core/utils/secure_screen.dart';
import '../data/document_repository.dart';
import '../data/models.dart';
import '../features/archive/data/archive_repository.dart';
import '../features/archive/data/starter_pack_service.dart';
import '../features/archive/data/routing_repository.dart';
import '../features/archive/domain/bulk_import_state.dart';
import '../features/archive/domain/routing_decision.dart';
import '../features/registry/import_wizard.dart';
import '../services/backup_service.dart';
import '../services/desktop_service.dart';
import '../services/export_service.dart';
import '../services/notification_service.dart';
import '../services/ocr_service.dart';
import '../services/pdf_render_service.dart';
import '../services/recovery_key_service.dart';
import '../services/report_service.dart';
import '../features/reports/xlsx_exporter.dart' show ReportDocumentRow;
import '../services/sync/sync_client.dart';
import '../services/sync/sync_discovery.dart';
import '../services/sync/sync_folder_transport.dart';
import '../services/sync/sync_log.dart';
import '../services/sync/sync_remote_store.dart';
import '../services/sync/sync_server.dart';
import '../services/backup_service.dart' show BackupVerifyResult;
import '../services/release_service.dart';
import '../services/update_service.dart';
import '../services/vault_health_service.dart';
import '../services/watch_folder_service.dart';
import 'secure_key_store.dart';
import 'settings.dart';
import 'web_vault_backend.dart';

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

/// Honest summary of an offline OCR queue pass.
class OcrQueueSummary {
  const OcrQueueSummary({
    this.processed = 0,
    this.recognized = 0,
    this.lowQuality = 0,
    this.empty = 0,
    this.failed = 0,
    this.unavailable = 0,
    this.cancelled = 0,
    this.remaining = 0,
  });

  final int processed;
  final int recognized;
  final int lowQuality;
  final int empty;
  final int failed;
  final int unavailable;
  final int cancelled;
  final int remaining;

  bool get isCancelled => cancelled > 0;

  String get messageRu {
    if (processed == 0 && remaining == 0 && cancelled == 0) {
      return 'Ожидающих распознавания вложений нет.';
    }
    if (processed == 0 && cancelled > 0) {
      return 'Распознавание отменено. Осталось в очереди: $remaining.';
    }
    final parts = <String>['Обработано: $processed'];
    if (recognized > 0) parts.add('распознано: $recognized');
    if (lowQuality > 0) parts.add('низкое качество: $lowQuality');
    if (empty > 0) parts.add('без текста: $empty');
    if (failed > 0) parts.add('ошибок: $failed');
    if (unavailable > 0) parts.add('движок недоступен: $unavailable');
    if (cancelled > 0) parts.add('отменено');
    if (remaining > 0) parts.add('осталось: $remaining');
    return parts.join(' · ');
  }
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
    UpdateService? updateService,
    this.pathsResolver,
    BiometricAuthService? biometricAuth,
    TelegramNotifier? telegramNotifier,
  }) : _updateService = updateService,
       _biometricAuth = biometricAuth,
       telegramNotifier = telegramNotifier ?? TelegramNotifier() {
    cryptoService = crypto ?? DefaultCryptoService();
    this.secureStore = secureStore ?? FlutterSecureKeyStore();
  }

  final Directory? rootDirOverride;
  final KdfParams? kdfParams;
  final bool useLocalAuth;
  final AppPathsResolver? pathsResolver;
  BiometricAuthService? _biometricAuth;
  final TelegramNotifier telegramNotifier;
  late final CryptoService cryptoService;
  late SecureKeyStore secureStore;

  bool get isPortable => pathsResolver?.portable ?? AppPathsResolver.isPortable;

  BiometricAuthService? get _biometrics {
    if (!useLocalAuth) return null;
    return _biometricAuth ??= BiometricAuthService();
  }

  RecoveryKeyService get recoveryKeyService =>
      RecoveryKeyService(vault: vault, crypto: cryptoService);

  TelegramNotifier get telegram => telegramNotifier;

  VaultStage stage = VaultStage.loading;
  bool busy = false;
  String busyLabel = '';
  double progress = 0;
  String? errorMessage;
  bool cancelRequested = false;
  final Set<String> ocrRunningIds = {};
  final Map<String, double> ocrProgressByAttachment = {};
  String? activeOcrAttachmentId;
  OcrQueueSummary? lastOcrSummary;
  Future<void> _settingsWriteQueue = Future<void>.value();
  int _settingsWritesPending = 0;

  /// Whether serialized `settings.json` writes are still in flight (used by
  /// tests and diagnostics; the writes themselves are already serialized).
  bool get settingsWritesPending => _settingsWritesPending > 0;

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
  late SyncLogStore syncLog;
  bool ocrEngineAvailable = false;
  bool biometricsAvailable = false;
  bool biometricsEnabled = false;
  bool hasQuickStartKey = false;
  bool _legacyBiometricBinding = false;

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
  Set<String> pinnedDocIds = const {};
  Map<String, int> reminderSnoozes = const {};
  List<Attachment> _allAttachments = const [];
  List<Tag> _allTags = const [];
  List<Tag> tags = const [];
  List<ArchiveFolder> archiveFolders = const [];
  List<SmartFolder> smartFolders = const [];
  List<RoutingRuleSpec> routingRules = const [];
  List<FolderSet> folderSets = const [];
  List<InspectionChecklist> customChecklists = const [];
  List<InspectionChecklist> get allChecklists => [
    ...InspectionChecklist.builtIn,
    ...customChecklists,
  ];
  ResolvedEndpoint pcEndpoint = const ResolvedEndpoint(
    transport: EndpointTransport.offline,
  );
  bool pcChecking = false;
  final Set<String> bundleTrayIds = {};
  String? lastRoutingBatchId;
  ArchiveRepository? _archiveRepo;
  RoutingRepository? _routingRepo;
  AutoRouterEngine? _autoRouterEngine;
  BlobCacheManager? _blobCacheManager;
  PcStatusMonitor? _pcMonitor;
  final OmniCoreClient omniCore = OmniCoreClient();
  PowerSchedulerService? _powerService;
  Timer? _powerTickTimer;
  Timer? _powerScheduleTimer;
  DateTime? _powerLastCheckUtc;
  final Map<String, DateTime> _powerLastStartUtc = {};
  PowerTickDecision? lastPowerDecision;
  TgBridgeService? _tgBridge;
  AiPrivacyGate? _aiPrivacyGate;
  AiOrchestrator? _aiOrchestrator;
  AiDocumentWorkflows? _aiWorkflows;
  OmniCoreStatus get omniCoreStatus => omniCore.status;
  PowerWindowState get powerWindow =>
      _powerService?.window ?? const PowerWindowState(active: false);
  int _onDemandPriorityDepth = 0;
  bool get onDemandTransferActive => _onDemandPriorityDepth > 0;
  bool _disposed = false;
  int _vaultSession = 0;
  Future<void>? _bulkPostActions;

  /// Exposed for tests: background OCR/routing queue started by
  /// [importFolderToArchive] so tests can await its completion deterministically.
  @visibleForTesting
  Future<void>? get pendingBulkPostActions => _bulkPostActions;

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  IncrementalBackupService incrementalBackup = IncrementalBackupService();

  ArchiveRepository get archiveRepo {
    final r = _archiveRepo;
    if (r == null) throw StateError('Хранилище заблокировано.');
    return r;
  }

  RoutingRepository get routingRepo {
    final r = _routingRepo;
    if (r == null) throw StateError('Хранилище заблокировано.');
    return r;
  }

  AutoRouterEngine get autoRouter {
    final r = _autoRouterEngine;
    if (r == null) throw StateError('Хранилище заблокировано.');
    return r;
  }

  BlobCacheManager get blobCacheManager {
    final r = _blobCacheManager;
    if (r == null) throw StateError('Хранилище заблокировано.');
    return r;
  }

  NotificationPlan? notificationPlan;
  int notificationsScheduled = 0;
  DateTime? lastRefreshAt;

  // Sync state
  SyncServer? syncServer;
  PairingSession? pairingSession;
  final SyncDiscoveryService _syncDiscovery = SyncDiscoveryService();
  bool liveConnected = false;
  SyncLiveConnection? _live;
  Timer? _liveReconnect;
  SyncProgress? syncProgress;
  bool syncing = false;
  bool _syncingLive = false;

  // Inspection / kiosk mode (E4.1).
  bool _inspectionMode = false;
  Set<String> _inspectionDocIds = const {};
  String _inspectionTitle = '';
  bool get inspectionMode => _inspectionMode;
  Set<String> get inspectionDocIds => _inspectionDocIds;
  String get inspectionTitle => _inspectionTitle;
  List<DocumentView> get inspectionViews => [
    for (final v in views)
      if (_inspectionDocIds.contains(v.id) && v.doc.isDeleted == 0) v,
  ];

  // Embedded Web access + TunnelManager (W2/W3).
  WebAccessServer? webAccessServer;
  TunnelManager? tunnelManager;
  WebAuthService? _webAuth;
  StreamSubscription<TunnelState>? _tunnelSub;
  Timer? _webSupervisorTimer;
  bool _webSupervisorBusy = false;
  bool _webAccessDesired = false;
  TunnelMode? _webDesiredMode;
  String? _webDesiredToken;
  String? _webDesiredDomain;
  bool webAccessBusy = false;
  int _webStartGen = 0;
  int get _webSessionIdleLimitMinutes => settings.webIdleTimeoutMinutes;
  String? webAccessMessage;
  final CloudflaredDownloader cloudflaredDownloader = CloudflaredDownloader();
  bool get webAccessServerRunning => webAccessServer?.isRunning ?? false;
  bool get webAccessKeepAlive => _webAccessDesired;
  bool get webAccessActive =>
      webAccessServerRunning ||
      _webAccessDesired ||
      webAccessBusy ||
      tunnelState.status != TunnelStatus.offline;
  String? get webAccessLocalUrl =>
      webAccessServer?.isRunning == true ? webAccessServer!.localUrl : null;
  TunnelState get tunnelState =>
      tunnelManager?.state ?? const TunnelState(status: TunnelStatus.offline);
  String? get webAccessPublicUrl => tunnelState.publicUrl;

  /// Whether the current session may open [docId] (always true outside
  /// Inspection mode).
  bool canViewDocument(String docId) =>
      !_inspectionMode || _inspectionDocIds.contains(docId);

  // Import state
  bool importing = false;

  /// Workspaces with `is_private = 1` that were unlocked in this session.
  /// Kept in memory only; cleared on lock / Panic Lock.
  final Set<String> _unlockedPrivateWorkspaces = <String>{};
  Map<String, Map<String, String>> _workspacePins = {};

  Timer? _refreshDebounce;
  Timer? _snoozeTimer;
  Timer? _notificationsDebounce;
  Timer? _alertTimer;
  String? _notificationPlanSignature;
  bool _initialized = false;
  StreamSubscription<dynamic>? _linkSub;

  // Auto-update & GitHub Releases state
  UpdateService? _updateService;
  UpdateService get updateService => _updateService ??= UpdateService();
  ReleaseService? _releaseService;
  ReleaseService get releaseService =>
      _releaseService ??= _updateService?.releaseService ?? ReleaseService();
  UpdateCheckResult? updateCheck;
  UpdateCandidate? availableUpdate;
  bool updateChecking = false;
  DateTime? lastUpdateCheckAt;
  String? _autoInstallAttempted;
  Timer? _updateTimer;
  Timer? _updateKickTimer;
  UpdateProgress? updateProgress;
  String? updateMessage;

  /// Cached/latest GitHub Releases snapshot (public metadata only).
  ReleaseSnapshot? releaseSnapshot;
  bool releasesLoading = false;
  String? releasesError;
  bool releasesFromCache = false;
  String? releaseDownloadAssetName;
  double? releaseDownloadProgress;
  bool releaseDownloading = false;
  DateTime? _lastUpdateProgressNotify;

  List<ReleaseInfo> get githubReleases =>
      releaseSnapshot?.releases ?? const <ReleaseInfo>[];
  DateTime? get releasesFetchedAt => releaseSnapshot?.fetchedAt;
  UpdateManifest? get cachedReleaseManifest => releaseSnapshot?.latestManifest;

  /// Isolated folder for packages downloaded from GitHub/mirror.
  Directory get updateDownloadsFolder => UpdateService.downloadFolder(appDir);

  File get releasesCacheFile =>
      File(p.join(appDir.path, 'releases_cache.json'));

  /// Whether the newest cached release manifest is newer than this build.
  bool get releaseHasUpdate {
    final manifest = cachedReleaseManifest;
    if (manifest == null) return false;
    return isNewerAppVersion(
      candidateVersion: manifest.version,
      candidateBuild: manifest.buildNumber,
    );
  }

  void _loadReleasesCache() {
    try {
      final cached = releaseService.loadCache(releasesCacheFile);
      if (cached != null) {
        releaseSnapshot = cached;
        releasesFromCache = true;
      }
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Initialization
  // ---------------------------------------------------------------------------

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      if (rootDirOverride != null) {
        final base = rootDirOverride!;
        appDir = Directory(p.join(base.path, 'DocRadar'));
        appDir.createSync(recursive: true);
        settingsFile = File(p.join(appDir.path, 'settings.json'));
        vaultDir = Directory(p.join(appDir.path, 'vault'));
      } else if (pathsResolver != null) {
        final resolver = pathsResolver!;
        appDir = resolver.dataDir;
        resolver.ensureDirectories();
        settingsFile = resolver.configFile;
        vaultDir = resolver.vaultDir;
        AppPathsResolver.active = resolver;
        if (resolver.portable && secureStore is FlutterSecureKeyStore) {
          secureStore = PortableSecureKeyStore(
            file: File(p.join(resolver.dataDir.path, 'secrets.enc')),
            keyFile: File(p.join(resolver.dataDir.path, '.secrets.key')),
            crypto: cryptoService,
          );
        }
      } else {
        final base = await getApplicationSupportDirectory();
        appDir = Directory(p.join(base.path, 'DocRadar'));
        appDir.createSync(recursive: true);
        settingsFile = File(p.join(appDir.path, 'settings.json'));
        vaultDir = Directory(p.join(appDir.path, 'vault'));
      }
      settings = AppSettings.load(settingsFile);
      if (!settingsFile.existsSync()) {
        try {
          await settings.save(settingsFile);
        } catch (_) {}
      }
      await _loadWebAccessPin();
      await _loadWebTotpSecret();
      await _loadAiApiKey();
      await _loadQuickStartState();
      syncLog = SyncLogStore(
        file: File(p.join(vaultDir.path, 'sync_log.json')),
      );
      try {
        UpdateService.defaultFolder(appDir).createSync(recursive: true);
      } catch (_) {}
      _loadReleasesCache();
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
        tempDirProvider: () async => vault.tempDir,
        tessDataDirProvider: () async => appDir,
      );
      backupService = BackupService(crypto: cryptoService);
      try {
        ocrEngineAvailable = await ocr.imageEngineAvailable;
      } catch (_) {
        ocrEngineAvailable = false;
      }
      final bio = _biometrics;
      final mobileBiometrics =
          !kIsWeb && (Platform.isAndroid || Platform.isIOS);
      if (bio != null && mobileBiometrics) {
        biometricsAvailable = await bio.isAvailable();
        biometricsEnabled = await bio.isEnabled();
        if (!biometricsEnabled) {
          // Legacy binding created by older builds; migrated on first unlock.
          biometricsEnabled = await vault.biometricsEnabled;
          _legacyBiometricBinding = biometricsEnabled;
        }
      } else {
        biometricsAvailable = false;
        biometricsEnabled = false;
      }
      stage = vault.hasVault ? VaultStage.locked : VaultStage.onboarding;
      unawaited(applyDesktopSettings());
    } catch (e, st) {
      SafeLog.error('App init failed', error: e, stackTrace: st, name: 'app');
      errorMessage =
          'Не удалось инициализировать приложение: ${_friendlyError(e)}';
      stage = VaultStage.onboarding;
    }
    _setupSharing();
    unawaited(PlatformLinks.start(handleDeepLink));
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
      ReceiveSharingIntent.instance
          .getInitialMedia()
          .then((items) {
            _handleSharedItems(items);
          })
          .catchError((_) {});
      _linkSub?.cancel();
      _linkSub = ReceiveSharingIntent.instance.getMediaStream().listen(
        _handleSharedItems,
        onError: (_) {},
      );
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
      if (item.type == SharedMediaType.text ||
          item.type == SharedMediaType.url) {
        if (parseDeepLink(value) != null) handleDeepLink(value);
        continue;
      }
      final source = File(value);
      if (!source.existsSync()) continue;
      try {
        final dir = _sharedTmpDir;
        dir.createSync(recursive: true);
        final safe = p
            .basename(value)
            .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
        final copy = File(
          p.join(dir.path, '${DateTime.now().microsecondsSinceEpoch}_$safe'),
        );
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
    WorkdayCalculator base;
    try {
      final raw = await rootBundle.loadString(
        'assets/calendars/ru_workdays_2025_2028.json',
      );
      base = WorkdayCalculator.fromJsonString(raw);
    } catch (_) {
      base = WorkdayCalculator.empty();
    }
    // Optional local production-calendar update (`<appDir>/calendar_update.json`):
    // extends the bundled calendar with future years without shipping a new app
    // build (TZ §4.2).
    try {
      final extra = File(p.join(appDir.path, 'calendar_update.json'));
      if (extra.existsSync()) {
        final data = WorkdayCalendarData.fromFile(extra);
        if (data.knownYears.isNotEmpty) {
          return WorkdayCalculator(base.data.merge(data));
        }
      }
    } catch (_) {
      SafeLog.warn(
        'Calendar update file ignored (invalid JSON)',
        name: 'calendar',
      );
    }
    return base;
  }

  /// Imports a local JSON production-calendar update, persists it next to the
  /// app settings and reloads the calendar immediately. Returns an error text
  /// or null on success.
  Future<String?> importCalendarUpdate(File source) async {
    try {
      final raw = await source.readAsString();
      final incoming = WorkdayCalendarData.fromJsonString(raw);
      if (incoming.knownYears.isEmpty)
        return 'В файле календаря нет данных ни за один год.';
      final target = File(p.join(appDir.path, 'calendar_update.json'));
      var merged = incoming;
      if (target.existsSync()) {
        try {
          merged = WorkdayCalendarData.fromFile(target).merge(incoming);
        } catch (_) {}
      }
      final tmp = File('${target.path}.tmp');
      await tmp.writeAsString(jsonEncode(merged.toJson()), flush: true);
      if (target.existsSync()) await target.delete();
      await tmp.rename(target.path);
      calendar = await _loadCalendar();
      SafeLog.info(
        'Calendar update imported (${merged.knownYears.length} years)',
        name: 'calendar',
      );
      notifyListeners();
      return null;
    } catch (e) {
      return 'Не удалось импортировать календарь: $e';
    }
  }

  DeviceIdentity _loadOrCreateDevice() {
    final file = File(p.join(vaultDir.path, 'device.json'));
    try {
      if (file.existsSync()) {
        final map = jsonDecode(file.readAsStringSync()) as Map;
        final id = (map['device_id'] ?? '').toString();
        if (id.isNotEmpty)
          return DeviceIdentity.fromJson(map.cast<String, dynamic>());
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
    device = DeviceIdentity(
      id: device.id,
      name: trimmed,
      platform: device.platform,
    );
    try {
      final file = File(p.join(vaultDir.path, 'device.json'));
      await file.writeAsString(jsonEncode(device.toJson()), flush: true);
    } catch (_) {}
    notifyListeners();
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

  void requestCancel() {
    cancelRequested = true;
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
      _biometrics?.resetAttempts();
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
      _biometrics?.resetAttempts();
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
    final bio = _biometrics;
    if (bio != null && await bio.isEnabled()) {
      _setBusy(true, 'Биометрическая проверка');
      try {
        final result = await bio.unlock();
        switch (result.status) {
          case BiometricUnlockStatus.success:
            await vault.unlockWithDek(result.dek!);
            await _openVault();
            return true;
          case BiometricUnlockStatus.fallbackToPassword:
            errorMessage =
                'После 5 неудачных попыток биометрии введите мастер-пароль.';
            notifyListeners();
            return false;
          case BiometricUnlockStatus.invalidated:
            biometricsEnabled = false;
            errorMessage = 'Биометрический ключ сброшен (изменён набор отпечатков/лица). Введите мастер-пароль и включите биометрию заново.';
            notifyListeners();
            return false;
          case BiometricUnlockStatus.unavailable:
            errorMessage = 'Биометрия недоступна. Введите мастер-пароль.';
            notifyListeners();
            return false;
          case BiometricUnlockStatus.cancelled:
          case BiometricUnlockStatus.failed:
            errorMessage = 'Биометрическая проверка не пройдена.';
            notifyListeners();
            return false;
        }
      } catch (e) {
        errorMessage = _friendlyError(e);
        if (e is CryptoException) {
          await bio.invalidate();
          biometricsEnabled = false;
        }
        return false;
      } finally {
        _setBusy(false);
      }
    }
    // Legacy path used on desktop/tests without the native biometric service.
    if (biometricsAvailable &&
        !await _promptBiometrics(
          'Подтвердите личность, чтобы открыть DocRadar',
        )) {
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

  Future<bool> resetPasswordWithRecoveryKey(
    String recoveryKey,
    String newPassword,
  ) async {
    if (busy) return false;
    errorMessage = null;
    _setBusy(true, 'Сброс мастер-пароля');
    try {
      await vault.resetMasterPasswordWithRecoveryKey(recoveryKey, newPassword);
      await disableQuickStartPassword();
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
      await disableQuickStartPassword();
      if (biometricsEnabled) {
        final bio = _biometrics;
        if (bio != null) {
          await bio.refresh(vault.dek);
        } else {
          await vault.enableBiometrics();
        }
      }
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
      return await recoveryKeyService.rotate();
    } catch (e) {
      errorMessage = _friendlyError(e);
      return null;
    } finally {
      _setBusy(false);
    }
  }

  /// Builds the printable «Лист экстренного доступа в сейф» PDF with QR for a
  /// freshly generated recovery phrase.
  Future<Uint8List> buildRecoverySheetPdf(String recoveryKey) =>
      recoveryKeyService.buildRecoverySheetPdf(recoveryKey);

  Future<String?> enableBiometrics({String? masterPassword}) async {
    final bio = _biometrics;
    if (!biometricsAvailable) return 'Биометрия недоступна на этом устройстве.';
    if (masterPassword != null && masterPassword.isNotEmpty) {
      final ok = await vault.verifyPassword(masterPassword);
      if (!ok) return 'Неверный мастер-пароль.';
    } else if (bio != null) {
      return 'Подтвердите мастер-пароль, чтобы включить биометрию.';
    }
    try {
      if (bio != null) {
        if (!bio.promptOnStorage) {
          final ok = await bio.confirm(
            'Подтвердите личность, чтобы включить быстрый вход',
          );
          if (!ok) {
            return bio.fallbackToPasswordRequired
                ? 'Слишком много неудачных попыток. Введите мастер-пароль.'
                : 'Биометрическая проверка не пройдена.';
          }
        }
        // On Android write itself shows the single hardware BiometricPrompt.
        await bio.enable(vault.dek);
      } else {
        final ok = await _promptBiometrics(
          'Подтвердите личность, чтобы включить быстрый вход',
        );
        if (!ok) return 'Биометрическая проверка не пройдена.';
        await vault.enableBiometrics();
      }
      biometricsEnabled = true;
      _legacyBiometricBinding = false;
      if (bio != null) {
        try {
          await vault.disableBiometrics();
        } catch (_) {}
      }
      notifyListeners();
      return null;
    } catch (e) {
      return _friendlyError(e);
    }
  }

  Future<void> disableBiometrics() async {
    _legacyBiometricBinding = false;
    final bio = _biometrics;
    if (bio != null) {
      await bio.disable();
      await vault.disableBiometrics();
    } else {
      await vault.disableBiometrics();
    }
    biometricsEnabled = false;
    notifyListeners();
  }

  /// Step-up confirmation through biometrics for dangerous actions (removing
  /// Legal Hold, viewing the Recovery Key, bulk deletion, leaving Inspection
  /// mode). Returns false when the caller should ask for the master password.
  Future<bool> confirmStepUp(String reason) async {
    final bio = _biometrics;
    if (bio == null || !biometricsEnabled) return false;
    final ok = await bio.confirm(reason);
    if (!ok && bio.fallbackToPasswordRequired) {
      errorMessage =
          'После 5 неудачных попыток биометрии требуется мастер-пароль.';
      notifyListeners();
    }
    return ok;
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
    final archiveRepo = ArchiveRepository(repo: repository);
    final routingRepo = RoutingRepository(
      repo: repository,
      archive: archiveRepo,
    );
    _archiveRepo = archiveRepo;
    _routingRepo = routingRepo;
    _autoRouterEngine = AutoRouterEngine(
      archive: archiveRepo,
      routing: routingRepo,
      aiRouter: aiRouter,
      aiConfigProvider: () => currentAiRoutingConfig,
      highThreshold: settings.routingHighThreshold,
      mediumThreshold: settings.routingMediumThreshold,
      isWorkspaceAccessible: isWorkspaceAccessible,
    );
    _powerService = PowerSchedulerService(db: database);
    _tgBridge = TgBridgeService(db: database);
    final gate = AiPrivacyGate(db: database);
    final orch = AiOrchestrator(
      db: database,
      aiSecretsKeyProvider: () => vault.aiSecretsKeyV2,
    );
    _aiPrivacyGate = gate;
    _aiOrchestrator = orch;
    _aiWorkflows = AiDocumentWorkflows(
      db: database,
      orchestrator: orch,
      privacyGate: gate,
      calendar: calendar,
    );
    unawaited(omniCore.probeAndRegister());
    _blobCacheManager = BlobCacheManager(
      repo: repository,
      isHotDocument: _isHotDocumentForAutoPin,
      pageDownloader: (blobUuid, pageIndex, dpi) =>
          _downloadPagePreview(blobUuid, pageIndex, dpi),
      encryptedDownloader: (blobUuid, {priority = 1, onProgress}) =>
          _downloadEncryptedBlob(
            blobUuid,
            priority: priority,
            onProgress: onProgress,
          ),
    );
    repository.addListener(_onRepoChanged);
    _workspacePins = _loadWorkspacePins();
    _unlockedPrivateWorkspaces.clear();
    try {
      await reloadTemplates();
    } catch (_) {
      templates = await DefaultTemplates.load();
    }

    stage = VaultStage.unlocked;
    await refresh(notify: false);
    await _afterUnlock();
    SafeLog.info('Vault unlocked', name: 'vault');
    notifyListeners();
  }

  Future<void> _afterUnlock() async {
    // Auto-purge trash items according to the configured retention (30/90 or
    // never = 0).
    try {
      if (settings.trashRetentionDays > 0) {
        final purged = await repo.purgeExpiredTrash(
          olderThanDays: settings.trashRetentionDays,
        );
        if (purged > 0) await refresh(notify: false);
      }
    } catch (_) {}
    // Migrate the legacy biometric binding to the hardware Keystore service.
    if (_legacyBiometricBinding && _biometrics != null) {
      try {
        await _biometrics!.enable(vault.dek);
        await vault.disableBiometrics();
        _legacyBiometricBinding = false;
      } catch (_) {}
    }
    _inspectionMode = false;
    _inspectionDocIds = const {};
    _armPowerScheduleTimer();
    _inspectionTitle = '';
    NotificationService.instance.attachStateDir(appDir);
    await refreshNotifications();
    _alertTimer?.cancel();
    _alertTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (isUnlocked && !syncing) unawaited(refreshNotifications());
    });
    unawaited(NotificationService.instance.registerBackgroundRefresh());
    unawaited(applyDesktopSettings());
    unawaited(
      DesktopService.instance.updateTrayStatus(
        unlocked: true,
        summary: notificationPlan?.urgentSummary,
      ),
    );
    _armWatchFolder();
    _armAutoUpdate();
    unawaited(UpdateService.cleanupStaleAndroidCache());
    // Scheduled local backup (if auto-backup is on and the interval elapsed).
    unawaited(runScheduledBackupIfDue());
    // Android on-demand cache: enforce LRU budget and Auto-Offload synced scans.
    unawaited(runArchiveCacheMaintenance());
    // Periodic LAN/VPN/mirror probe for the Archive PC status badge (Android).
    _startPcStatusMonitor();
    // Import files shared into the app while it was locked.
    if (_pendingSharedPaths.isNotEmpty) {
      unawaited(_importSharedPending());
    }
    // Auto-sync with the paired host on mobile when configured.
    if (!kIsWeb && Platform.isAndroid) {
      unawaited(_autoSyncOnUnlock());
    }
    // Android: reschedule notifications after reboot when the app is opened.
    if (!kIsWeb && Platform.isAndroid && settings.notificationsEnabled) {
      unawaited(NotificationService.instance.registerBackgroundRefresh());
    }
    if (!kIsWeb && settings.webAccessEnabled) {
      unawaited(startWebAccess());
    }
  }

  // ---------------------------------------------------------------------------
  // Watch folder (desktop)
  // ---------------------------------------------------------------------------

  WatchFolderService? _watchFolder;

  bool get watchFolderActive => _watchFolder?.isRunning ?? false;

  void _armWatchFolder() {
    _stopWatchFolder();
    final s = settings;
    if (!s.watchFolderEnabled || s.watchFolderPath.trim().isEmpty) return;
    if (kIsWeb || !(Platform.isWindows || Platform.isLinux || Platform.isMacOS))
      return;
    final svc = WatchFolderService();
    _watchFolder = svc;
    unawaited(
      svc.start(
        folderPath: s.watchFolderPath.trim(),
        action: s.watchFolderAction,
        onFile: (file) async {
          if (!isUnlocked || busy || importing) return false;
          try {
            final results = await importFiles([file], toInbox: true);
            // 'imported' and 'duplicate' both mean the file is already known to
            // the vault: the source can be safely moved / deleted.
            return results.any(
              (r) => r.status == 'imported' || r.status == 'duplicate',
            );
          } catch (e) {
            SafeLog.warn(
              'Watch folder import failed: ${e.runtimeType}',
              name: 'watch',
            );
            return false;
          }
        },
      ),
    );
  }

  void _stopWatchFolder() {
    final svc = _watchFolder;
    _watchFolder = null;
    if (svc != null) unawaited(svc.stop());
  }

  // ---------------------------------------------------------------------------
  // Offline auto-update
  // ---------------------------------------------------------------------------

  /// Folder scanned for `docradar_update.json` + package (default
  /// `<appDir>/updates`).
  Directory get updateFolder {
    final custom = normalizeUpdatePath(settings.autoUpdateFolder);
    if (custom.isNotEmpty) return Directory(custom);
    return UpdateService.defaultFolder(appDir);
  }

  Directory get updatePickedFolder => UpdateService.pickedFolder(appDir);

  /// Opens the configured update folder in the OS file manager (desktop).
  Future<bool> openUpdateFolder() async {
    if (kIsWeb || Platform.isAndroid || Platform.isIOS) return false;
    try {
      final dir = updateFolder;
      dir.createSync(recursive: true);
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [dir.path]);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [dir.path]);
        return true;
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', [dir.path]);
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Stages a manually selected `.zip`/`.apk` into `.picked/` and validates it
  /// without requiring `docradar_update.json`.
  Future<UpdateCheckResult> prepareLocalUpdateFile(File file) async {
    try {
      final pickedDir = updatePickedFolder;
      if (pickedDir.existsSync()) {
        try {
          pickedDir.deleteSync(recursive: true);
        } catch (_) {}
      }
      pickedDir.createSync(recursive: true);
      final rawName = p.basename(file.path);
      final safeName = rawName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final staged = File(p.join(pickedDir.path, safeName));
      await file.copy(staged.path);
      final result = await updateService.inspectPackageFile(
        staged,
        source: 'local',
        sourceLabel: 'Локальный файл (без манифеста)',
        allowSameOrOlder: true,
      );
      if (!result.hasUpdate) {
        try {
          if (staged.existsSync()) staged.deleteSync();
        } catch (_) {}
      }
      if (_disposed) return result;
      updateCheck = result;
      availableUpdate = result.hasUpdate ? result.candidate : null;
      lastUpdateCheckAt = DateTime.now();
      updateMessage = result.message;
      notifyListeners();
      return result;
    } catch (e) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.error,
        source: 'local',
        sourceLabel: 'Локальный файл (без манифеста)',
        message: 'Не удалось подготовить файл обновления: $e',
      );
    }
  }

  void _armAutoUpdate() {
    _updateTimer?.cancel();
    _updateTimer = null;
    _updateKickTimer?.cancel();
    _updateKickTimer = null;
    _powerTickTimer?.cancel();
    _powerTickTimer = null;
    if (!settings.autoUpdateEnabled) return;
    _updateTimer = Timer.periodic(const Duration(hours: 6), (_) {
      if (isUnlocked && settings.autoUpdateEnabled)
        unawaited(checkForUpdates(silent: true));
    });
    // Small delay so unlock/navigation settles before optional network checks.
    _updateKickTimer = Timer(const Duration(milliseconds: 600), () {
      _updateKickTimer = null;
      if (isUnlocked && settings.autoUpdateEnabled)
        unawaited(checkForUpdates(silent: true));
    });
  }

  void _applyReleaseSnapshot(
    ReleaseSnapshot snapshot, {
    bool fromCache = false,
  }) {
    if (_disposed) return;
    releaseSnapshot = snapshot;
    releasesFromCache = fromCache;
    releasesError = null;
    unawaited(releaseService.saveCache(releasesCacheFile, snapshot));
  }

  void _cleanupUpdateDownloads({bool all = false}) {
    try {
      final dirs = [
        updateDownloadsFolder,
        if (all) updatePickedFolder,
      ];
      final cutoff = DateTime.now().subtract(const Duration(hours: 24));
      for (final dir in dirs) {
        if (!dir.existsSync()) continue;
        for (final entity in dir.listSync()) {
          try {
            if (!all && entity.statSync().modified.isAfter(cutoff)) continue;
            entity.deleteSync(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  void _deleteDownloadedUpdateFile(File? file) {
    if (file == null) return;
    try {
      final dir = updateDownloadsFolder.path;
      if (p.isWithin(dir, file.path) && file.existsSync()) {
        file.deleteSync();
      }
    } catch (_) {}
  }

  void _notifyUpdateProgress(UpdateProgress progress, {bool silent = false}) {
    if (_disposed) return;
    updateProgress = progress;
    final now = DateTime.now();
    final last = _lastUpdateProgressNotify;
    if (silent &&
        progress.stage == 'downloading' &&
        last != null &&
        now.difference(last) < const Duration(milliseconds: 120)) {
      return;
    }
    _lastUpdateProgressNotify = now;
    notifyListeners();
  }

  /// Loads public GitHub Releases metadata (and the newest manifest) on
  /// explicit request. Keeps cached data and reports an offline/error state on
  /// failure. Never throws; returns an error message or null on success.
  Future<String?> refreshReleases({bool silent = false}) async {
    if (releasesLoading) return null;
    releasesLoading = true;
    releasesError = null;
    if (!silent) notifyListeners();
    try {
      final res = await releaseService.fetchReleases();
      if (_disposed) return null;
      final snapshot = res.snapshot;
      if (snapshot != null) {
        _applyReleaseSnapshot(snapshot);
        return null;
      }
      final error = res.error ?? 'Не удалось загрузить релизы GitHub.';
      releasesError = error;
      if (releaseSnapshot != null) releasesFromCache = true;
      return error;
    } finally {
      releasesLoading = false;
      notifyListeners();
    }
  }

  /// Checks local folder + mirror + GitHub Releases for a newer verified
  /// build. Never throws; when `autoUpdateAutoInstall` is on, a verified update
  /// is installed once automatically (per version/build).
  Future<UpdateCheckResult> checkForUpdates({
    bool silent = false,
    bool forceOnline = false,
  }) async {
    if (updateChecking) {
      return updateCheck ??
          const UpdateCheckResult(
            status: UpdateCheckStatus.error,
            message: 'Проверка обновлений уже выполняется.',
          );
    }
    updateChecking = true;
    updateMessage = null;
    _cleanupUpdateDownloads();
    final session = _vaultSession;
    final useOnline =
        !kIsWeb && (forceOnline || !silent || settings.autoUpdateOnlineEnabled);
    _notifyUpdateProgress(
      UpdateProgress(
        stage: 'checking',
        message: useOnline
            ? 'Проверка обновлений (папка, зеркало, GitHub)…'
            : 'Проверка локальной папки обновлений…',
      ),
      silent: silent,
    );
    if (!silent) notifyListeners();
    try {
      final mirror = settings.autoUpdateMirrorUrl.trim();
      final mirrorParsed = Uri.tryParse(mirror);
      final mirrorIsUrl =
          mirror.isNotEmpty &&
          mirrorParsed != null &&
          (mirrorParsed.scheme == 'http' || mirrorParsed.scheme == 'https');
      // "Фоновая сеть выключена" must not perform HTTPS mirror requests; a
      // local/UNC folder mirror is still offline-safe and always checked.
      final includeMirror = mirror.isNotEmpty && (useOnline || !mirrorIsUrl);
      final result = await updateService.checkSources(
        localFolder: updateFolder,
        mirrorSource: mirror,
        includeLocal: true,
        includeMirror: includeMirror,
        includeGitHub: useOnline,
        downloadDir: updateDownloadsFolder,
        onProgress: (p) {
          if (_disposed || session != _vaultSession) return;
          _notifyUpdateProgress(p, silent: silent);
        },
        onReleases: (snapshot) {
          if (!_disposed && isUnlocked && session == _vaultSession) {
            _applyReleaseSnapshot(snapshot);
          }
        },
      );
      if (_disposed || session != _vaultSession) {
        _deleteDownloadedUpdateFile(result.candidate?.file);
        return result;
      }
      updateCheck = result;
      availableUpdate = result.hasUpdate ? result.candidate : null;
      lastUpdateCheckAt = DateTime.now();
      updateMessage = result.message;
      if (result.hasUpdate) {
        SafeLog.info(
          'Update available: ${result.latestVersion} (${result.latestBuild}) via ${result.source ?? 'unknown'}',
          name: 'update',
        );
      } else if (result.status != UpdateCheckStatus.noManifest &&
          result.status != UpdateCheckStatus.upToDate) {
        SafeLog.warn('Update check: ${result.status.name}', name: 'update');
      }
      final candidate = availableUpdate;
      if (candidate != null &&
          candidate.hasManifest &&
          settings.autoUpdateAutoInstall) {
        final key = '${candidate.version}+${candidate.buildNumber}';
        if (_autoInstallAttempted != key) {
          _autoInstallAttempted = key;
          unawaited(Future<void>.microtask(installAvailableUpdate));
        }
      }
      return result;
    } finally {
      // If the vault was locked/reopened while the check was in flight, this
      // old invocation must not touch the new session's state or notify the
      // UI while it is showing the lock/onboarding screen.
      if (session == _vaultSession) {
        updateChecking = false;
        updateProgress = null;
        if (!_disposed) notifyListeners();
      }
    }
  }

  /// Installs [availableUpdate] (verified again before installation).
  Future<UpdateInstallResult> installAvailableUpdate() async {
    if (_disposed) {
      return const UpdateInstallResult(
        ok: false,
        message: 'Приложение завершает работу.',
      );
    }
    final candidate = availableUpdate;
    if (candidate == null) {
      return const UpdateInstallResult(
        ok: false,
        message: 'Нет проверенного обновления для установки. Сначала выполните проверку.',
      );
    }
    updateMessage = 'Установка обновления ${candidate.version}…';
    _notifyUpdateProgress(
      UpdateProgress(
        stage: 'installing',
        message: 'Установка обновления ${candidate.version}…',
        source: candidate.source,
      ),
    );
    try {
      final result = await updateService.installUpdate(
        candidate,
        appDir: appDir,
        beforeExit: () async {
          // Close the encrypted vault and wipe secrets/temp files before the
          // Windows updater replaces the executable and exits the process.
          if (isUnlocked) await lock();
        },
      );
      updateProgress = null;
      updateMessage = result.message;
      if (!result.ok) {
        SafeLog.warn(
          'Update install failed: ${result.permissionRequired ? 'permission_required' : 'error'}',
          name: 'update',
        );
      }
      if (!_disposed) notifyListeners();
      return result;
    } catch (e) {
      SafeLog.warn('Update install failed: ${e.runtimeType}', name: 'update');
      final result = UpdateInstallResult(
        ok: false,
        message: 'Не удалось установить обновление: $e',
      );
      updateProgress = null;
      updateMessage = result.message;
      if (!_disposed) notifyListeners();
      return result;
    }
  }

  /// Downloads an asset from a GitHub release (manifest/APK/ZIP/AAB) with
  /// progress and SHA-256 verification when the cached manifest knows the
  /// package. Never throws.
  Future<ReleaseAssetDownloadResult> downloadReleaseAsset(
    ReleaseInfo release,
    ReleaseAsset asset,
  ) async {
    if (_disposed || !isUnlocked) {
      return const ReleaseAssetDownloadResult(
        ok: false,
        message: 'Хранилище заблокировано.',
      );
    }
    if (releaseDownloading) {
      return const ReleaseAssetDownloadResult(
        ok: false,
        message: 'Другое скачивание уже выполняется.',
      );
    }
    final session = _vaultSession;
    releaseDownloading = true;
    releaseDownloadAssetName = asset.name;
    releaseDownloadProgress = 0;
    notifyListeners();
    try {
      UpdateFileSpec? spec;
      UpdateManifest? releaseManifestInfo;
      if (releaseSnapshot?.latestManifestTag == release.tagName) {
        final manifest = releaseSnapshot?.latestManifest;
        if (manifest != null) {
          final s = manifest.files[updateService.platformKey];
          if (s != null && s.fileName == asset.name) {
            spec = s;
            releaseManifestInfo = manifest;
          }
        }
      }
      var lastNotify = DateTime.now();
      final result = await updateService.downloadReleaseAsset(
        release: release,
        asset: asset,
        targetDir: updateDownloadsFolder,
        expectedSha256: spec?.sha256,
        expectedSize: spec?.sizeBytes,
        onProgress: (received, total) {
          if (_disposed || session != _vaultSession) return;
          final denom = total != null && total > 0
              ? total
              : (asset.sizeBytes > 0 ? asset.sizeBytes : null);
          releaseDownloadProgress = denom == null
              ? null
              : (received / denom).clamp(0.0, 1.0);
          final now = DateTime.now();
          if (now.difference(lastNotify) >= const Duration(milliseconds: 120)) {
            lastNotify = now;
            notifyListeners();
          }
        },
      );
      if (_disposed || session != _vaultSession || !isUnlocked) {
        _deleteDownloadedUpdateFile(result.file);
        releaseDownloadProgress = null;
        return const ReleaseAssetDownloadResult(
          ok: false,
          message: 'Хранилище заблокировано — скачивание отменено.',
        );
      }
      if (!result.ok) {
        releaseDownloadProgress = null;
        notifyListeners();
        return result;
      }
      var message = result.message;
      if (!asset.isManifest &&
          result.file != null &&
          releaseManifestInfo != null &&
          spec != null &&
          isNewerAppVersion(
            candidateVersion: releaseManifestInfo.version,
            candidateBuild: releaseManifestInfo.buildNumber,
          )) {
        availableUpdate = UpdateCandidate(
          manifest: releaseManifestInfo,
          spec: spec,
          file: result.file!,
          platformKey: updateService.platformKey,
          source: 'github',
          sourceLabel: 'GitHub Releases',
        );
        message = '$message Можно установить кнопкой «Установить».';
      }
      releaseDownloadProgress = 1;
      notifyListeners();
      return ReleaseAssetDownloadResult(
        ok: true,
        message: message,
        file: result.file,
        manifest: result.manifest,
      );
    } catch (e) {
      releaseDownloadProgress = null;
      if (!_disposed) notifyListeners();
      return ReleaseAssetDownloadResult(
        ok: false,
        message: 'Не удалось скачать файл релиза: $e',
      );
    } finally {
      releaseDownloading = false;
      releaseDownloadAssetName = null;
      if (!_disposed) notifyListeners();
    }
  }

  /// Opens a validated external https URL in the system browser.
  Future<bool> openExternalUrl(String url) => PlatformLinks.openExternal(url);

  /// Public releases payload for the embedded Web client (encrypted by the
  /// API route with the session web key). Contains no vault data or secrets.
  Future<Map<String, dynamic>> webReleasesPayload({
    bool refresh = false,
  }) async {
    if (refresh) {
      await refreshReleases(silent: true);
    }
    final snap = releaseSnapshot;
    final manifest = snap?.latestManifest;
    final latestTag = snap?.latestManifestTag;
    return {
      'current_version': appVersionName,
      'current_build': appVersionCode,
      'repo': releaseService.repo,
      'fetched_at': snap?.fetchedAt.millisecondsSinceEpoch,
      'from_cache': releasesFromCache,
      'error': releasesError,
      'update_available': releaseHasUpdate,
      'latest_manifest': manifest == null
          ? null
          : {
              'version': manifest.version,
              'build_number': manifest.buildNumber,
              'released_at': manifest.releasedAt?.millisecondsSinceEpoch,
              'notes': manifest.notes,
              'tag': latestTag,
            },
      'releases': [
        for (final r in githubReleases)
          {
            'tag_name': r.tagName,
            'name': r.displayName,
            'prerelease': r.prerelease,
            'is_auto_latest': r.isAutoLatest,
            'published_at': r.effectiveDate?.millisecondsSinceEpoch,
            'html_url': r.htmlUrl,
            'body': r.body.length > 4000 ? r.body.substring(0, 4000) : r.body,
            'is_latest_manifest': latestTag == r.tagName,
            'assets': [
              for (final a in r.assets)
                {
                  'name': a.name,
                  'size': a.sizeBytes,
                  'download_url': a.downloadUrl,
                  'is_manifest': a.isManifest,
                  'is_update_package': a.isUpdatePackage,
                },
            ],
          },
      ],
    };
  }

  Future<void> _autoSyncOnUnlock() async {
    try {
      final devices = await pairedDevices();
      final host = devices
          .where(
            (d) =>
                d.isRevoked == 0 &&
                d.lastKnownIp != null &&
                (d.lastKnownIp ?? '').isNotEmpty,
          )
          .toList();
      if (host.isEmpty) return;
      await syncWithDevice(host.first, silent: true);
    } catch (_) {}
  }

  Future<void> _closeVault({bool wipeTemp = true}) async {
    _stopPcStatusMonitor();
    _vaultSession++;
    _webStartGen++;
    _onDemandPriorityDepth = 0;
    _bulkPostActions = null;
    _refreshDebounce?.cancel();
    _snoozeTimer?.cancel();
    _snoozeTimer = null;
    _notificationsDebounce?.cancel();
    _notificationsDebounce = null;
    _alertTimer?.cancel();
    _alertTimer = null;
    _notificationPlanSignature = null;
    notificationsScheduled = 0;
    _updateTimer?.cancel();
    _updateTimer = null;
    _updateKickTimer?.cancel();
    _updateKickTimer = null;
    _powerTickTimer?.cancel();
    _powerTickTimer = null;
    updateCheck = null;
    availableUpdate = null;
    updateChecking = false;
    updateProgress = null;
    updateMessage = null;
    _autoInstallAttempted = null;
    releaseDownloading = false;
    releaseDownloadAssetName = null;
    releaseDownloadProgress = null;
    _cleanupUpdateDownloads(all: true);
    _stopWatchFolder();
    _pendingSharedPaths = [];
    _scrubSharedTmp();
    await ClipboardGuard.clearIfAppCopied();
    await (_live?.close());
    _live = null;
    _liveReconnect?.cancel();
    _liveReconnect = null;
    await stopWebAccess(disableSetting: false);
    await syncServer?.stop();
    syncServer = null;
    pairingSession = null;
    _inspectionMode = false;
    _inspectionDocIds = const {};
    _inspectionTitle = '';
    unawaited(_syncDiscovery.stopBroadcast());
    liveConnected = false;
    final repository = _repo;
    if (repository != null) {
      repository.removeListener(_onRepoChanged);
    }
    _repo = null;
    views = const [];
    workspaces = const [];
    dossiers = const [];
    pinnedDocIds = const {};
    reminderSnoozes = const {};
    tags = const [];
    _allAttachments = const [];
    _allTags = const [];
    archiveFolders = const [];
    smartFolders = const [];
    routingRules = const [];
    lastRoutingBatchId = null;
    _archiveRepo = null;
    _routingRepo = null;
    _autoRouterEngine = null;
    _blobCacheManager = null;
    _powerTickTimer?.cancel();
    _powerTickTimer = null;
    _powerScheduleTimer?.cancel();
    _powerScheduleTimer = null;
    lastPowerDecision = null;
    _powerService = null;
    _tgBridge = null;
    _aiPrivacyGate = null;
    _aiOrchestrator = null;
    _aiWorkflows = null;
    bundleTrayIds.clear();
    pcEndpoint = const ResolvedEndpoint(transport: EndpointTransport.offline);
    notificationPlan = null;
    ocrRunningIds.clear();
    ocrProgressByAttachment.clear();
    activeOcrAttachmentId = null;
    lastOcrSummary = null;
    try {
      await db?.close();
    } catch (_) {}
    db = null;
    blobs = null;
    onboardingRecoveryKey = null;
    _unlockedPrivateWorkspaces.clear();
    _workspacePins = {};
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
    unawaited(DesktopService.instance.updateTrayStatus(unlocked: false));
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
    try {
      await ClipboardGuard.clearIfAppCopied();
    } catch (_) {}
    vault.lock();
    stage = VaultStage.locked;
    errorMessage = null;
    notifyListeners();
    unawaited(DesktopService.instance.updateTrayStatus(unlocked: false));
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

  /// Removes encrypted blob/thumb files of tombstoned attachments when no
  /// live attachment still references the same blob (shared via
  /// `addExistingAttachmentToDocument`). Keeps shared blobs intact.
  Future<void> _cleanupDeletedAttachmentBlobs(List<Attachment> atts) async {
    final store = _repo?.blobs;
    if (store == null) return;
    final liveBlobs = <String>{};
    final liveThumbs = <String>{};
    final deletedBlobs = <String>{};
    final deletedThumbs = <String>{};
    for (final a in atts) {
      if (a.isDeleted == 0) {
        liveBlobs.add(a.blobUuid);
        final thumb = a.thumbBlobUuid;
        if (thumb != null && thumb.isNotEmpty) liveThumbs.add(thumb);
      } else {
        deletedBlobs.add(a.blobUuid);
        final thumb = a.thumbBlobUuid;
        if (thumb != null && thumb.isNotEmpty) deletedThumbs.add(thumb);
      }
    }
    try {
      for (final uuid in deletedBlobs.difference(liveBlobs)) {
        if (!store.isValidBlobId(uuid)) continue;
        if (store.exists(uuid)) await store.deleteBlob(uuid);
      }
      for (final uuid in deletedThumbs.difference(liveThumbs)) {
        if (!store.isValidBlobId(uuid)) continue;
        if (store.exists(uuid)) await store.deleteBlob(uuid);
      }
    } catch (_) {}
  }

  void _scheduleNotificationsRefresh() {
    if (!isUnlocked) return;
    _notificationsDebounce?.cancel();
    _notificationsDebounce = Timer(const Duration(milliseconds: 600), () {
      if (isUnlocked && !syncing) unawaited(refreshNotifications());
    });
  }

  Future<void> refresh({bool notify = true}) async {
    final repository = _repo;
    if (repository == null) return;
    try {
      final autoArchive = _archiveRepo;
      if (autoArchive != null && settings.autoArchiveAfterDays > 0) {
        try {
          await autoArchive.autoArchiveClosedDocuments(
            afterDays: settings.autoArchiveAfterDays,
          );
        } catch (_) {}
      }
      final results = await Future.wait([
        repository.loadAllViews(includeDeleted: true),
        repository.workspaces(),
        repository.allDossiers(),
        repository.allTags(),
        repository.db.select(repository.db.attachments).get(),
        repository.pinnedDocumentIds(),
        repository.reminderSnoozes(),
        _archiveRepo?.allFolders() ?? Future.value(const <ArchiveFolder>[]),
        _archiveRepo?.smartFolders() ?? Future.value(const <SmartFolder>[]),
        _routingRepo?.rules() ?? Future.value(const <RoutingRuleSpec>[]),
        _routingRepo?.folderSets() ?? Future.value(const <FolderSet>[]),
        repository.savedPresets(InspectionChecklist.presetType),
      ]);
      // A lock closed the vault while this refresh was awaiting the DB.
      if (!identical(_repo, repository)) return;
      views = results[0] as List<DocumentView>;
      workspaces = (results[1] as List<Workspace>)
          .where((w) => w.isDeleted == 0)
          .toList();
      dossiers = (results[2] as List<Dossier>)
          .where((d) => d.isDeleted == 0)
          .toList();
      _allTags = (results[3] as List<Tag>)
          .where((t) => t.isDeleted == 0)
          .toList();
      tags = _allTags;
      _allAttachments = (results[4] as List<Attachment>)
          .where((a) => a.isDeleted == 0)
          .toList();
      unawaited(_cleanupDeletedAttachmentBlobs(results[4] as List<Attachment>));
      pinnedDocIds = results[5] as Set<String>;
      reminderSnoozes = results[6] as Map<String, int>;
      final allFolders = results[7] as List<ArchiveFolder>;
      archiveFolders = allFolders
          .where((f) => isWorkspaceAccessible(f.workspaceId))
          .toList();
      smartFolders = (results[8] as List<SmartFolder>)
          .where((s) => isWorkspaceAccessible(s.workspaceId))
          .toList();
      routingRules = (results[9] as List<RoutingRuleSpec>)
          .where((r) => isWorkspaceAccessible(r.workspaceId))
          .toList();
      folderSets = results[10] as List<FolderSet>;
      final checklistPresets = results[11] as List<SavedPreset>;
      customChecklists = [
        for (final preset in checklistPresets)
          () {
            try {
              final raw = jsonDecode(preset.configJson);
              if (raw is Map) {
                return InspectionChecklist.fromPreset(
                  id: preset.id,
                  name: preset.name,
                  config: raw.cast<String, dynamic>(),
                );
              }
            } catch (_) {}
            return null;
          }(),
      ].whereType<InspectionChecklist>().toList();
      if (_routingRepo != null) {
        lastRoutingBatchId = await _routingRepo!.latestBatchId();
      }
      lastRefreshAt = DateTime.now();
      _armSnoozeTimer();
      _scheduleNotificationsRefresh();
      if (notify) notifyListeners();
    } catch (e) {
      SafeLog.warn('Refresh failed: ${e.runtimeType}', name: 'app');
    }
  }

  DocumentView? viewById(String id) {
    for (final v in views) {
      if (v.id == id && v.doc.isDeleted == 0 && _viewVisible(v)) return v;
    }
    return null;
  }

  /// Non-deleted pinned documents visible in the current session, ordered by
  /// nearest deadline first (documents without a deadline go last).
  List<DocumentView> get pinnedViews {
    final out = views
        .where(
          (v) =>
              v.doc.isDeleted == 0 &&
              pinnedDocIds.contains(v.id) &&
              _viewVisible(v),
        )
        .toList();
    out.sort((a, b) {
      final ad = a.effectiveDueDate;
      final bd = b.effectiveDueDate;
      if (ad == null && bd == null) return a.title.compareTo(b.title);
      if (ad == null) return 1;
      if (bd == null) return -1;
      final c = ad.compareTo(bd);
      return c != 0 ? c : a.title.compareTo(b.title);
    });
    return out;
  }

  bool isDocumentPinned(String docId) => pinnedDocIds.contains(docId);

  /// Pins/unpins [docId] on the dashboard and refreshes the cached set.
  Future<bool> togglePinnedDocument(String docId) async {
    final repository = _repo;
    if (repository == null) throw StateError('Хранилище заблокировано.');
    final pinned = await repository.togglePinnedDocument(docId);
    pinnedDocIds = await repository.pinnedDocumentIds();
    notifyListeners();
    return pinned;
  }

  /// Tags safe to show in the tag manager: those attached to visible docs plus
  /// genuinely unused tags, but never tags that exist only in locked private
  /// workspaces.
  List<Tag> get manageableTags {
    final visibleTagIds = <String>{};
    for (final v in visibleViews) {
      for (final t in v.tags) {
        visibleTagIds.add(t.id);
      }
    }
    final hiddenTagIds = <String>{};
    for (final v in hiddenPrivateViews) {
      for (final t in v.tags) {
        hiddenTagIds.add(t.id);
      }
    }
    return tags
        .where(
          (t) => visibleTagIds.contains(t.id) || !hiddenTagIds.contains(t.id),
        )
        .toList();
  }

  /// Usage counts of tags across visible (non-deleted, unlocked) documents.
  Map<String, int> get visibleTagUsage {
    final counts = <String, int>{};
    for (final v in visibleViews) {
      for (final t in v.tags) {
        counts[t.id] = (counts[t.id] ?? 0) + 1;
      }
    }
    return counts;
  }

  Future<Tag> renameTag(String id, String name) async {
    final repository = _repo;
    if (repository == null) throw StateError('Хранилище заблокировано.');
    final tag = await repository.renameTag(id, name);
    await refresh();
    return tag;
  }

  Future<Tag> setTagColor(String id, String? colorHex) async {
    final repository = _repo;
    if (repository == null) throw StateError('Хранилище заблокировано.');
    final tag = await repository.updateTagColor(id, colorHex);
    await refresh();
    return tag;
  }

  Future<void> deleteTag(String id) async {
    final repository = _repo;
    if (repository == null) throw StateError('Хранилище заблокировано.');
    await repository.deleteTag(id);
    await refresh();
  }

  /// Active snooze deadline for [docId], or null if none/expired.
  DateTime? reminderSnoozeUntil(String docId) {
    final ms = reminderSnoozes[docId];
    if (ms == null) return null;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    return dt.isAfter(DateTime.now()) ? dt : null;
  }

  Future<void> snoozeReminder(String docId, DateTime until) async {
    final repository = _repo;
    if (repository == null) throw StateError('Хранилище заблокировано.');
    await repository.snoozeReminder(docId, until);
    await refresh();
    await refreshNotifications();
  }

  Future<void> clearReminderSnooze(String docId) async {
    final repository = _repo;
    if (repository == null) throw StateError('Хранилище заблокировано.');
    await repository.clearReminderSnooze(docId);
    await refresh();
    await refreshNotifications();
  }

  void _armSnoozeTimer() {
    _snoozeTimer?.cancel();
    _snoozeTimer = null;
    if (_repo == null || reminderSnoozes.isEmpty) return;
    final now = DateTime.now();
    DateTime? earliest;
    for (final ms in reminderSnoozes.values) {
      final at = DateTime.fromMillisecondsSinceEpoch(ms);
      if (at.isAfter(now) && (earliest == null || at.isBefore(earliest))) {
        earliest = at;
      }
    }
    if (earliest == null) return;
    final delay = earliest.difference(now) + const Duration(seconds: 1);
    _snoozeTimer = Timer(delay, () {
      if (isUnlocked) unawaited(refreshNotifications());
    });
  }

  /// Active Radar documents: non-deleted, non-inbox, non-archived in visible
  /// (unlocked) workspaces. Archived documents stay searchable in Archive.
  List<DocumentView> get activeViews => views
      .where(
        (v) =>
            v.doc.isDeleted == 0 &&
            !v.isInbox &&
            v.doc.isArchived == 0 &&
            v.traffic.status != TrafficStatus.archived &&
            _viewVisible(v),
      )
      .toList();

  /// All visible archive documents (archived flag or statusOverride).
  List<DocumentView> get archivedViews =>
      visibleViews.where((v) => v.isArchived).toList();

  /// Full path of an archive folder (`A / B / C`), cycle-safe.
  String? archiveFolderPath(String? folderId) {
    if (folderId == null) return null;
    final byId = {for (final f in archiveFolders) f.id: f};
    final names = <String>[];
    final visited = <String>{};
    var current = byId[folderId];
    while (current != null) {
      if (!visited.add(current.id)) return null;
      names.insert(0, current.name);
      final parent = current.parentId;
      current = parent == null ? null : byId[parent];
    }
    return names.isEmpty ? null : names.join(' / ');
  }

  Future<Attachment?> attachmentById(String id) async {
    final repository = _repo;
    if (repository == null) return null;
    return (repository.db.select(
      repository.db.attachments,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  List<DocumentView> get inboxViews => views
      .where((v) => v.isInbox && v.doc.isDeleted == 0 && _viewVisible(v))
      .toList();

  List<DocumentView> get trashedViews =>
      views.where((v) => v.doc.isDeleted != 0 && _viewVisible(v)).toList();

  bool _viewVisible(DocumentView v) => !isWorkspaceLocked(v.workspace);

  /// Non-deleted documents (registry + inbox) in visible, unlocked workspaces.
  List<DocumentView> get visibleViews =>
      views.where((v) => v.doc.isDeleted == 0 && _viewVisible(v)).toList();

  bool isWorkspaceUnlocked(String workspaceId) =>
      _unlockedPrivateWorkspaces.contains(workspaceId);
  bool isWorkspaceLocked(Workspace w) =>
      w.isPrivate == 1 && !isWorkspaceUnlocked(w.id);

  /// Public visibility predicate shared with the Web access backend so locked
  /// private workspaces and documents outside the active Inspection set are
  /// never exposed through `/api/v1`.
  bool isViewAccessible(DocumentView v) =>
      !isWorkspaceLocked(v.workspace) &&
      (!inspectionMode || _inspectionDocIds.contains(v.id));

  bool isWorkspaceAccessible(String workspaceId) {
    for (final w in workspaces) {
      if (w.id == workspaceId) return !isWorkspaceLocked(w);
    }
    return true;
  }

  bool hasWorkspacePin(String workspaceId) =>
      _workspacePins.containsKey(workspaceId);

  /// Private workspaces currently hidden behind a PIN/biometric gate.
  List<Workspace> get lockedPrivateWorkspaces =>
      workspaces.where(isWorkspaceLocked).toList();

  /// Workspaces available in archive pickers (locked private ones stay hidden).
  List<Workspace> get visibleWorkspaces =>
      workspaces.where((w) => !isWorkspaceLocked(w)).toList();

  /// Documents that live in locked private workspaces (never shown in lists).
  List<DocumentView> get hiddenPrivateViews =>
      views.where((v) => v.doc.isDeleted == 0 && !_viewVisible(v)).toList();

  // ---------------------------------------------------------------------------
  // Private workspaces (PIN / biometrics)
  // ---------------------------------------------------------------------------

  File get _workspacePinsFile =>
      File(p.join(vaultDir.path, 'private_workspaces.json'));

  Map<String, Map<String, String>> _loadWorkspacePins() {
    try {
      final f = _workspacePinsFile;
      if (!f.existsSync()) return {};
      final decoded = jsonDecode(f.readAsStringSync());
      if (decoded is! Map) return {};
      final out = <String, Map<String, String>>{};
      decoded.forEach((k, v) {
        if (v is Map && v['salt'] != null && v['hash'] != null) {
          out[k.toString()] = {
            'salt': v['salt'].toString(),
            'hash': v['hash'].toString(),
          };
        }
      });
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveWorkspacePins() async {
    try {
      await _workspacePinsFile.writeAsString(
        jsonEncode(_workspacePins),
        flush: true,
      );
    } catch (_) {}
  }

  static Future<String> _derivePinHash(String pin, List<int> salt) async {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 120000,
      bits: 256,
    );
    final key = await pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(pin)),
      nonce: salt,
    );
    final bytes = await key.extractBytes();
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static List<int> _decodeBase64(String raw) => base64Decode(raw);

  /// Sets or replaces the device-local PIN for a private workspace. Only a
  /// salted PBKDF2 hash is stored (`vault/private_workspaces.json`), never the
  /// PIN itself, and the PIN is not synced between devices.
  Future<void> setWorkspacePin(String workspaceId, String pin) async {
    final value = pin.trim();
    if (value.length < 4)
      throw StateError('PIN-код должен содержать не менее 4 символов.');
    final salt = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    final saltB64 = base64Encode(salt);
    final hash = await _derivePinHash(value, salt);
    _workspacePins[workspaceId] = {'salt': saltB64, 'hash': hash};
    await _saveWorkspacePins();
    notifyListeners();
  }

  Future<void> clearWorkspacePin(String workspaceId) async {
    _workspacePins.remove(workspaceId);
    await _saveWorkspacePins();
    notifyListeners();
  }

  /// Turns the private flag on/off. When enabling, a non-empty [pin] is hashed
  /// and stored; without a PIN biometrics must be enabled.
  Future<void> setWorkspacePrivacy(
    Workspace workspace, {
    required bool isPrivate,
    String? pin,
  }) async {
    final trimmed = pin?.trim() ?? '';
    if (isPrivate) {
      if (trimmed.isNotEmpty) {
        await setWorkspacePin(workspace.id, trimmed);
      } else if (!_workspacePins.containsKey(workspace.id) &&
          !biometricsEnabled) {
        throw StateError(
          'Задайте PIN-код для приватного пространства (не короче 4 символов) или включите биометрию.',
        );
      }
      await repo.updateWorkspace(workspace.id, isPrivate: true);
      _unlockedPrivateWorkspaces.remove(workspace.id);
    } else {
      await repo.updateWorkspace(workspace.id, isPrivate: false);
      _workspacePins.remove(workspace.id);
      await _saveWorkspacePins();
      _unlockedPrivateWorkspaces.remove(workspace.id);
    }
    await refresh();
  }

  /// Unlocks a private workspace for the current session. Returns an error
  /// message on failure or `null` on success.
  Future<String?> unlockPrivateWorkspace(
    String workspaceId, {
    String? pin,
  }) async {
    final record = _workspacePins[workspaceId];
    if (record != null) {
      final value = pin?.trim() ?? '';
      if (value.isEmpty) return 'Введите PIN-код пространства.';
      try {
        final hash = await _derivePinHash(
          value,
          _decodeBase64(record['salt']!),
        );
        if (hash != record['hash']) return 'Неверный PIN-код.';
      } catch (_) {
        return 'Не удалось проверить PIN-код.';
      }
    } else {
      if (!biometricsEnabled) {
        return 'Для этого пространства не задан PIN-код. Задайте его в настройках.';
      }
      if (!biometricsAvailable)
        return 'Биометрия недоступна на этом устройстве — задайте PIN-код в настройках.';
      final ok = await _promptBiometrics(
        'Подтвердите личность, чтобы открыть приватное пространство',
      );
      if (!ok) return 'Биометрическая проверка не пройдена.';
    }
    _unlockedPrivateWorkspaces.add(workspaceId);
    await refresh();
    return null;
  }

  void lockPrivateWorkspace(String workspaceId) {
    _unlockedPrivateWorkspaces.remove(workspaceId);
    notifyListeners();
    unawaited(refresh());
  }

  void lockAllPrivateWorkspaces() {
    _unlockedPrivateWorkspaces.clear();
    notifyListeners();
    unawaited(refresh());
  }

  List<Attachment> attachmentsFor(String docId) =>
      _allAttachments
          .where((a) => a.documentId == docId && a.isDeleted == 0)
          .toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  /// Attachments belonging to documents visible in the current session
  /// (locked private workspaces excluded), used for change signatures/UI.
  List<Attachment> get visibleAttachments {
    final ids = visibleViews.map((v) => v.id).toSet();
    return _allAttachments
        .where((a) => a.isDeleted == 0 && ids.contains(a.documentId))
        .toList();
  }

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
    final list = await (repository.db.select(
      repository.db.attachments,
    )..where((t) => t.sha256Hash.equals(sha) & t.isDeleted.equals(0))).get();
    final out = <Attachment>[];
    for (final a in list) {
      final v = await repository.loadView(a.documentId);
      if (v != null && v.doc.isDeleted == 0 && _viewVisible(v)) out.add(a);
    }
    return out;
  }

  /// True when identical bytes exist only in locked private workspaces; such
  /// hidden rows must never reveal their titles or block a visible import.
  Future<bool> _hasHiddenDuplicateSha(String sha) async {
    final repository = _repo;
    if (repository == null) return false;
    final list = await (repository.db.select(
      repository.db.attachments,
    )..where((t) => t.sha256Hash.equals(sha) & t.isDeleted.equals(0))).get();
    for (final a in list) {
      final v = await repository.loadView(a.documentId);
      if (v != null && v.doc.isDeleted == 0 && !_viewVisible(v)) return true;
    }
    return false;
  }

  List<DocumentView> search(String query, {int limit = 12}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final tokens = q.split(RegExp(r'\s+'));
    final out = <DocumentView>[];
    for (final v in visibleViews) {
      if (v.doc.isDeleted != 0 || v.isInbox) continue;
      final hay =
          '${v.title} ${v.doc.docNumber ?? ''} ${v.doc.ownerName ?? ''} ${v.doc.issuer ?? ''} ${v.doc.physicalLocation ?? ''} ${v.tagsLine}'
              .toLowerCase()
              .replaceAll('ё', 'е');
      if (tokens.every(hay.contains)) out.add(v);
      if (out.length >= limit) break;
    }
    return out;
  }

  /// Operator-aware full-text search (`status:`, `owner:`, `tag:`, `noproof:`,
  /// `due:<30d`, FTS over OCR text) used by the command palette and registry.
  Future<List<DocumentView>> runSearch(String query, {int limit = 30}) async {
    final repository = _repo;
    if (repository == null) return const [];
    final pool = visibleViews.where((v) => v.isInbox == false).toList();
    final filtered = await repository.filterViews(
      pool,
      DocumentFilter(query: query, includeDone: true, includeArchived: true),
    );
    final exact = filtered.where((v) => v.doc.isDeleted == 0).toList();
    if (exact.length >= 3 || query.contains(':') || query.trim().length < 3) {
      return exact.take(limit).toList();
    }
    final seen = exact.map((v) => v.id).toSet();
    final byId = {for (final v in pool) v.id: v};
    final fuzzy = await searchFuzzyDocuments(query, limit: limit);
    for (final hit in fuzzy) {
      if (seen.add(hit.documentId)) {
        final v = byId[hit.documentId];
        if (v != null && v.doc.isDeleted == 0) exact.add(v);
      }
    }
    return exact.take(limit).toList();
  }

  /// Fuzzy BM25 + Russian stemmer + Levenshtein search over visible documents
  /// (compensates for OCR typos and matches `ASN-xxxx`).
  Future<List<FuzzySearchHit>> searchFuzzyDocuments(
    String query, {
    int limit = 15,
  }) async {
    if (!isUnlocked || query.trim().isEmpty) return const [];
    final docs = <FuzzySearchDocument>[];
    for (final v in visibleViews.take(120)) {
      if (v.doc.isDeleted != 0) continue;
      final parts = <String>[];
      for (final a in v.attachments.take(4)) {
        final t = (await repo.readOcrText(a) ?? '').trim();
        if (t.isNotEmpty) parts.add(t);
      }
      docs.add(
        FuzzySearchDocument(
          id: v.id,
          title: v.doc.title,
          asnNumber: v.doc.asnNumber,
          metadata:
              '${v.doc.docNumber ?? ''} ${v.doc.issuer ?? ''} ${v.doc.category ?? ''} ${v.doc.inventoryCode ?? ''}',
          pages: parts.isEmpty ? const [] : parts.join('\f').split('\f'),
        ),
      );
    }
    return FuzzyBm25Index.build(docs).search(query.trim(), limit: limit);
  }

  // ---------------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------------

  Future<void> updateSettings(
    void Function(AppSettings s) mutate, {
    bool reschedule = false,
  }) async {
    final autoUpdateWas = settings.autoUpdateEnabled;
    final autoUpdateFolderWas = settings.autoUpdateFolder;
    final autoInstallWas = settings.autoUpdateAutoInstall;
    final autoUpdateOnlineWas = settings.autoUpdateOnlineEnabled;
    final autoUpdateMirrorWas = settings.autoUpdateMirrorUrl;
    final trashRetentionWas = settings.trashRetentionDays;
    mutate(settings);
    _settingsWritesPending++;
    final write = _settingsWriteQueue
        .then((_) => settings.save(settingsFile))
        .whenComplete(() => _settingsWritesPending--);
    _settingsWriteQueue = write.catchError((_) {});
    await write;
    notifyListeners();
    unawaited(applyDesktopSettings());
    if (isUnlocked) {
      _armWatchFolder();
      _autoRouterEngine?.configureThresholds(
        high: settings.routingHighThreshold,
        medium: settings.routingMediumThreshold,
      );
      if (settings.autoArchiveAfterDays > 0) {
        unawaited(autoArchiveClosedDocuments());
      }
      if (settings.trashRetentionDays != trashRetentionWas &&
          settings.trashRetentionDays > 0) {
        unawaited(() async {
          try {
            final purged = await repo.purgeExpiredTrash(
              olderThanDays: settings.trashRetentionDays,
            );
            if (purged > 0) await refresh();
          } catch (_) {}
        }());
      }
      unawaited(runArchiveCacheMaintenance());
      if (settings.autoUpdateEnabled != autoUpdateWas ||
          settings.autoUpdateFolder != autoUpdateFolderWas ||
          settings.autoUpdateAutoInstall != autoInstallWas ||
          settings.autoUpdateOnlineEnabled != autoUpdateOnlineWas ||
          settings.autoUpdateMirrorUrl != autoUpdateMirrorWas) {
        if (!settings.autoUpdateEnabled) {
          availableUpdate = null;
          updateCheck = null;
        }
        _armAutoUpdate();
      }
    }
    if (reschedule) {
      await refreshNotifications();
    }
  }

  Future<void> applyDesktopSettings() async {
    unawaited(SecureScreen.setEnabled(settings.secureScreen));
    final desktop = DesktopService.instance;
    if (!desktop.isDesktop) return;
    await desktop.setTrayEnabled(settings.trayEnabled);
    await desktop.setMinimizeToTray(
      settings.trayEnabled && settings.minimizeToTray,
    );
    // Always intercept window close so tunnel/server/vault/temp cleanup runs.
    await desktop.setPreventClose(true);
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
      visibleViews,
      now: DateTime.now(),
      reminderDaysBefore: settings.reminderDaysBefore,
      digestEnabled: settings.dailyDigestEnabled,
      digestHour: settings.digestHour,
      digestMinute: settings.digestMinute,
      quietHoursEnabled: settings.quietHoursEnabled,
      quietStartHour: settings.quietStartHour,
      quietEndHour: settings.quietEndHour,
      calendar: calendar,
      hideNotificationTitles: settings.hideNotificationTitles,
      snoozedUntil: reminderSnoozes,
    );
    notificationPlan = plan;
    _armSnoozeTimer();
    unawaited(_maybeSendTelegramAlerts(plan));
    try {
      await NotificationService.instance.updateHomeWidget(plan);
    } catch (_) {}
    if (!settings.notificationsEnabled) {
      await NotificationService.instance.cancelAll();
      notificationsScheduled = 0;
      _notificationPlanSignature = null;
      notifyListeners();
      await _updateTraySummary(null);
      return;
    }
    final signature = _planSignature(plan);
    if (_notificationPlanSignature != signature ||
        notificationsScheduled <= 0) {
      notificationsScheduled = await NotificationService.instance.applyPlan(
        plan,
      );
      _notificationPlanSignature = signature;
    }
    await NotificationService.instance.maybeShowUrgent(plan);
    notifyListeners();
    await _updateTraySummary(plan);
  }

  static String _planSignature(NotificationPlan plan) =>
      '${plan.items.map((i) => '${i.id}@${i.at.millisecondsSinceEpoch}:${i.payload}').join('|')}|${plan.overdue}/${plan.critical}/${plan.warning}/${plan.overdueCustody}';

  Future<void> _updateTraySummary(NotificationPlan? plan) async {
    try {
      await DesktopService.instance.updateTrayStatus(
        unlocked: isUnlocked,
        summary: plan?.urgentSummary,
      );
    } catch (_) {}
  }

  Future<void> sendTestNotification() async {
    await NotificationService.instance.requestPermissions();
    await NotificationService.instance.showTest();
  }

  /// Handles Android inline notification actions (`snooze`, `in_work`).
  Future<void> handleNotificationAction(
    String actionId,
    String? payload,
  ) async {
    if (actionId == 'snooze') {
      await NotificationService.instance.snooze(payload);
      return;
    }
    if (actionId == 'in_work' &&
        payload != null &&
        payload.startsWith('docradar://doc/')) {
      if (!isUnlocked) {
        _pendingDeepLink = payload;
        return;
      }
      final id = payload.substring('docradar://doc/'.length).split('?').first;
      final repo = _repo;
      if (repo == null) return;
      try {
        await repo.markinWork(id);
        await refresh();
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------------------------
  // Import & OCR
  // ---------------------------------------------------------------------------

  static String titleFromFilename(String filename) {
    var base = p
        .basenameWithoutExtension(filename)
        .replaceAll(RegExp(r'[_]+'), ' ')
        .trim();
    base = base.replaceAll(RegExp(r'\s+'), ' ');
    if (base.isEmpty) return 'Документ из входящих';
    if (base.length > 90) base = base.substring(0, 90);
    return base[0].toUpperCase() + base.substring(1);
  }

  static bool _isEmlFile(File file) =>
      p.basename(file.path).toLowerCase().endsWith('.eml');

  static bool _isSignatureFile(File file) =>
      ExportService.isSignatureFilename(p.basename(file.path));

  /// Imports files into the Inbox (or directly into the registry). Each file is
  /// stored as an encrypted attachment, hashed for duplicate detection and,
  /// when possible, OCR'd to pre-fill card fields. `.eml` creates a
  /// `correspondence` card with MIME attachments; `.sig`/`.p7s` pairs are
  /// linked to their parent attachment (role `signature`).
  Future<List<ImportItemResult>> importFiles(
    List<File> files, {
    bool toInbox = true,
    String? workspaceId,
    Future<DuplicateResolutionAction> Function({
      required String filename,
      required String existingTitle,
      required String existingFolderPath,
    })?
    onDuplicate,
  }) async {
    if (!isUnlocked || files.isEmpty) return const [];
    importing = true;
    cancelRequested = false;
    final results = List<ImportItemResult?>.filled(files.length, null);
    final docIdByFilename = <String, String>{};
    _setBusy(true, 'Обработка файлов: 0 из ${files.length}');
    try {
      var processed = 0;
      Future<ImportItemResult> importOne(
        int i,
        File file, {
        String? targetDocumentId,
        String? parentAttachmentId,
        String? roleOverride,
        bool skipOcr = false,
      }) async {
        final name = p.basename(file.path);
        busyLabel =
            'Обработка файлов: ${processed + 1} из ${files.length} · $name';
        progress = processed / files.length;
        notifyListeners();
        return _importSingle(
          file,
          toInbox: toInbox,
          workspaceId: workspaceId,
          baseProgress: processed / files.length,
          span: 1 / files.length,
          targetDocumentId: targetDocumentId,
          parentAttachmentId: parentAttachmentId,
          roleOverride: roleOverride,
          skipOcr: skipOcr,
          onDuplicate: onDuplicate,
        );
      }

      // Pass 1: regular files and .eml messages (parents before signatures).
      for (var i = 0; i < files.length; i++) {
        final file = files[i];
        final name = p.basename(file.path);
        if (_isSignatureFile(file)) continue;
        processed++;
        if (cancelRequested) {
          results[i] = ImportItemResult(
            filename: name,
            status: 'cancelled',
            message: 'Импорт отменён.',
          );
          continue;
        }
        try {
          final item = _isEmlFile(file)
              ? await _importEml(
                  file,
                  toInbox: toInbox,
                  workspaceId: workspaceId,
                  baseProgress: processed / files.length,
                  span: 1 / files.length,
                )
              : await importOne(i, file);
          results[i] = item;
          final docId = item.documentId ?? item.existingDocumentId;
          if (docId != null) docIdByFilename[name.toLowerCase()] = docId;
        } catch (e) {
          SafeLog.warn('Import failed: ${e.runtimeType}', name: 'import');
          results[i] = ImportItemResult(
            filename: name,
            status: 'failed',
            message: _friendlyError(e),
          );
        }
      }

      // Pass 2: .sig / .p7s files attach to their parent document.
      for (var i = 0; i < files.length; i++) {
        final file = files[i];
        if (!_isSignatureFile(file)) continue;
        final name = p.basename(file.path);
        processed++;
        if (cancelRequested) {
          results[i] = ImportItemResult(
            filename: name,
            status: 'cancelled',
            message: 'Импорт отменён.',
          );
          continue;
        }
        try {
          final baseName = ExportService.signatureParentName(name)
              .toLowerCase();
          String? targetDocId =
              docIdByFilename[baseName] ??
              docIdByFilename['${p.basenameWithoutExtension(baseName)}.pdf'];
          if (targetDocId == null) {
            final existingParent = await _findParentAttachmentByFilename(
              baseName,
            );
            targetDocId = existingParent?.documentId;
          }
          String? parentAttId;
          if (targetDocId != null) {
            parentAttId = await _findParentAttachmentId(targetDocId, baseName);
          }
          final item = await importOne(
            i,
            file,
            targetDocumentId: targetDocId,
            parentAttachmentId: parentAttId,
            roleOverride: 'signature',
            skipOcr: true,
          );
          results[i] = item;
          if (targetDocId != null && item.status == 'imported') {
            await _auditSignatureLink(targetDocId, name);
          }
        } catch (e) {
          SafeLog.warn(
            'Signature import failed: ${e.runtimeType}',
            name: 'import',
          );
          results[i] = ImportItemResult(
            filename: name,
            status: 'failed',
            message: _friendlyError(e),
          );
        }
      }
      await refresh();
      return [
        for (final r in results)
          r ??
              ImportItemResult(
                filename: '',
                status: 'failed',
                message: 'Не обработан.',
              ),
      ];
    } finally {
      importing = false;
      _setBusy(false);
    }
  }

  Future<void> _auditSignatureLink(String docId, String filename) async {
    try {
      await repo.patchDocument(
        docId,
        const DocumentsCompanion(),
        auditEvent: 'signature_linked',
        auditPayload: {'filename': filename},
      );
    } catch (_) {}
  }

  Future<({String documentId, String attachmentId})?>
  _findParentAttachmentByFilename(String baseName) async {
    final atts = await repo.db.select(repo.db.attachments).get();
    final visibleDocs = <String, bool>{};
    Future<bool> visibleFor(String docId) async {
      final known = visibleDocs[docId];
      if (known != null) return known;
      final v = await repo.loadView(docId);
      final ok = v != null && v.doc.isDeleted == 0 && _viewVisible(v);
      visibleDocs[docId] = ok;
      return ok;
    }

    final lower = baseName.toLowerCase();
    for (final a in atts) {
      if (a.isDeleted != 0) continue;
      if (a.role == 'signature') continue;
      if (a.originalFilename.toLowerCase() == lower &&
          await visibleFor(a.documentId)) {
        return (documentId: a.documentId, attachmentId: a.id);
      }
    }
    // Fallback: compare without extension (dogovor.sig -> dogovor.pdf/docx).
    final stem = p.basenameWithoutExtension(baseName).toLowerCase();
    for (final a in atts) {
      if (a.isDeleted != 0 || a.role == 'signature') continue;
      if (p.basenameWithoutExtension(a.originalFilename).toLowerCase() ==
              stem &&
          await visibleFor(a.documentId)) {
        return (documentId: a.documentId, attachmentId: a.id);
      }
    }
    return null;
  }

  Future<String?> _findParentAttachmentId(String docId, String baseName) async {
    final atts = await (repo.db.select(
      repo.db.attachments,
    )..where((t) => t.documentId.equals(docId) & t.isDeleted.equals(0))).get();
    final lower = baseName.toLowerCase();
    for (final a in atts) {
      if (a.role == 'signature') continue;
      if (a.originalFilename.toLowerCase() == lower) return a.id;
    }
    final stem = p.basenameWithoutExtension(baseName).toLowerCase();
    for (final a in atts) {
      if (a.role == 'signature') continue;
      if (p.basenameWithoutExtension(a.originalFilename).toLowerCase() ==
          stem) {
        return a.id;
      }
    }
    // Never attach a signature to an unrelated file by guessing.
    return null;
  }

  /// Imports a `.eml` message as a `correspondence` card: From → issuer,
  /// Date → issue date, Subject → title, text body → notes, and every MIME
  /// attachment is stored encrypted (signatures linked to their parent) and
  /// queued for OCR when auto-OCR is enabled.
  Future<ImportItemResult> _importEml(
    File file, {
    required bool toInbox,
    String? workspaceId,
    required double baseProgress,
    required double span,
  }) async {
    final name = p.basename(file.path);
    final repository = repo;
    final msg = await EmlParser.parseFile(file);
    final fields = EmlParser.toDocumentFields(msg);
    final title = (fields['title'] as String?) ?? 'Письмо без темы';
    // Skip a repeated import of the same .eml (same subject/from/body).
    try {
      final existingRows =
          await (repository.db.select(repository.db.documents)..where(
                (t) =>
                    t.isDeleted.equals(0) &
                    t.docType.equals('correspondence') &
                    t.title.equals(title),
              ))
              .get();
      for (final row in existingRows) {
        if ((row.issuer ?? '') == ((fields['issuer'] as String?) ?? '') &&
            (row.notes ?? '') == ((fields['notes'] as String?) ?? '')) {
          return ImportItemResult(
            filename: name,
            status: 'duplicate',
            message: 'Это письмо уже импортировано в «${row.title}».',
            existingDocumentId: row.id,
          );
        }
      }
    } catch (_) {}
    final created = await repository.createDocument(
      DocumentDraft(
        workspaceId: workspaceId,
        docType: 'correspondence',
        title: title,
        issuer: (fields['issuer'] as String?) ?? '',
        issueDate: fields['issueDate'] as DateTime?,
        notes: (fields['notes'] as String?) ?? '',
        isInbox: toInbox,
      ),
      isInbox: toInbox,
    );
    final added = <({Attachment attachment, String filename})>[];
    final sigs = <EmlAttachment>[];
    for (final att in msg.attachments) {
      if (att.isSignature || ExportService.isSignatureFilename(att.filename)) {
        sigs.add(att);
        continue;
      }
      final res = await repository.addAttachmentBytes(
        created.id,
        att.bytes,
        filename: att.filename,
        mimeType: att.mimeType,
        role: 'primary',
      );
      final stored = res.attachment;
      if (stored != null)
        added.add((attachment: stored, filename: att.filename));
    }
    for (final sig in sigs) {
      final base = ExportService.signatureParentName(sig.filename)
          .toLowerCase();
      String? parentId;
      for (final a in added) {
        if (a.filename.toLowerCase() == base) {
          parentId = a.attachment.id;
          break;
        }
      }
      await repository.addAttachmentBytes(
        created.id,
        sig.bytes,
        filename: sig.filename,
        mimeType: sig.mimeType,
        role: 'signature',
        parentAttachmentId: parentId,
      );
    }
    if (settings.ocrAutoOnImport && added.isNotEmpty) {
      final store = blobs;
      for (final entry in added) {
        if (cancelRequested) break;
        File? tmp;
        try {
          tmp = await store?.decryptToTemp(
            entry.attachment.blobUuid,
            repository.dek,
            filename: entry.filename,
            expectedSha256: entry.attachment.sha256Hash,
          );
          if (tmp == null) continue;
          final outcome = await ocr.recognizeFile(
            tmp,
            filename: entry.filename,
            mimeType: entry.attachment.mimeType,
            options: settings.ocrOptions,
            isCancelled: () => cancelRequested,
          );
          await repository.updateAttachmentOcr(
            entry.attachment.id,
            ocrText: outcome.text,
            qualityScore: outcome.qualityScore,
            status: outcome.dbStatus,
            pageCount: outcome.pageCount > 0 ? outcome.pageCount : 1,
          );
          if (outcome.text.trim().isNotEmpty) {
            final suggestions = OcrFieldParser(calendar: calendar)
                .parse(outcome.text, today: repository.today);
            await _applySuggestions(
              created.id,
              suggestions,
              fallbackTitle: title,
              onlyIfInbox: toInbox,
            );
          }
          if (store != null) store.deleteTempFile(tmp);
          tmp = null;
        } catch (e) {
          SafeLog.warn(
            'EML attachment OCR failed: ${e.runtimeType}',
            name: 'import',
          );
          try {
            await repository.updateAttachmentOcr(
              entry.attachment.id,
              ocrText: '',
              qualityScore: 0,
              status: 'failed',
            );
          } catch (_) {}
        } finally {
          if (tmp != null) {
            try {
              if (tmp.existsSync()) tmp.deleteSync();
            } catch (_) {}
          }
        }
      }
    }
    await _autoRouteIfEnabled(created.id);
    final sigCount = sigs.length;
    final attCount = added.length;
    return ImportItemResult(
      filename: name,
      status: 'imported',
      message:
          'Письмо импортировано: вложений $attCount${sigCount > 0 ? ', подписей ЭЦП $sigCount' : ''}.',
      documentId: created.id,
    );
  }

  Future<ImportItemResult> _importSingle(
    File file, {
    required bool toInbox,
    String? workspaceId,
    required double baseProgress,
    required double span,
    String? targetDocumentId,
    String? parentAttachmentId,
    String? roleOverride,
    bool skipOcr = false,
    Future<DuplicateResolutionAction> Function({
      required String filename,
      required String existingTitle,
      required String existingFolderPath,
    })?
    onDuplicate,
  }) async {
    final name = p.basename(file.path);
    final mime = VaultRepository.guessMimeType(name);
    final sha = await VaultRepository.hashFile(file);
    final existing = await attachmentsBySha(sha);
    final repository = repo;
    final title = titleFromFilename(name);
    final role = roleOverride ?? 'primary';
    var allowDuplicate = false;
    if (existing.isNotEmpty && role != 'signature') {
      final dup = existing.first;
      final dupView = viewById(dup.documentId);
      final dupTitle = dupView?.title ?? 'другом документе';
      final dupFolder = archiveFolderPath(dupView?.doc.folderId) ?? '';
      if (onDuplicate != null) {
        final action = await onDuplicate(
          filename: name,
          existingTitle: dupTitle,
          existingFolderPath: dupFolder,
        );
        if (action == DuplicateResolutionAction.openExisting) {
          return ImportItemResult(
            filename: name,
            status: 'open_existing',
            message: 'Открыт существующий документ «$dupTitle».',
            existingDocumentId: dup.documentId,
          );
        }
        if (action == DuplicateResolutionAction.addAnyway) {
          allowDuplicate = true;
        } else {
          return ImportItemResult(
            filename: name,
            status: 'duplicate',
            message: 'Точный дубликат уже есть в документе «$dupTitle».',
            existingDocumentId: dup.documentId,
          );
        }
      } else {
        return ImportItemResult(
          filename: name,
          status: 'duplicate',
          message: 'Точный дубликат уже есть в документе «$dupTitle».',
          existingDocumentId: dup.documentId,
        );
      }
    }
    final hiddenDuplicate =
        !allowDuplicate &&
        role != 'signature' &&
        existing.isEmpty &&
        await _hasHiddenDuplicateSha(sha);
    DocumentView? created;
    DocumentView? targetView;
    if (targetDocumentId != null) {
      targetView = await repository.loadView(targetDocumentId);
      if (targetView == null ||
          targetView.doc.isDeleted != 0 ||
          isWorkspaceLocked(targetView.workspace)) {
        throw StateError('Документ для подписи недоступен.');
      }
    } else {
      created = await repository.createDocument(
        DocumentDraft(
          workspaceId: workspaceId,
          docType: 'standard',
          title: title,
          isInbox: toInbox,
        ),
        isInbox: toInbox,
      );
    }
    final docId = targetDocumentId ?? created!.id;
    final res = await repository.addAttachmentFile(
      docId,
      file,
      filename: name,
      mimeType: mime,
      role: role,
      parentAttachmentId: parentAttachmentId,
      skipDuplicateCheck: hiddenDuplicate || allowDuplicate,
    );
    if (res.isDuplicate && res.duplicateAttachment != null) {
      if (created != null) await repository.purgeDocument(created.id);
      return ImportItemResult(
        filename: name,
        status: 'duplicate',
        message:
            'Точный дубликат уже есть в документе «${res.duplicateView?.title ?? 'реестре'}».',
        existingDocumentId: res.duplicateAttachment!.documentId,
      );
    }
    if (targetDocumentId != null) {
      return ImportItemResult(
        filename: name,
        status: 'imported',
        message: role == 'signature'
            ? 'Подпись ЭЦП прикреплена к документу «${targetView?.title ?? ''}».'
            : 'Файл добавлен к документу «${targetView?.title ?? ''}».',
        documentId: targetDocumentId,
      );
    }
    final att =
        res.attachment ??
        (await repository.loadView(created!.id))?.attachments.firstOrNull;
    if (att == null) {
      return ImportItemResult(
        filename: name,
        status: 'imported',
        message: 'Файл добавлен.',
        documentId: created!.id,
      );
    }
    if (skipOcr) {
      return ImportItemResult(
        filename: name,
        status: 'imported',
        message: role == 'signature'
            ? 'Файл ЭЦП сохранён в зашифрованном виде.'
            : 'Файл сохранён в зашифрованном виде.',
        documentId: created!.id,
        ocrStatus: 'pending',
      );
    }
    progress = baseProgress + span * 0.25;
    notifyListeners();

    OcrOutcome? outcome;
    OcrSuggestions? suggestions;
    if (settings.ocrAutoOnImport) {
      try {
        outcome = await ocr.recognizeFile(
          file,
          filename: name,
          mimeType: mime,
          options: settings.ocrOptions,
          onProgress: (pr) {
            progress = baseProgress + span * (0.25 + 0.7 * pr.fraction);
            busyLabel = '${pr.stage} · $name';
            notifyListeners();
          },
          isCancelled: () => cancelRequested,
        );
        final pageCount = outcome.pageCount > 0
            ? outcome.pageCount
            : (PdfRenderService.isImageMime(mime, name)
                  ? 1
                  : await PdfRenderService.pdfPageCount(
                      await file.readAsBytes(),
                    ));
        await repository.updateAttachmentOcr(
          att.id,
          ocrText: outcome.text,
          qualityScore: outcome.qualityScore,
          status: outcome.dbStatus,
          pageCount: pageCount > 0 ? pageCount : 1,
        );
        if (outcome.text.trim().isNotEmpty) {
          suggestions = OcrFieldParser(calendar: calendar)
              .parse(outcome.text, today: repository.today);
          await _applySuggestions(
            docId,
            suggestions,
            fallbackTitle: title,
            onlyIfInbox: toInbox,
          );
          await _autoRouteIfEnabled(docId);
        }
      } catch (e) {
        SafeLog.warn(
          'OCR during import failed: ${e.runtimeType}',
          name: 'import',
        );
        try {
          await repository.updateAttachmentOcr(
            att.id,
            ocrText: '',
            qualityScore: 0,
            status: 'failed',
          );
        } catch (_) {}
      }
    }
    final msg = !settings.ocrAutoOnImport
        ? 'Файл сохранён. OCR отложен — запустите очередь распознавания.'
        : switch (outcome?.status) {
            OcrStatus.done =>
              (outcome!.usedTextLayer
                      ? 'Текст извлечён из PDF · качество ${outcome.qualityScore}%'
                      : 'Распознано офлайн · качество ${outcome.qualityScore}%') +
                  (outcome.engineMessage != null
                      ? ' · ${outcome.engineMessage}'
                      : ''),
            OcrStatus.lowQuality =>
              'Низкое качество скана: проверьте поля вручную (${outcome!.qualityScore}%).${outcome.engineMessage != null ? ' ${outcome.engineMessage}' : ''}',
            OcrStatus.empty =>
              'Текст не обнаружен — заполните поля вручную.${outcome?.engineMessage != null ? ' ${outcome!.engineMessage}' : ''}',
            OcrStatus.engineUnavailable =>
              outcome?.engineMessage ??
                  'Движок OCR недоступен на этом устройстве.',
            OcrStatus.failed =>
              outcome?.engineMessage ?? 'Не удалось распознать файл.',
            OcrStatus.cancelled => 'Распознавание отменено.',
            null => 'Файл сохранён в зашифрованном виде.',
          };
    return ImportItemResult(
      filename: name,
      status: 'imported',
      message: msg,
      documentId: docId,
      ocrStatus: settings.ocrAutoOnImport ? outcome?.dbStatus : 'pending',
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
    String pick(String? suggested, String? old) =>
        (old ?? '').trim().isNotEmpty ? old! : (suggested ?? '');
    final docType =
        (existing.docType == 'standard' && s.suggestedDocType != null)
        ? s.suggestedDocType!
        : existing.docType;
    final due = msToDate(existing.dueDate) ?? s.dueDate;
    final issue = msToDate(existing.issueDate) ?? s.issueDate;
    final nextDeadlineMode =
        existing.deadlineMode == 'calendar' && s.deadlineMode == 'workdays'
        ? 'workdays'
        : existing.deadlineMode;
    final nextWorkdaysCount = existing.workdaysCount ?? s.workdaysCount;
    final fillAmount = existing.estimatedCost == null && s.amount != null;
    final nextCurrency = fillAmount && s.currency != null
        ? s.currency!
        : existing.currency;
    final extraFields = <String, Object?>{
      if (s.inn != null) 'inn': s.inn,
      if (s.ogrn != null) 'ogrn': s.ogrn,
      if (s.kpp != null) 'kpp': s.kpp,
      if (s.snils != null) 'snils': s.snils,
      if (s.birthDate != null) 'birth_date': formatDate(s.birthDate!),
      if (s.bik != null) 'bik': s.bik,
      if (s.bankAccount != null) 'bank_account': s.bankAccount,
      if (s.vin != null) 'vin': s.vin,
      if (s.vehiclePlate != null) 'vehicle_plate': s.vehiclePlate,
      if (s.passportSeriesNumber != null) 'passport': s.passportSeriesNumber,
      if (s.counterparty != null) 'counterparty': s.counterparty,
      if (s.address != null) 'address': s.address,
      if (s.phone != null) 'phone': s.phone,
      if (s.email != null) 'email': s.email,
      if (s.vehicleModel != null) 'vehicle_model': s.vehicleModel,
      if (s.policyNumber != null) 'policy_number': s.policyNumber,
      if (s.cadastralNumber != null) 'cadastral_number': s.cadastralNumber,
      if (s.caseNumber != null) 'case_number': s.caseNumber,
      if (s.periodStart != null) 'period_start': formatDate(s.periodStart!),
      if (s.periodEnd != null) 'period_end': formatDate(s.periodEnd!),
      if (s.signatory != null) 'signatory': s.signatory,
      if (s.vatRate != null)
        'vat_rate': s.vatRate == s.vatRate!.roundToDouble()
            ? '${s.vatRate!.round()}%'
            : '${s.vatRate!.toStringAsFixed(1)}%',
      if (s.vatAmount != null)
        'vat_amount': OcrFieldParser.formatMoney(s.vatAmount!, s.currency),
      if (s.suggestedTemplateId != null) 'template_id': s.suggestedTemplateId,
    };
    final mergedCustomFields = _mergeCustomFields(
      existing.customFieldsJson,
      extraFields,
    );
    final customFieldsChanged =
        extraFields.isNotEmpty &&
        mergedCustomFields != existing.customFieldsJson;
    final autoTitle = () {
      final t = existing.title.trim();
      if (t.isEmpty) return true;
      if (fallbackTitle.isNotEmpty && t == fallbackTitle) return true;
      if (RegExp(
        r'\.(pdf|jpe?g|png|tiff?|webp|bmp|gif|txt|md|csv|docx?|xlsx?)$',
        caseSensitive: false,
      ).hasMatch(t)) {
        return true;
      }
      return current.attachments.any(
        (a) => a.isDeleted == 0 && titleFromFilename(a.originalFilename) == t,
      );
    }();
    final applyTitle = (s.title ?? '').trim().isNotEmpty && autoTitle;
    final changes = DocumentsCompanion(
      title: d.Value(applyTitle ? s.title!.trim() : existing.title),
      docNumber: d.Value(_emptyToNull(pick(s.docNumber, existing.docNumber))),
      issuer: d.Value(_emptyToNull(pick(s.issuer, existing.issuer))),
      ownerName: d.Value(_emptyToNull(pick(s.ownerName, existing.ownerName))),
      category: d.Value(
        _emptyToNull(pick(s.suggestedCategory, existing.category)),
      ),
      docType: d.Value(docType),
      issueDate: d.Value(issue == null ? null : dateToMs(issue)),
      dueDate: d.Value(due == null ? null : dateToMs(due)),
      deadlineMode: d.Value(nextDeadlineMode),
      workdaysCount: d.Value(nextWorkdaysCount),
      estimatedCost: d.Value(fillAmount ? s.amount : existing.estimatedCost),
      currency: d.Value(nextCurrency),
      costAmount: d.Value(fillAmount ? s.amount : existing.estimatedCost),
      costCurrency: d.Value(nextCurrency),
      customFieldsJson: d.Value(mergedCustomFields),
    );
    final hasChanges =
        (changes.title.present && changes.title.value != existing.title) ||
        (s.docNumber != null && (existing.docNumber ?? '').trim().isEmpty) ||
        (s.issuer != null && (existing.issuer ?? '').trim().isEmpty) ||
        (s.ownerName != null && (existing.ownerName ?? '').trim().isEmpty) ||
        (s.suggestedCategory != null &&
            (existing.category ?? '').trim().isEmpty) ||
        docType != existing.docType ||
        (issue != null && existing.issueDate == null) ||
        (due != null && existing.dueDate == null) ||
        nextDeadlineMode != existing.deadlineMode ||
        nextWorkdaysCount != existing.workdaysCount ||
        (fillAmount && existing.estimatedCost != s.amount) ||
        nextCurrency != existing.currency ||
        customFieldsChanged;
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
  /// folder and always deleting the temp file afterwards). If the new pass
  /// returns no text while the attachment already has saved OCR text, the old
  /// text/status/quality are preserved.
  Future<OcrJobOutcome?> runOcrForAttachment(
    String attachmentId, {
    bool autoRoute = true,
    bool Function()? isCancelled,
  }) async {
    if (!isUnlocked) return null;
    final repository = repo;
    Attachment? att = _allAttachments
        .where((a) => a.id == attachmentId)
        .firstOrNull;
    if (att == null) {
      // A freshly attached file is not in the cached list until the debounced
      // refresh completes; read it directly so OCR during add-attachment works.
      try {
        final rows = await repository.db
            .select(repository.db.attachments)
            .get();
        att = rows
            .where((a) => a.id == attachmentId && a.isDeleted == 0)
            .firstOrNull;
      } catch (_) {
        att = null;
      }
    }
    final target = att;
    if (target == null) return null;
    // Never OCR attachments of deleted documents, locked private spaces or
    // documents under Legal Hold (attachments are immutable while locked).
    final targetView = viewById(target.documentId);
    if (targetView == null) return null;
    if (targetView.doc.isLocked == 1) {
      errorMessage = 'Документ под Legal Hold: повторное распознавание и изменение вложений запрещено.';
      notifyListeners();
      return null;
    }
    if (ocrRunningIds.isNotEmpty) {
      errorMessage = 'Распознавание уже выполняется. Дождитесь завершения или отмените текущую операцию.';
      return null;
    }
    ocrRunningIds.add(target.id);
    ocrProgressByAttachment[target.id] = 0;
    activeOcrAttachmentId = target.id;
    notifyListeners();
    File? tmp;
    try {
      tmp = await repository.blobs.decryptToTemp(
        target.blobUuid,
        repository.dek,
        filename: target.originalFilename,
        expectedSha256: target.sha256Hash,
      );
      final outcome = await ocr.recognizeFile(
        tmp,
        filename: target.originalFilename,
        mimeType: target.mimeType,
        options: settings.ocrOptions,
        onProgress: (pr) {
          ocrProgressByAttachment[target.id] = pr.fraction.clamp(0, 1);
          if (busy) {
            progress = pr.fraction;
            busyLabel = '${pr.stage} · ${target.originalFilename}';
          }
          notifyListeners();
        },
        isCancelled: () => cancelRequested || (isCancelled?.call() ?? false),
      );
      if (outcome.status == OcrStatus.cancelled) {
        return OcrJobOutcome(outcome: outcome, suggestions: null);
      }
      final oldText = await repository.readOcrText(target) ?? '';
      if (outcome.text.trim().isEmpty && oldText.trim().isNotEmpty) {
        final preserved = OcrOutcome(
          text: oldText,
          status: _ocrStatusFromDb(target.ocrStatus),
          qualityScore: target.ocrQualityScore ?? outcome.qualityScore,
          qualityReason: outcome.qualityReason,
          engineMessage:
              'Сохранён прежний текст OCR: новое распознавание не дало текста. ${outcome.engineMessage ?? ''}'
                  .trim(),
          pageCount: target.pageCount,
          pagesProcessed: outcome.pagesProcessed,
          meanConfidence: outcome.meanConfidence,
          pagesSkipped: outcome.pagesSkipped,
          retried: outcome.retried,
          preservedExistingText: true,
        );
        final suggestions = OcrFieldParser(calendar: calendar)
            .parse(oldText, today: repository.today);
        return OcrJobOutcome(outcome: preserved, suggestions: suggestions);
      }
      final pageCount = outcome.pageCount > 0
          ? outcome.pageCount
          : target.pageCount;
      // Always persist the terminal OCR status (including empty / failed /
      // unavailable) so the attachment never stays stuck in `pending` and the
      // background queue does not retry it forever.
      await repository.updateAttachmentOcr(
        target.id,
        ocrText: outcome.text,
        qualityScore: outcome.qualityScore,
        status: outcome.dbStatus,
        pageCount: pageCount,
      );
      OcrSuggestions? suggestions;
      if (outcome.text.trim().isNotEmpty) {
        suggestions = OcrFieldParser(calendar: calendar)
            .parse(outcome.text, today: repository.today);
      }
      if (autoRoute && outcome.text.trim().isNotEmpty) {
        await _autoRouteIfEnabled(target.documentId);
      }
      return OcrJobOutcome(outcome: outcome, suggestions: suggestions);
    } catch (e) {
      SafeLog.warn('OCR rerun failed: ${e.runtimeType}', name: 'ocr');
      errorMessage = _friendlyError(e);
      // Do not leave the attachment stuck in `pending` forever if decrypting
      // or launching OCR failed: mark it failed while preserving old text.
      try {
        final oldText = await repository.readOcrText(target) ?? '';
        await repository.updateAttachmentOcr(
          target.id,
          ocrText: oldText,
          qualityScore: target.ocrQualityScore ?? 0,
          status: 'failed',
          pageCount: target.pageCount,
        );
      } catch (_) {}
      return null;
    } finally {
      if (tmp != null) {
        try {
          repository.blobs.deleteTempFile(tmp);
        } catch (_) {}
      }
      ocrRunningIds.remove(target.id);
      ocrProgressByAttachment.remove(target.id);
      if (activeOcrAttachmentId == target.id) activeOcrAttachmentId = null;
      notifyListeners();
    }
  }

  static OcrStatus _ocrStatusFromDb(String status) => switch (status) {
    'low_quality' => OcrStatus.lowQuality,
    'empty' => OcrStatus.empty,
    'unavailable' => OcrStatus.engineUnavailable,
    'failed' => OcrStatus.failed,
    'cancelled' => OcrStatus.cancelled,
    _ => OcrStatus.done,
  };

  /// Saves operator-edited OCR text (recomputes heuristic quality and
  /// re-indexes full-text search through the repository).
  Future<OcrJobOutcome?> updateOcrTextManually(
    String attachmentId,
    String text,
  ) async {
    if (!isUnlocked) return null;
    final repository = repo;
    final att = _allAttachments.where((a) => a.id == attachmentId).firstOrNull;
    if (att == null) return null;
    final view = viewById(att.documentId);
    if (view == null) return null;
    if (view.doc.isLocked == 1) {
      errorMessage = 'Документ под Legal Hold: редактирование вложений и текста OCR запрещено.';
      notifyListeners();
      return null;
    }
    final normalized = OcrService.normalizeOcrText(text);
    final quality = const OcrQualityEvaluator().evaluate(
      text: normalized,
      textLayer: false,
    );
    final status = normalized.isEmpty
        ? OcrStatus.empty
        : (quality.isLow ? OcrStatus.lowQuality : OcrStatus.done);
    final outcome = OcrOutcome(
      text: normalized,
      status: status,
      qualityScore: normalized.isEmpty ? 0 : quality.score,
      qualityReason: quality.reason,
      engineMessage: 'Текст отредактирован вручную.',
      pageCount: att.pageCount,
      pagesProcessed: att.pageCount,
    );
    await repository.updateAttachmentOcr(
      att.id,
      ocrText: normalized,
      qualityScore: outcome.qualityScore,
      status: outcome.dbStatus,
      pageCount: att.pageCount,
    );
    final suggestions = normalized.isEmpty
        ? null
        : OcrFieldParser(calendar: calendar)
              .parse(normalized, today: repository.today);
    return OcrJobOutcome(outcome: outcome, suggestions: suggestions);
  }

  Future<String> ocrTextForAttachment(Attachment att) async {
    try {
      return (await repo.readOcrText(att)) ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Attachments whose OCR has not completed yet (pending, failed or
  /// cancelled) and whose encrypted blob is available locally.
  List<Attachment> get pendingOcrAttachments {
    final visibleIds = visibleViews.map((v) => v.id).toSet();
    return _allAttachments
        .where(
          (a) =>
              a.isDeleted == 0 &&
              a.localState == 'available' &&
              visibleIds.contains(a.documentId) &&
              const {'pending', 'failed', 'cancelled'}.contains(a.ocrStatus),
        )
        .toList();
  }

  /// Sequential background OCR pass over all [pendingOcrAttachments] (or only
  /// failed ones when [onlyFailed] is true). Returns honest counters; respects
  /// [cancelRequested].
  Future<OcrQueueSummary> runPendingOcrQueue({bool onlyFailed = false}) async {
    if (!isUnlocked || busy) {
      return OcrQueueSummary(remaining: pendingOcrAttachments.length);
    }
    var pending = pendingOcrAttachments;
    if (onlyFailed) {
      pending = pending.where((a) => a.ocrStatus == 'failed').toList();
    }
    if (pending.isEmpty) {
      final summary = OcrQueueSummary(remaining: pendingOcrAttachments.length);
      lastOcrSummary = summary;
      notifyListeners();
      return summary;
    }
    cancelRequested = false;
    _setBusy(true, 'Распознавание: 0 из ${pending.length}');
    var processed = 0;
    var recognized = 0;
    var lowQuality = 0;
    var empty = 0;
    var failed = 0;
    var unavailable = 0;
    var cancelled = 0;
    try {
      for (var i = 0; i < pending.length; i++) {
        if (cancelRequested) break;
        busyLabel =
            'Распознавание: ${i + 1} из ${pending.length} · ${pending[i].originalFilename}';
        progress = i / pending.length;
        notifyListeners();
        final job = await runOcrForAttachment(pending[i].id);
        if (job == null) {
          failed++;
          if (!isUnlocked) break;
          continue;
        }
        switch (job.outcome.status) {
          case OcrStatus.done:
            processed++;
            recognized++;
          case OcrStatus.lowQuality:
            processed++;
            lowQuality++;
          case OcrStatus.empty:
            processed++;
            empty++;
          case OcrStatus.engineUnavailable:
            processed++;
            unavailable++;
          case OcrStatus.failed:
            processed++;
            failed++;
          case OcrStatus.cancelled:
            cancelled++;
        }
        if (job.outcome.status == OcrStatus.cancelled) break;
        progress = (i + 1) / pending.length;
        notifyListeners();
      }
      if (cancelRequested && cancelled == 0 && processed < pending.length) {
        cancelled = 1;
      }
      await refresh();
      final summary = OcrQueueSummary(
        processed: processed,
        recognized: recognized,
        lowQuality: lowQuality,
        empty: empty,
        failed: failed,
        unavailable: unavailable,
        cancelled: cancelled,
        remaining: pendingOcrAttachments.length,
      );
      lastOcrSummary = summary;
      notifyListeners();
      return summary;
    } finally {
      _setBusy(false);
      notifyListeners();
    }
  }

  /// Backwards-compatible helper: returns the number of OCR attempts that
  /// were processed (use [runPendingOcrQueue] for detailed counters).
  Future<int> runPendingOcr() async {
    final summary = await runPendingOcrQueue();
    return summary.processed;
  }

  /// Returns a human-readable description of the active OCR engine backend.
  Future<String> ocrEngineDescription() async {
    try {
      return await ocr.describeEngine();
    } catch (_) {
      return ocrEngineAvailable ? 'OCR доступен' : 'OCR недоступен';
    }
  }

  // ---------------------------------------------------------------------------
  // Card templates (bundled 12 + user templates in saved_presets)
  // ---------------------------------------------------------------------------

  Future<void> reloadTemplates() async {
    final bundled = await DefaultTemplates.load();
    final custom = <CardTemplate>[];
    final r = _repo;
    if (r != null) {
      try {
        final presets = await r.savedPresets('card_template');
        for (final preset in presets) {
          try {
            final config = (jsonDecode(preset.configJson) as Map)
                .cast<String, dynamic>();
            config['id'] = preset.id;
            config['name'] = preset.name;
            custom.add(CardTemplate.fromJson(config));
          } catch (_) {}
        }
      } catch (_) {}
    }
    templates = [...bundled, ...custom];
  }

  /// Creates or updates a custom card template stored as a synced
  /// `saved_presets` row (`preset_type = 'card_template'`).
  Future<CardTemplate> saveCardTemplate({
    String? id,
    required String name,
    required String docType,
    required String category,
    required String titleHint,
    String icon = 'description',
    int defaultLeadTimeDays = 0,
    List<int> defaultBufferDays = const [60, 30, 7, 1],
    double? estimatedCost,
    String? recurrenceRule,
    String keyword = '',
  }) async {
    final repository = repo;
    final cleanName = name.trim().isEmpty ? 'Мой шаблон' : name.trim();
    final cleanCategory = category.trim().isEmpty ? 'Прочее' : category.trim();
    final cleanHint = titleHint.trim().isEmpty ? cleanName : titleHint.trim();
    CardTemplate build(String templateId) => CardTemplate(
      id: templateId,
      name: cleanName,
      icon: icon.trim().isEmpty ? 'description' : icon.trim(),
      docType: docType,
      category: cleanCategory,
      titleHint: cleanHint,
      defaultLeadTimeDays: defaultLeadTimeDays.clamp(0, 3650),
      defaultBufferDays: defaultBufferDays.isEmpty
          ? const [60, 30, 7, 1]
          : defaultBufferDays,
      estimatedCost: estimatedCost == null || estimatedCost < 0
          ? null
          : estimatedCost,
      recurrenceRule: (recurrenceRule ?? '').trim().isEmpty
          ? null
          : recurrenceRule!.trim(),
      keyword: keyword.trim(),
    );
    CardTemplate saved;
    if (id == null || id.isEmpty) {
      final preset = await repository.savePreset(
        'card_template',
        cleanName,
        const {},
      );
      saved = build(preset.id);
      await repository.updatePreset(preset.id, cleanName, saved.toJson());
    } else {
      if (id.startsWith('tpl_'))
        throw StateError(
          'Встроенный шаблон нельзя изменить — создайте пользовательский.',
        );
      saved = build(id);
      await repository.updatePreset(id, cleanName, saved.toJson());
    }
    await reloadTemplates();
    notifyListeners();
    return saved;
  }

  Future<void> deleteCardTemplate(String id) async {
    if (id.startsWith('tpl_')) return;
    await repo.deletePreset(id);
    await reloadTemplates();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Comments, pending OCR, backups verification
  // ---------------------------------------------------------------------------

  Future<void> addDocumentComment(String docId, String text) async {
    await repo.addComment(docId, text);
    await refresh();
  }

  /// Verifies every local `.drbackup` in `<vault>/backups` against the current
  /// vault DEK (header KCV + manifest SHA-256 checksums). Never modifies the
  /// backups; scratch directories are removed in `finally`.
  Future<List<BackupVerifyResult>> verifyLocalBackups() async {
    if (!isUnlocked) return const [];
    final dir = Directory(p.join(vaultDir.path, 'backups'));
    if (!dir.existsSync()) return const [];
    final files =
        dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.toLowerCase().endsWith('.drbackup'))
            .toList()
          ..sort((a, b) => b.path.compareTo(a.path));
    final out = <BackupVerifyResult>[];
    for (final f in files) {
      final work = Directory(
        p.join(
          vaultDir.path,
          'tmp',
          'verify_${DateTime.now().microsecondsSinceEpoch}_${out.length}',
        ),
      );
      try {
        final result = await backupService.verifyLocalBackup(
          backup: f,
          dek: vault.dek,
          workDir: work,
        );
        out.add(result);
      } on BackupException catch (e) {
        out.add(
          BackupVerifyResult(
            name: p.basename(f.path),
            ok: false,
            sizeBytes: f.lengthSync(),
            error: e.message,
          ),
        );
      } catch (e) {
        out.add(
          BackupVerifyResult(
            name: p.basename(f.path),
            ok: false,
            sizeBytes: f.lengthSync(),
            error: _friendlyError(e),
          ),
        );
      } finally {
        try {
          if (work.existsSync()) work.deleteSync(recursive: true);
        } catch (_) {}
      }
    }
    return out;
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
  Future<List<ImportItemResult>> addAttachmentsToDocument(
    String docId,
    List<File> files, {
    String role = 'primary',
  }) async {
    if (!isUnlocked || files.isEmpty) return const [];
    final repository = repo;
    final results = <ImportItemResult>[];
    importing = true;
    cancelRequested = false;
    _setBusy(true, 'Добавление файлов: 0 из ${files.length}');
    try {
      final currentTitle = (await repository.loadView(docId))?.title ?? '';
      // Process regular files before .sig/.p7s so signatures find their parent.
      final ordered = [
        ...files.where((f) => !_isSignatureFile(f)),
        ...files.where(_isSignatureFile),
      ];
      for (var i = 0; i < ordered.length; i++) {
        final file = ordered[i];
        final name = p.basename(file.path);
        final isSig = _isSignatureFile(file);
        busyLabel = 'Добавление файлов: ${i + 1} из ${ordered.length} · $name';
        progress = i / ordered.length;
        notifyListeners();
        try {
          final mime = VaultRepository.guessMimeType(name);
          final sha = await VaultRepository.hashFile(file);
          final existing = isSig
              ? const <Attachment>[]
              : await attachmentsBySha(sha);
          if (existing.isNotEmpty) {
            final dup = existing.first;
            results.add(
              ImportItemResult(
                filename: name,
                status: 'duplicate',
                message:
                    'Точный дубликат уже есть в документе «${viewById(dup.documentId)?.title ?? currentTitle}».',
                existingDocumentId: dup.documentId,
              ),
            );
            continue;
          }
          final hiddenDuplicate = !isSig && await _hasHiddenDuplicateSha(sha);
          String? parentAttId;
          if (isSig) {
            parentAttId = await _findParentAttachmentId(
              docId,
              ExportService.signatureParentName(name).toLowerCase(),
            );
          }
          final res = await repository.addAttachmentFile(
            docId,
            file,
            filename: name,
            mimeType: mime,
            role: isSig ? 'signature' : role,
            parentAttachmentId: parentAttId,
            skipDuplicateCheck: hiddenDuplicate,
          );
          if (res.isDuplicate && res.duplicateAttachment != null) {
            results.add(
              ImportItemResult(
                filename: name,
                status: 'duplicate',
                message:
                    'Точный дубликат уже есть в документе «${res.duplicateView?.title ?? currentTitle}».',
                existingDocumentId: res.duplicateAttachment!.documentId,
              ),
            );
            continue;
          }
          final att = res.attachment;
          OcrOutcome? outcome;
          OcrSuggestions? suggestions;
          if (att != null && settings.ocrAutoOnImport && !isSig) {
            try {
              final job = await runOcrForAttachment(att.id);
              outcome = job?.outcome;
              suggestions = job?.suggestions;
              if (suggestions != null)
                await _applySuggestions(docId, suggestions, fallbackTitle: '');
            } catch (_) {}
          }
          results.add(
            ImportItemResult(
              filename: name,
              status: 'imported',
              message: !settings.ocrAutoOnImport
                  ? 'Файл добавлен. OCR отложен — запустите очередь распознавания.'
                  : (outcome == null
                        ? 'Файл добавлен в зашифрованном виде.'
                        : (outcome.preservedExistingText
                              ? (outcome.engineMessage ??
                                    'Сохранён прежний текст OCR.')
                              : outcome.status == OcrStatus.done
                              ? 'Распознано · качество ${outcome.qualityScore}%${outcome.engineMessage != null ? ' · ${outcome.engineMessage}' : ''}'
                              : (outcome.engineMessage ??
                                    'Файл добавлен. Текст не распознан.'))),
              documentId: docId,
              ocrStatus: settings.ocrAutoOnImport
                  ? outcome?.dbStatus
                  : 'pending',
              qualityScore: outcome?.qualityScore,
              suggestions: suggestions,
            ),
          );
        } catch (e) {
          SafeLog.warn(
            'Add attachment failed: ${e.runtimeType}',
            name: 'import',
          );
          results.add(
            ImportItemResult(
              filename: name,
              status: 'failed',
              message: _friendlyError(e),
            ),
          );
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

  ImportPreview previewImportTable(
    ImportTable table,
    Map<String, String> mapping,
  ) => ImportWizardParser.buildPreview(table, mapping);

  Future<int> applyImportPreview(
    ImportPreview preview, {
    String? workspaceId,
  }) async {
    final repository = repo;
    var created = 0;
    final wm = await repository.workspaces();
    final defaultWs = workspaceId ?? await repository.defaultWorkspaceId();
    for (final row in preview.rows) {
      if (row.errors.isNotEmpty) continue;
      final data = row.data;
      final docType = (data['doc_type'] ?? '').trim().isEmpty
          ? 'standard'
          : data['doc_type']!.trim();
      final title = (data['title'] ?? '').trim();
      if (title.isEmpty) continue;
      final ws = data['workspace'];
      String? wsId = defaultWs;
      if (ws != null && ws.trim().isNotEmpty) {
        final match = wm.where(
          (w) =>
              w.name.toLowerCase() == ws.trim().toLowerCase() ||
              w.id == ws.trim(),
        );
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
        estimatedCost: double.tryParse(
          (data['estimated_cost'] ?? '')
              .replaceAll(',', '.')
              .replaceAll(' ', ''),
        ),
        tags: (data['tags'] ?? '')
            .split(RegExp(r'[,;]'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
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

  ExportService? get exportService =>
      _repo == null ? null : ExportService(repo: repo);

  Future<BuiltBundle> buildBundle(
    List<DocumentView> docs,
    BundlePdfOptions options, {
    int? overrideDpi,
    void Function(BundleBuildProgress)? onProgress,
  }) async {
    if (exportService == null)
      throw const BundleExportException('Хранилище заблокировано.');
    return exportService!.buildBundle(
      docs,
      options: options,
      onProgress: onProgress,
      overrideDpi: overrideDpi,
    );
  }

  Future<Uint8List> buildBundleZip(
    List<DocumentView> docs, {
    String title = 'Пакет документов',
    CompressionPreset preset = CompressionPreset.balanced,
    String? password,
    bool foldersByCategory = true,
    void Function(BundleBuildProgress)? onProgress,
  }) async {
    if (exportService == null)
      throw const BundleExportException('Хранилище заблокировано.');
    return exportService!.buildBundleZip(
      docs,
      title: title,
      preset: preset,
      password: password,
      foldersByCategory: foldersByCategory,
      onProgress: onProgress,
    );
  }

  Future<Uint8List> buildQrLabelPdf({
    required String uri,
    required String title,
    String subtitle = '',
    DateTime? deadline,
    String storageLocation = '',
    int copies = 4,
  }) async {
    if (exportService == null)
      throw const BundleExportException('Хранилище заблокировано.');
    return exportService!.buildQrLabel(
      uri: uri,
      title: title,
      subtitle: subtitle,
      deadline: deadline,
      storageLocation: storageLocation,
      copies: copies,
    );
  }

  List<ReportDocumentRow> reportRows({
    bool activeOnly = false,
    bool includeDone = true,
  }) => ReportService.rowsFromViews(
    visibleViews.where((v) => !v.isInbox).toList(),
    activeOnly: activeOnly,
    includeDone: includeDone,
  );

  Future<Uint8List> buildReportPdf(
    List<ReportDocumentRow> rows, {
    String title = 'Реестр документов DocRadar',
    String subtitle = '',
  }) => const ReportService().buildPdf(rows, title: title, subtitle: subtitle);

  Uint8List buildReportXlsx(List<ReportDocumentRow> rows) =>
      const ReportService().buildXlsx(rows);

  String buildReportIcs(
    List<ReportDocumentRow> rows, {
    int reminderDaysBefore = 3,
  }) => const ReportService().buildIcs(
    rows,
    reminderDaysBefore: reminderDaysBefore,
  );

  Uint8List buildTasksCsv() => const ReportService().buildTasksCsv(
    visibleViews.where((v) => !v.isInbox).toList(),
  );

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
        schemaVersion: 5,
        port: settings.syncPort,
        onChanged: () => _onRepoChanged(),
        onPairingCompleted: (_) {
          notifyListeners();
        },
      );
      await server.start();
      syncServer = server;
      // Advertise the server on the LAN via mDNS (_docradar._tcp). Failures
      // are non-fatal: manual IP:port and QR pairing keep working.
      unawaited(
        _syncDiscovery.startBroadcast(
          deviceName: device.name,
          port: server.actualPort,
          vaultId: vault.vaultId,
          deviceId: device.id,
          certFingerprintSha256: server.tlsFingerprintSha256,
        ),
      );
      notifyListeners();
      return null;
    } catch (e) {
      errorMessage = _friendlyError(e);
      notifyListeners();
      return errorMessage;
    }
  }

  Future<void> stopSyncServer() async {
    await _syncDiscovery.stopBroadcast();
    await syncServer?.stop();
    syncServer = null;
    pairingSession = null;
    notifyListeners();
  }

  /// Scans the local network for other DocRadar sync servers via mDNS
  /// (`_docradar._tcp`). Returns an empty list when discovery is unavailable;
  /// callers always keep the manual address entry as a fallback.
  Future<List<SyncDiscoveredDevice>> discoverSyncDevices({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    if (!isUnlocked) return const [];
    return _syncDiscovery.discover(timeout: timeout);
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

  /// Sets or clears the revoked flag of a paired device. When [revoked] is
  /// true the device is denied access on the next handshake.
  Future<void> revokeDevice(String deviceId, bool revoked) async {
    await repo.db.customStatement(
      'UPDATE paired_devices SET is_revoked = ? WHERE device_id = ?',
      [revoked ? 1 : 0, deviceId],
    );
    if (syncServer != null) {
      if (revoked) {
        await syncServer!.revokeDevice(deviceId);
      } else {
        await syncServer!.unrevokeDevice(deviceId);
      }
    }
    SafeLog.info(
      revoked ? 'Paired device revoked' : 'Paired device re-enabled',
      name: 'sync',
    );
    notifyListeners();
  }

  Future<void> removePairedDevice(String deviceId) async {
    await syncServer?.removeDevice(deviceId);
    await repo.db.customStatement(
      'DELETE FROM paired_devices WHERE device_id = ?',
      [deviceId],
    );
    notifyListeners();
  }

  Future<void> updatePairedDeviceAddress(
    PairedDevice device, {
    String? host,
    int? port,
  }) async {
    await (repo.db.update(
      repo.db.pairedDevices,
    )..where((t) => t.deviceId.equals(device.deviceId))).write(
      PairedDevicesCompanion(
        lastKnownIp: host == null
            ? const d.Value.absent()
            : d.Value(host.trim()),
        lastKnownPort: port == null ? const d.Value.absent() : d.Value(port),
      ),
    );
    notifyListeners();
  }

  /// Updates on-demand networking/Role settings for a paired PC:
  /// `device_role` (`primary_vault` | `on_demand_client`), personal VPN
  /// endpoint (`vpn_host`/`vpn_port`), optional Wake-on-LAN MAC address and
  /// fallback mirror permission.
  Future<void> updatePairedDeviceNetworking(
    PairedDevice device, {
    required String deviceRole,
    String? vpnHost,
    int? vpnPort,
    String? macAddress,
    required bool fallbackMirrorEnabled,
  }) async {
    final role =
        const {'primary_vault', 'on_demand_client'}.contains(deviceRole)
        ? deviceRole
        : 'primary_vault';
    final vpn = (vpnHost ?? '').trim();
    final port = (vpnPort ?? 47821).clamp(1, 65535);
    d.Value<String?> macValue = const d.Value.absent();
    if (macAddress != null) {
      final rawMac = macAddress.trim();
      if (rawMac.isEmpty) {
        macValue = const d.Value(null);
      } else {
        macValue = d.Value(WakeOnLanService.normalizeMac(rawMac));
      }
    }
    await (repo.db.update(
      repo.db.pairedDevices,
    )..where((t) => t.deviceId.equals(device.deviceId))).write(
      PairedDevicesCompanion(
        deviceRole: d.Value(role),
        vpnHost: d.Value(vpn.isEmpty ? null : vpn),
        vpnPort: d.Value(port),
        macAddress: macValue,
        fallbackMirrorEnabled: d.Value(fallbackMirrorEnabled ? 1 : 0),
      ),
    );
    // Endpoint cache must be re-probed after editing addresses/VPN/mirror.
    pcEndpoint = const ResolvedEndpoint(transport: EndpointTransport.offline);
    notifyListeners();
    unawaited(refreshPcConnection());
  }

  /// Windows/desktop is the primary vault and must keep 100% of originals;
  /// only the Android on-demand client applies the configurable hybrid policy.
  String get _effectiveSyncDownloadPolicy {
    if (!kIsWeb && Platform.isAndroid) return settings.syncDownloadPolicy;
    return 'full';
  }

  SyncClient _syncClient() => SyncClient(
    repo: repo,
    syncKey: vault.syncKey,
    deviceName: device.name,
    vaultId: vault.vaultId,
    vaultKcv: vault.kcv,
    isPaused: () => onDemandTransferActive,
  );

  Future<SyncRunResult?> syncWithDevice(
    PairedDevice device, {
    bool silent = false,
  }) async {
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
        downloadPolicy: _effectiveSyncDownloadPolicy,
        onProgress: (pr) {
          if (!silent) {
            syncProgress = pr;
            notifyListeners();
          }
        },
      );
      SafeLog.info(
        'Sync finished: pushed=${result.pushedEntries} pulled=${result.pulledEntries}',
        name: 'sync',
      );
      await syncLog.append(
        SyncLogEntry(
          at: DateTime.now().millisecondsSinceEpoch,
          transport: 'lan',
          ok: true,
          summary:
              'Отправлено ${result.pushedEntries} · получено ${result.pulledEntries} · применено ${result.appliedEntries}${result.conflicts > 0 ? ' · конфликтов ${result.conflicts}' : ''}',
          pushed: result.pushedEntries,
          pulled: result.pulledEntries,
          applied: result.appliedEntries,
          conflicts: result.conflicts,
          blobsUp: result.blobsUploaded,
          blobsDown: result.blobsDownloaded,
          blobsFailed: result.blobsFailed,
          deviceName: device.deviceName,
        ),
      );
      await refresh();
      notifyListeners();
      return result;
    } catch (e) {
      errorMessage = _friendlyError(e);
      SafeLog.warn('Sync failed: ${_friendlyError(e)}', name: 'sync');
      await syncLog.append(
        SyncLogEntry(
          at: DateTime.now().millisecondsSinceEpoch,
          transport: 'lan',
          ok: false,
          summary: errorMessage ?? 'Ошибка синхронизации',
          deviceName: device.deviceName,
        ),
      );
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

  /// Syncs every non-revoked paired device with a known address and, when
  /// configured, the encrypted sync folder. Returns a short status message.
  Future<String?> syncAll() async {
    if (!isUnlocked || syncing) return null;
    final devices = (await pairedDevices())
        .where(
          (d) =>
              d.isRevoked == 0 &&
              (d.lastKnownIp ?? '').isNotEmpty &&
              (d.lastKnownPort ?? 0) > 0,
        )
        .toList();
    var okCount = 0;
    var failCount = 0;
    for (final d in devices) {
      final r = await syncWithDevice(d);
      if (r != null) {
        okCount++;
      } else {
        failCount++;
      }
    }
    if (settings.syncFolderPath.trim().isNotEmpty) {
      final r = await syncWithFolder();
      if (r != null) {
        okCount++;
      } else {
        failCount++;
      }
    }
    if (settings.webdavUrl.trim().isNotEmpty) {
      final r = await syncWithWebDav();
      if (r != null) {
        okCount++;
      } else {
        failCount++;
      }
    }
    if (okCount == 0 && failCount == 0) {
      errorMessage = 'Нет сопряжённых устройств с адресом, не выбрана папка синхронизации и не настроен WebDAV.';
      notifyListeners();
      return errorMessage;
    }
    final message = failCount == 0
        ? 'Синхронизация завершена.'
        : 'Синхронизация: успешно $okCount, с ошибками $failCount.';
    notifyListeners();
    return message;
  }

  /// Makes sure the encrypted blob for [att] exists locally. Under the
  /// on-demand / hybrid download policy the file may live only on a paired
  /// device; this pulls it on demand when the user opens the document.
  Future<bool> ensureAttachmentAvailable(Attachment att) async {
    if (repo.blobs.exists(att.blobUuid)) return true;
    if (!isUnlocked) return false;
    // Priority on-demand transport: LAN 800 ms -> VPN -> mirror with HMAC
    // signing and Range resume (pauses nothing in the local search UI).
    try {
      final bytes = await _downloadEncryptedBlob(att.blobUuid, priority: 0);
      if (bytes != null && await _installBlobBytes(att, bytes)) return true;
    } catch (_) {}
    final devices = await pairedDevices();
    final candidates = devices
        .where(
          (d) =>
              d.isRevoked == 0 &&
              d.deviceRole != 'on_demand_client' &&
              (d.lastKnownIp ?? '').isNotEmpty,
        )
        .toList();
    for (final device in candidates) {
      try {
        final ok = await _syncClient().downloadSingleBlob(device, att.blobUuid);
        if (ok) {
          await refresh();
          return true;
        }
      } catch (_) {}
    }
    // Folder sync fallback: fetch the encrypted blob from the shared folder.
    final folderPath = settings.syncFolderPath.trim();
    if (folderPath.isNotEmpty) {
      try {
        final src = File(p.join(folderPath, 'blobs', '${att.blobUuid}.enc'));
        if (src.existsSync() &&
            await _installBlobBytes(att, await src.readAsBytes()))
          return true;
      } catch (_) {}
    }
    // WebDAV sync fallback: fetch the encrypted blob from the WebDAV sync folder.
    if (settings.webdavUrl.trim().isNotEmpty &&
        _portableWebDavError(settings.webdavUrl) == null) {
      try {
        final pwd = await secureStore.read('docradar.webdav.password');
        if (pwd != null && pwd.isNotEmpty) {
          final store = WebDavSyncStore(
            url: settings.webdavUrl,
            user: settings.webdavUser,
            password: pwd,
            folder: settings.webdavSyncFolder,
          );
          final bytes = await store.readBytes('blobs/${att.blobUuid}.enc');
          if (bytes != null && await _installBlobBytes(att, bytes)) return true;
        }
      } catch (_) {}
    }
    return false;
  }

  /// Validates DRB1 header + SHA-256 of a downloaded encrypted blob, installs
  /// it into the local blob store and marks the attachment as available.
  Future<bool> _installBlobBytes(Attachment att, Uint8List bytes) async {
    if (bytes.length < 21 ||
        bytes[0] != 0x44 ||
        bytes[1] != 0x52 ||
        bytes[2] != 0x42 ||
        bytes[3] != 0x31)
      return false;
    if (!repo.blobs.isValidBlobId(att.blobUuid)) return false;
    // Verify decryption + SHA-256 before atomically installing the blob; a
    // corrupt download must never occupy the final `.enc` path.
    try {
      final plain = await repo.blobs.decryptRawBytes(
        bytes,
        att.blobUuid,
        repo.dek,
        expectedSha256: att.sha256Hash,
      );
      plain.fillRange(0, plain.length, 0);
    } catch (_) {
      return false;
    }
    final dst = repo.blobs.blobFile(att.blobUuid);
    final tmp = File('${dst.path}.part');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      if (dst.existsSync()) await dst.delete();
      await tmp.rename(dst.path);
    } catch (_) {
      try {
        if (tmp.existsSync()) await tmp.delete();
      } catch (_) {}
      return false;
    }
    await (repo.db.update(
      repo.db.attachments,
    )..where((t) => t.id.equals(att.id))).write(
      AttachmentsCompanion(
        localState: const d.Value('available'),
        isCachedLocally: const d.Value(1),
        syncedToPrimary: const d.Value(1),
        lastAccessedAt: d.Value(DateTime.now().millisecondsSinceEpoch),
      ),
    );
    await refresh();
    return true;
  }

  /// Syncs through the encrypted sync folder (Syncthing / NAS / cloud drive).
  /// Only encrypted deltas, blobs and a non-sensitive manifest are written.
  Future<SyncFolderResult?> syncWithFolder({bool silent = false}) async {
    if (!isUnlocked || syncing) return null;
    final path = settings.syncFolderPath.trim();
    if (path.isEmpty) {
      errorMessage = 'Укажите папку синхронизации в настройках.';
      notifyListeners();
      return null;
    }
    syncing = true;
    if (!silent) {
      syncProgress = const SyncProgress(0.02, 'Подготовка папки синхронизации');
      notifyListeners();
    }
    try {
      final transport = SyncFolderTransport(
        repo: repo,
        syncKey: vault.syncKey,
        vaultId: vault.vaultId,
        vaultKcv: vault.kcv,
        deviceName: device.name,
        isPaused: () => onDemandTransferActive,
      );
      final result = await transport.syncFolder(
        Directory(path),
        onProgress: (pr) {
          if (!silent) {
            syncProgress = pr;
            notifyListeners();
          }
        },
        downloadPolicy: _effectiveSyncDownloadPolicy,
      );
      await syncLog.append(
        SyncLogEntry(
          at: result.finishedAt.millisecondsSinceEpoch,
          transport: 'folder',
          ok: true,
          summary:
              'Отправлено ${result.pushedEntries} · получено ${result.pulledEntries} · файлов ↑${result.blobsUploaded} ↓${result.blobsDownloaded}${result.conflicts > 0 ? ' · конфликтов ${result.conflicts}' : ''}',
          pushed: result.pushedEntries,
          pulled: result.pulledEntries,
          applied: result.appliedEntries,
          conflicts: result.conflicts,
          blobsUp: result.blobsUploaded,
          blobsDown: result.blobsDownloaded,
          blobsFailed: result.blobsFailed,
          deviceName: 'Папка синхронизации',
        ),
      );
      errorMessage = null;
      await refresh();
      notifyListeners();
      return result;
    } catch (e) {
      errorMessage = _friendlyError(e);
      await syncLog.append(
        SyncLogEntry(
          at: DateTime.now().millisecondsSinceEpoch,
          transport: 'folder',
          ok: false,
          summary: errorMessage ?? 'Ошибка синхронизации папки',
          deviceName: 'Папка синхронизации',
        ),
      );
      notifyListeners();
      return null;
    } finally {
      syncing = false;
      if (!silent) syncProgress = null;
      notifyListeners();
    }
  }

  /// Syncs through the encrypted sync folder on WebDAV. The WebDAV URL, login
  /// and password are the ones configured for encrypted backups; only
  /// encrypted deltas, blobs and a non-sensitive manifest are written to
  /// `<webdavSyncFolder>`.
  Future<SyncFolderResult?> syncWithWebDav({bool silent = false}) async {
    if (!isUnlocked || syncing) return null;
    final url = settings.webdavUrl.trim();
    if (url.isEmpty) {
      errorMessage =
          'Укажите WebDAV-сервер в разделе «Резервные копии» настроек.';
      notifyListeners();
      return null;
    }
    final portableErr = _portableWebDavError(url);
    if (portableErr != null) {
      errorMessage = portableErr;
      notifyListeners();
      return null;
    }
    final password = await secureStore.read('docradar.webdav.password');
    if (password == null || password.isEmpty) {
      errorMessage =
          'Укажите пароль WebDAV в разделе «Резервные копии» настроек.';
      notifyListeners();
      return null;
    }
    syncing = true;
    if (!silent) {
      syncProgress = const SyncProgress(0.02, 'Подготовка WebDAV');
      notifyListeners();
    }
    try {
      final transport = SyncFolderTransport(
        repo: repo,
        syncKey: vault.syncKey,
        vaultId: vault.vaultId,
        vaultKcv: vault.kcv,
        deviceName: device.name,
        isPaused: () => onDemandTransferActive,
      );
      final store = WebDavSyncStore(
        url: url,
        user: settings.webdavUser,
        password: password,
        folder: settings.webdavSyncFolder,
      );
      final result = await transport.syncStore(
        store,
        onProgress: (pr) {
          if (!silent) {
            syncProgress = pr;
            notifyListeners();
          }
        },
        downloadPolicy: _effectiveSyncDownloadPolicy,
      );
      await syncLog.append(
        SyncLogEntry(
          at: result.finishedAt.millisecondsSinceEpoch,
          transport: 'webdav',
          ok: true,
          summary:
              'Отправлено ${result.pushedEntries} · получено ${result.pulledEntries} · файлов ↑${result.blobsUploaded} ↓${result.blobsDownloaded}${result.conflicts > 0 ? ' · конфликтов ${result.conflicts}' : ''}',
          pushed: result.pushedEntries,
          pulled: result.pulledEntries,
          applied: result.appliedEntries,
          conflicts: result.conflicts,
          blobsUp: result.blobsUploaded,
          blobsDown: result.blobsDownloaded,
          blobsFailed: result.blobsFailed,
          deviceName: 'WebDAV',
        ),
      );
      errorMessage = null;
      await refresh();
      notifyListeners();
      return result;
    } catch (e) {
      errorMessage = _friendlyError(e);
      await syncLog.append(
        SyncLogEntry(
          at: DateTime.now().millisecondsSinceEpoch,
          transport: 'webdav',
          ok: false,
          summary: errorMessage ?? 'Ошибка синхронизации WebDAV',
          deviceName: 'WebDAV',
        ),
      );
      notifyListeners();
      return null;
    } finally {
      syncing = false;
      if (!silent) syncProgress = null;
      notifyListeners();
    }
  }

  /// Builds a printable PDF with QR labels for the given documents.
  Future<Uint8List> buildQrLabelsPdf(List<QrLabelData> labels) =>
      ExportService(repo: repo).buildQrLabelsPdf(labels);

  /// Exports local changes since the previous export into an encrypted
  /// `.drsync` delta archive for manual (USB / adb reverse) transfer.
  Future<File?> exportDeltaArchive(File target) async {
    if (!isUnlocked) return null;
    try {
      final transport = SyncFolderTransport(
        repo: repo,
        syncKey: vault.syncKey,
        vaultId: vault.vaultId,
        vaultKcv: vault.kcv,
        deviceName: device.name,
        isPaused: () => onDemandTransferActive,
      );
      final out = await transport.exportDeltaArchive(target);
      await syncLog.append(
        SyncLogEntry(
          at: DateTime.now().millisecondsSinceEpoch,
          transport: 'drsync',
          ok: true,
          summary: 'Дельта-архив сохранён: ${p.basename(out.path)}',
        ),
      );
      notifyListeners();
      return out;
    } catch (e) {
      errorMessage = _friendlyError(e);
      notifyListeners();
      return null;
    }
  }

  /// Imports an encrypted `.drsync` delta archive from another device.
  Future<DeltaImportResult?> importDeltaArchive(File source) async {
    if (!isUnlocked) return null;
    try {
      final transport = SyncFolderTransport(
        repo: repo,
        syncKey: vault.syncKey,
        vaultId: vault.vaultId,
        vaultKcv: vault.kcv,
        deviceName: device.name,
        isPaused: () => onDemandTransferActive,
      );
      final res = await transport.importDeltaArchive(source);
      await syncLog.append(
        SyncLogEntry(
          at: DateTime.now().millisecondsSinceEpoch,
          transport: 'drsync',
          ok: true,
          summary:
              'Импортировано записей: ${res.total} · применено ${res.applied}${res.conflicts > 0 ? ' · конфликтов ${res.conflicts}' : ''}',
          pulled: res.total,
          applied: res.applied,
          conflicts: res.conflicts,
        ),
      );
      errorMessage = null;
      await refresh();
      notifyListeners();
      return res;
    } catch (e) {
      errorMessage = _friendlyError(e);
      await syncLog.append(
        SyncLogEntry(
          at: DateTime.now().millisecondsSinceEpoch,
          transport: 'drsync',
          ok: false,
          summary: errorMessage ?? 'Не удалось импортировать .drsync',
        ),
      );
      notifyListeners();
      return null;
    }
  }

  Future<List<SyncLogEntry>> syncLogEntries() async => syncLog.read();

  Future<void> clearSyncLog() async {
    await syncLog.clear();
    notifyListeners();
  }

  /// Number of local-origin changelog entries not yet pushed to at least one
  /// active paired device. Without paired devices there is nothing to sync,
  /// so the counter is 0 instead of the whole changelog size.
  Future<int> pendingChangelogCount() async {
    final repository = _repo;
    if (repository == null) return 0;
    final devices = await repository.db
        .select(repository.db.pairedDevices)
        .get();
    final active = devices.where((d) => d.isRevoked == 0).toList();
    if (active.isEmpty) return 0;
    final cursor = active
        .map((d) => d.lastPushedHlc ?? '')
        .reduce((a, b) => a.compareTo(b) <= 0 ? a : b);
    final rows = await repository.db
        .customSelect(
          'SELECT COUNT(*) AS c FROM sync_changelog WHERE origin_device_id = ? AND hlc_ts > ?',
          variables: [d.Variable(repository.deviceId), d.Variable(cursor)],
        )
        .getSingle();
    return (rows.data['c'] as num?)?.toInt() ?? 0;
  }

  Future<List<SyncConflictRow>> recentConflicts({int limit = 50}) async {
    final repository = _repo;
    if (repository == null) return const [];
    final rows = await repository.db
        .customSelect(
          'SELECT * FROM sync_conflicts ORDER BY created_at DESC LIMIT ?',
          variables: [d.Variable(limit)],
        )
        .get();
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
    'audit': (table: 'audit_log', pk: ['id']),
    'preset': (table: 'saved_presets', pk: ['id']),
  };

  /// Resolves a conflict by keeping either the local value or re-applying the
  /// remote value with a fresh HLC so it wins the next merge deterministically.
  Future<void> resolveConflict(
    SyncConflictRow conflict, {
    required bool useRemote,
  }) async {
    final repository = repo;
    if (useRemote) {
      final spec = _conflictTables[conflict.entityType];
      if (spec != null && conflict.fieldName != '*') {
        try {
          final pkValues = spec.pk.length == 1
              ? [conflict.entityId]
              : conflict.entityId.split('|');
          final where = spec.pk.map((c) => '$c = ?').join(' AND ');
          final rows = await repository.db
              .customSelect(
                'SELECT * FROM ${spec.table} WHERE $where LIMIT 1',
                variables: [for (final v in pkValues) d.Variable(v)],
              )
              .get();
          if (rows.isNotEmpty) {
            final local = Map<String, dynamic>.from(rows.first.data);
            final tick = _clock!.tick();
            final field = conflict.fieldName;
            final payload = <String, dynamic>{...local};
            if (local.containsKey(field)) payload[field] = conflict.remoteValue;
            Map<String, dynamic> fieldHlcs = {};
            try {
              final raw = local['field_hlcs_json'];
              if (raw is String && raw.isNotEmpty)
                fieldHlcs = (jsonDecode(raw) as Map).cast<String, dynamic>();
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
            await repository.db.transaction(
              () => SyncMergeEngine().applyEntries(
                repository.db,
                [entry],
                localDeviceId: device.id,
                remoteDeviceName: conflict.remoteDeviceName,
                clock: _clock,
              ),
            );
          }
        } catch (e) {
          SafeLog.warn(
            'Conflict resolution failed: ${e.runtimeType}',
            name: 'sync',
          );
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
        await repository.db.transaction(
          () => SyncMergeEngine().applyEntries(
            repository.db,
            [entry],
            localDeviceId: device.id,
            remoteDeviceName: conflict.remoteDeviceName,
            clock: _clock,
          ),
        );
      }
    }
    await repository.db.customStatement(
      'UPDATE sync_conflicts SET resolved = 1 WHERE id = ?',
      [conflict.id],
    );
    try {
      await repository.db.rebuildFts();
    } catch (_) {}
    await refresh();
  }

  Future<void> connectLiveSync() async {
    if (!isUnlocked) return;
    final devices = await pairedDevices();
    final active = devices
        .where(
          (d) =>
              d.isRevoked == 0 &&
              (d.lastKnownIp ?? '').isNotEmpty &&
              (d.lastKnownPort ?? 0) > 0,
        )
        .toList();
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
      pinnedCertSha256: target.certFingerprintSha256,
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

  Future<String?> joinVaultFromPairing({
    required PairingLink link,
    required String masterPassword,
  }) async {
    if (busy) return null;
    errorMessage = null;
    // Refuse to overwrite a non-empty vault or join a different vault.
    if (vault.hasVault) {
      final existingId = vault.vaultId;
      if (existingId.isNotEmpty && existingId != link.vaultId) {
        errorMessage = 'На этом устройстве уже создано другое хранилище. Присоединиться к чужому хранилищу можно только на пустом устройстве.';
        notifyListeners();
        return null;
      }
    }
    _setBusy(true, 'Сопряжение с компьютером');
    final hadVault = vault.hasVault;
    try {
      final joined = await PairingClient.join(
        link: link,
        deviceId: device.id,
        deviceName: device.name,
        platform: device.platform,
      );
      final result = await vault.createVaultFromDek(
        masterPassword,
        joined.dek,
        vaultId: joined.vaultId,
      );
      onboardingRecoveryKey = result.recoveryKey;
      await _openVault();
      SafeLog.info('Joined vault via pairing', name: 'sync');
      // Pair back to the host so the server accepts signed requests from us.
      // On the joining device the paired-device fingerprint pins the host's
      // self-signed TLS certificate (from the QR payload's cert_sha256).
      final fingerprint = link.certSha256.isNotEmpty
          ? link.certSha256
          : joined.serverCertSha256;
      if (fingerprint.isEmpty) {
        throw const SyncClientException(
          'Не удалось закрепить TLS-сертификат компьютера. Создайте новый QR-код и повторите сопряжение.',
        );
      }
      final existing =
          await (repo.db.select(repo.db.pairedDevices)
                ..where((t) => t.deviceId.equals(joined.serverDeviceId)))
              .getSingleOrNull();
      await repo.db
          .into(repo.db.pairedDevices)
          .insertOnConflictUpdate(
            PairedDevicesCompanion.insert(
              deviceId: joined.serverDeviceId,
              deviceName: joined.serverDeviceName,
              platform: joined.serverPlatform,
              certFingerprintSha256: fingerprint,
              lastKnownIp: d.Value(joined.host),
              lastKnownPort: d.Value(joined.port),
              macAddress: d.Value(
                joined.serverMacAddress.isEmpty
                    ? existing?.macAddress
                    : joined.serverMacAddress,
              ),
              lastPulledHlc: d.Value(existing?.lastPulledHlc ?? ''),
              lastPushedHlc: d.Value(existing?.lastPushedHlc ?? ''),
              lastSyncAt: d.Value(existing?.lastSyncAt ?? 0),
              isRevoked: const d.Value(0),
              deviceRole: d.Value(
                existing?.deviceRole ??
                    ((joined.serverPlatform.toLowerCase().contains('android') ||
                            joined.serverPlatform.toLowerCase().contains('ios'))
                        ? 'on_demand_client'
                        : 'primary_vault'),
              ),
              createdAt:
                  existing?.createdAt ?? DateTime.now().millisecondsSinceEpoch,
            ),
          );
      // Force first sync to pull everything.
      final deviceRow = await (repo.db.select(
        repo.db.pairedDevices,
      )..where((t) => t.deviceId.equals(joined.serverDeviceId))).getSingle();
      await syncWithDevice(deviceRow, silent: true);
      await refresh();
      notifyListeners();
      return result.recoveryKey;
    } catch (e) {
      errorMessage = _friendlyError(e);
      // Roll back a half-created vault (even if it was already opened) so the
      // user can retry cleanly and no unpaired vault is left behind.
      try {
        if (!hadVault && vault.hasVault) {
          try {
            if (isUnlocked || _repo != null) await _closeVault();
          } catch (_) {}
          try {
            vault.lock();
          } catch (_) {}
          for (final f in [
            vault.metaFile,
            vault.dbFile,
            File('${vault.dbFile.path}-wal'),
            File('${vault.dbFile.path}-shm'),
          ]) {
            try {
              if (f.existsSync()) f.deleteSync();
            } catch (_) {}
          }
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

  /// Flushes the encrypted DB WAL into the main DB file (busy-aware, FULL
  /// checkpoint) so a copied snapshot is self-consistent; aborts when the WAL
  /// stays busy after retries.
  Future<void> _flushWalForBackup() async {
    var busy = true;
    for (var attempt = 0; attempt < 5 && busy; attempt++) {
      final rows = await repo.db
          .customSelect('PRAGMA wal_checkpoint(FULL)')
          .get();
      busy =
          rows.isNotEmpty &&
          ((rows.first.data.values.first as num?)?.toInt() ?? 0) != 0;
      if (busy && attempt < 4) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    if (busy) {
      throw const BackupException(
        'Не удалось зафиксировать журнал WAL: повторите создание резервной копии.',
      );
    }
  }

  Future<File?> createBackup({bool uploadWebDav = false}) async {
    if (!isUnlocked || busy) return null;
    errorMessage = null;
    _setBusy(true, 'Создание резервной копии');
    File? created;
    try {
      await _flushWalForBackup();
      created = await backupService.createBackup(
        vaultDir: vaultDir,
        dek: vault.dek,
        vaultId: vault.vaultId,
        dbFileName: p.basename(vault.dbFile.path),
        documentsCount: views.where((v) => v.doc.isDeleted == 0).length,
        onStage: (s) {
          busyLabel = s;
          notifyListeners();
        },
      );
      // Local rotation: keep only the newest N copies inside vault/backups.
      try {
        backupService.rotateLocalBackups(
          vaultDir,
          keep: settings.backupRetention,
        );
      } catch (_) {}
      await updateSettings(
        (s) => s.lastBackupAt = DateTime.now().millisecondsSinceEpoch,
      );
      if (uploadWebDav) {
        final pwd = await secureStore.read('docradar.webdav.password');
        final portableErr = _portableWebDavError(settings.webdavUrl);
        if (settings.webdavUrl.isEmpty || pwd == null) {
          errorMessage = 'Локальная копия создана, но WebDAV не настроен (укажите сервер и пароль в разделе «Резервные копии»).';
        } else if (portableErr != null) {
          errorMessage = 'Локальная копия создана. $portableErr';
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

  Future<void> saveWebDavPassword(String password) =>
      secureStore.write('docradar.webdav.password', password);
  Future<String?> readWebDavPassword() =>
      secureStore.read('docradar.webdav.password');

  String _webDavFolder(String? folder) {
    final f = (folder ?? settings.webdavFolder).trim();
    return f.isEmpty ? 'docradar-backups' : f;
  }

  /// Portable mode prefers HTTPS/443 because corporate firewalls usually drop
  /// plain HTTP; reject insecure WebDAV URLs before any credential is sent.
  String? _portableWebDavError(String url) {
    if (isPortable && url.trim().toLowerCase().startsWith('http://')) {
      return 'В Portable-режиме WebDAV доступен только по HTTPS (443).';
    }
    return null;
  }

  /// Lists encrypted backups stored on the user's WebDAV server.
  Future<List<BackupFileInfo>> listWebDavBackups({
    String? url,
    String? user,
    String? password,
    String? folder,
  }) async {
    final urlIn = (url ?? settings.webdavUrl).trim();
    if (urlIn.isEmpty)
      throw const BackupException('Укажите адрес WebDAV в настройках.');
    final portableErr = _portableWebDavError(urlIn);
    if (portableErr != null) throw BackupException(portableErr);
    final userIn = (user ?? settings.webdavUser).trim();
    final pwdIn = password ?? (await readWebDavPassword()) ?? '';
    return backupService.listWebDav(
      url: urlIn,
      user: userIn,
      password: pwdIn,
      folder: _webDavFolder(folder),
    );
  }

  /// Downloads one encrypted backup from WebDAV into the vault's backup folder.
  Future<File> downloadWebDavBackup(
    BackupFileInfo info, {
    String? url,
    String? user,
    String? password,
    String? folder,
  }) async {
    final urlIn = (url ?? settings.webdavUrl).trim();
    if (urlIn.isEmpty)
      throw const BackupException('Укажите адрес WebDAV в настройках.');
    final portableErr = _portableWebDavError(urlIn);
    if (portableErr != null) throw BackupException(portableErr);
    final userIn = (user ?? settings.webdavUser).trim();
    final pwdIn = password ?? (await readWebDavPassword()) ?? '';
    final targetDir = Directory(p.join(vaultDir.path, 'backups'));
    return backupService.downloadWebDav(
      name: info.name,
      url: urlIn,
      user: userIn,
      password: pwdIn,
      targetDir: targetDir,
      folder: _webDavFolder(folder),
    );
  }

  /// Restores a backup into the (locked) vault. Returns a message on error.
  ///
  /// The backup is first unpacked/verified and unlocked in an isolated staging
  /// directory; only then is the live vault swapped (previous vault kept as
  /// `vault.pre-restore-*`). Device-local state is preserved and a failed
  /// swap/unlock rolls back to the previous vault.
  Future<String?> restoreBackup(File backup, String password) async {
    if (busy) return 'Дождитесь завершения текущей операции.';
    errorMessage = null;
    _setBusy(true, 'Восстановление из резервной копии');
    Directory? stageRoot;
    Directory? previous;
    try {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      stageRoot = Directory(
        p.join(vaultDir.parent.path, 'restore_full_stage_$stamp'),
      )..createSync(recursive: true);
      final stagedVault = Directory(p.join(stageRoot.path, 'vault'));
      final dek = await backupService.unlockBackup(backup, password);
      try {
        await backupService.restoreBackup(
          backup: backup,
          dek: dek,
          vaultDir: stagedVault,
          onStage: (s) {
            busyLabel = s;
            notifyListeners();
          },
        );
      } finally {
        dek.fillRange(0, dek.length, 0);
      }
      // Validate the master password against the staged vault before touching
      // the live vault.
      final probe = VaultManager(
        crypto: cryptoService,
        vaultDir: stagedVault,
        secureStore: secureStore,
        kdfParams: kdfParams,
      );
      try {
        await probe.unlockWithPassword(password);
      } finally {
        probe.lock();
      }
      if (isUnlocked) {
        await _closeVault();
        vault.lock();
        stage = VaultStage.locked;
      }
      if (vaultDir.existsSync()) {
        // Copy local state while the live vault still exists: a copy failure
        // must leave the live vault untouched.
        _copyVaultLocalState(vaultDir, stagedVault);
        previous = Directory('${vaultDir.path}.pre-restore-$stamp');
        vaultDir.renameSync(previous.path);
      }
      try {
        stagedVault.renameSync(vaultDir.path);
        vault = VaultManager(
          crypto: cryptoService,
          vaultDir: vaultDir,
          secureStore: secureStore,
          kdfParams: kdfParams,
        );
        device = _loadOrCreateDevice();
        await vault.unlockWithPassword(password);
        await _openVault();
        return null;
      } catch (e) {
        try {
          if (isUnlocked) await _closeVault();
        } catch (_) {}
        try {
          vault.lock();
        } catch (_) {}
        try {
          if (vaultDir.existsSync()) vaultDir.deleteSync(recursive: true);
          if (previous != null && previous.existsSync()) {
            previous.renameSync(vaultDir.path);
          }
        } catch (_) {}
        try {
          vault = VaultManager(
            crypto: cryptoService,
            vaultDir: vaultDir,
            secureStore: secureStore,
            kdfParams: kdfParams,
          );
          device = _loadOrCreateDevice();
        } catch (_) {}
        rethrow;
      }
    } catch (e) {
      errorMessage = _friendlyError(e);
      return errorMessage;
    } finally {
      try {
        if (stageRoot != null && stageRoot.existsSync()) {
          stageRoot.deleteSync(recursive: true);
        }
      } catch (_) {}
      _setBusy(false);
    }
  }

  /// Creates an incremental `.drbak` v2 backup (DB snapshot + only new blobs)
  /// in `<vault>/backups`, continuing the previous chain automatically.
  Future<IncrementalBackupResult?> createIncrementalBackupV2() async {
    if (!isUnlocked || busy) return null;
    _setBusy(true, 'Инкрементальная копия .drbak');
    try {
      // Flush WAL before copying the encrypted DB snapshot so the container is
      // self-consistent even if a background writer was active.
      var checkpointBusy = true;
      for (var attempt = 0; attempt < 3 && checkpointBusy; attempt++) {
        try {
          final rows = await repo.db
              .customSelect('PRAGMA wal_checkpoint(FULL)')
              .get();
          checkpointBusy =
              rows.isNotEmpty &&
              ((rows.first.data.values.first as num?)?.toInt() ?? 0) != 0;
          if (checkpointBusy && attempt < 2) {
            await Future<void>.delayed(const Duration(milliseconds: 80));
          }
        } catch (_) {
          break;
        }
      }
      if (checkpointBusy) {
        throw const IncrementalBackupException(
          'Не удалось зафиксировать журнал WAL: повторите копирование.',
        );
      }
      final outputDir = Directory(p.join(vaultDir.path, 'backups'))
        ..createSync(recursive: true);
      final state = await incrementalBackup.latestState(
        outputDir,
        vaultId: vault.vaultId,
      );
      final result = await incrementalBackup.createIncrementalBackup(
        vaultDir: vaultDir,
        vaultId: vault.vaultId,
        dbFileName: p.basename(vault.dbFile.path),
        outputDir: outputDir,
        previouslyBackedUpBlobs: state.knownBlobs,
        previousBackupId: state.backupId,
      );
      errorMessage = null;
      return result;
    } catch (e) {
      errorMessage = _friendlyError(e);
      return null;
    } finally {
      _setBusy(false);
    }
  }

  void _copyVaultLocalState(Directory from, Directory to) {
    for (final name in const [
      'device.json',
      'private_workspaces.json',
      'sync_log.json',
      'transport_state.json',
    ]) {
      final src = File(p.join(from.path, name));
      if (src.existsSync()) {
        src.copySync(p.join(to.path, name));
      }
    }
    void copyDir(Directory src, Directory dst) {
      if (!src.existsSync()) return;
      dst.createSync(recursive: true);
      for (final e in src.listSync(followLinks: false)) {
        final name = p.basename(e.path);
        if (e is Directory) {
          copyDir(e, Directory(p.join(dst.path, name)));
        } else if (e is File) {
          e.copySync(p.join(dst.path, name));
        }
      }
    }

    copyDir(
      Directory(p.join(from.path, 'lan_tls')),
      Directory(p.join(to.path, 'lan_tls')),
    );
    copyDir(
      Directory(p.join(from.path, 'backups')),
      Directory(p.join(to.path, 'backups')),
    );
  }

  /// Restores a verified chain of `.drbak` v2 files into the vault (locks and
  /// re-opens it with [password]). The chain is copied into an isolated
  /// staging folder first, verified + unlocked before touching the live vault;
  /// device-local files (device.json, PINs, logs, TLS identity, backups) are
  /// preserved. The previous vault is kept beside as `vault.pre-restore-*`.
  Future<String?> restoreIncrementalBackupChain(
    List<File> chain,
    String password,
  ) async {
    if (busy) return 'Дождитесь завершения текущей операции.';
    if (chain.isEmpty) return 'Выберите файлы цепочки .drbak.';
    errorMessage = null;
    _setBusy(true, 'Восстановление цепочки .drbak');
    Directory? stageRoot;
    Directory? previous;
    try {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      stageRoot = Directory(
        p.join(vaultDir.parent.path, 'restore_stage_$stamp'),
      )..createSync(recursive: true);
      final copiesDir = Directory(p.join(stageRoot.path, 'chain'))
        ..createSync(recursive: true);
      final copies = <File>[];
      for (var i = 0; i < chain.length; i++) {
        final src = chain[i];
        if (!src.existsSync()) {
          throw IncrementalBackupException('Файл не найден: ${src.path}');
        }
        final dst = File(
          p.join(copiesDir.path, '${i}_${p.basename(src.path)}'),
        );
        await src.copy(dst.path);
        copies.add(dst);
      }
      final stagedVault = Directory(p.join(stageRoot.path, 'vault'));
      await incrementalBackup.restoreChain(
        chain: copies,
        targetVaultDir: stagedVault,
      );
      // Validate the master password against the staged vault before any
      // live vault/device state is modified.
      final probe = VaultManager(
        crypto: cryptoService,
        vaultDir: stagedVault,
        secureStore: secureStore,
        kdfParams: kdfParams,
      );
      try {
        await probe.unlockWithPassword(password);
      } finally {
        probe.lock();
      }
      if (isUnlocked) {
        await _closeVault();
        vault.lock();
        stage = VaultStage.locked;
      }
      if (vaultDir.existsSync()) {
        // Copy local state while the live vault still exists: a copy failure
        // must leave the live vault untouched.
        _copyVaultLocalState(vaultDir, stagedVault);
        previous = Directory('${vaultDir.path}.pre-restore-$stamp');
        vaultDir.renameSync(previous.path);
      }
      try {
        stagedVault.renameSync(vaultDir.path);
        vault = VaultManager(
          crypto: cryptoService,
          vaultDir: vaultDir,
          secureStore: secureStore,
          kdfParams: kdfParams,
        );
        device = _loadOrCreateDevice();
        await vault.unlockWithPassword(password);
        await _openVault();
        return null;
      } catch (e) {
        try {
          if (isUnlocked) await _closeVault();
        } catch (_) {}
        try {
          vault.lock();
        } catch (_) {}
        try {
          if (vaultDir.existsSync()) vaultDir.deleteSync(recursive: true);
          if (previous != null && previous.existsSync()) {
            previous.renameSync(vaultDir.path);
          }
        } catch (_) {}
        try {
          vault = VaultManager(
            crypto: cryptoService,
            vaultDir: vaultDir,
            secureStore: secureStore,
            kdfParams: kdfParams,
          );
          device = _loadOrCreateDevice();
        } catch (_) {}
        rethrow;
      }
    } catch (e) {
      errorMessage = _friendlyError(e);
      return errorMessage;
    } finally {
      try {
        if (stageRoot != null && stageRoot.existsSync()) {
          stageRoot.deleteSync(recursive: true);
        }
      } catch (_) {}
      _setBusy(false);
    }
  }

  Future<void> deleteLocalBackup(String name) async {
    await backupService.deleteLocalBackup(vaultDir, name);
    notifyListeners();
  }

  VaultHealthReport? healthReport;
  bool healthBusy = false;
  String healthStage = '';

  /// Runs the local integrity check (blob SHA-256, thumbnails, orphans, trash
  /// tombstones, sizes) and stores the report for the settings screen.
  Future<VaultHealthReport?> runVaultHealthCheck() async {
    if (!isUnlocked || healthBusy) return healthReport;
    healthBusy = true;
    healthStage = 'Подготовка проверки…';
    notifyListeners();
    try {
      final report = await const VaultHealthService().run(
        repo: repo,
        dbFile: vault.dbFile,
        blobsDir: repo.blobs.blobsDir,
        onProgress: (f, stage) {
          healthStage = stage;
          notifyListeners();
        },
      );
      healthReport = report;
      return report;
    } catch (e) {
      errorMessage = _friendlyError(e);
      return null;
    } finally {
      healthBusy = false;
      healthStage = '';
      notifyListeners();
    }
  }

  /// Removes orphaned `.enc` files and leftover `.part` transfers reported by
  /// [runVaultHealthCheck]. Returns the number of files removed.
  Future<int> cleanVaultOrphans() async {
    if (!isUnlocked) return 0;
    final report = healthReport;
    if (report == null) return 0;
    var removed = 0;
    for (final uuid in report.orphanBlobs) {
      final file = repo.blobs.blobFile(uuid);
      try {
        if (file.existsSync()) {
          file.deleteSync();
          removed++;
        }
      } catch (_) {}
    }
    for (final name in report.staleParts) {
      try {
        final f = File(p.join(repo.blobs.blobsDir.path, name));
        if (f.existsSync()) {
          f.deleteSync();
          removed++;
        }
      } catch (_) {}
    }
    if (removed > 0) await runVaultHealthCheck();
    return removed;
  }

  /// Runs a scheduled local backup when auto-backup is enabled and the last
  /// backup is older than the configured interval. Returns the created file
  /// or `null` when nothing was due / the vault is busy.
  Future<File?> runScheduledBackupIfDue({bool force = false}) async {
    if (!isUnlocked || busy) return null;
    final s = settings;
    if (!force && !s.backupAutoEnabled) return null;
    final last = s.lastBackupAt ?? 0;
    final intervalMs =
        (s.backupIntervalDays < 1 ? 1 : s.backupIntervalDays) * 86400000;
    if (!force &&
        last > 0 &&
        DateTime.now().millisecondsSinceEpoch - last < intervalMs)
      return null;
    return createBackup();
  }

  /// Whether the scheduled backup is due right now (used by the UI status).
  bool get scheduledBackupDue {
    try {
      final s = settings;
      if (!s.backupAutoEnabled || (s.lastBackupAt ?? 0) == 0)
        return s.backupAutoEnabled;
      final intervalMs =
          (s.backupIntervalDays < 1 ? 1 : s.backupIntervalDays) * 86400000;
      return DateTime.now().millisecondsSinceEpoch - s.lastBackupAt! >=
          intervalMs;
    } catch (_) {
      return false;
    }
  }

  Future<void> pickBackupIntoVault(File source) async {
    await backupService.keepLocalCopy(source, vaultDir);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Deep links (docradar://doc/<id>, docradar://dossier/<id>)
  // ---------------------------------------------------------------------------

  String docUri(String docId) => 'docradar://doc/$docId';
  String dossierUri(String dossierId) => 'docradar://dossier/$dossierId';

  ({String entity, String id})? parseDeepLink(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != 'docradar') return null;
    final segments = <String>[
      if (uri.host.isNotEmpty) uri.host,
      ...uri.pathSegments.where((s) => s.isNotEmpty),
    ];
    if (segments.length >= 2 &&
        (segments[0] == 'doc' || segments[0] == 'dossier')) {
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

  // ---------------------------------------------------------------------------
  // Archive & AutoRouter integration
  // ---------------------------------------------------------------------------

  /// Batch preview for manual "Автосортировать" (Dry Run table).
  Future<List<RoutingDecision>> previewBatchSort({
    List<String>? documentIds,
    bool onlyInbox = false,
    FolderSet? folderSet,
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (!isUnlocked) return const [];
    final ids =
        documentIds ??
        visibleViews
            .where((v) => v.doc.isDeleted == 0 && !v.isArchived)
            .where((v) => !onlyInbox || v.isInbox)
            .map((v) => v.id)
            .toList();
    return autoRouter.previewBatchSort(
      ids,
      onlyInbox: onlyInbox,
      folderSet: folderSet,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
  }

  /// Creates or updates a user-defined folder set and refreshes state.
  Future<FolderSet> saveFolderSet({
    String? id,
    required String name,
    String description = '',
    required List<FolderSetEntry> entries,
  }) async {
    final saved = await routingRepo.saveFolderSet(
      id: id,
      name: name,
      description: description,
      entries: entries,
    );
    await refresh();
    return saved;
  }

  Future<void> deleteFolderSet(String id) async {
    if (!isUnlocked) return;
    await routingRepo.deleteFolderSet(id);
    await refresh();
  }

  Future<FolderSet> saveCurrentArchiveAsFolderSet({
    required String name,
    String? workspaceId,
  }) async {
    final saved = await routingRepo.createFolderSetFromArchive(
      name: name,
      workspaceId: workspaceId,
    );
    await refresh();
    return saved;
  }

  /// Recomputes offline classifier weights across all currently filed docs.
  Future<({int documents, int folders, int terms})>
  rebuildRoutingClassifier({String? workspaceId}) async {
    if (!isUnlocked) return (documents: 0, folders: 0, terms: 0);
    final result = await routingRepo.rebuildClassifierFromArchive(
      workspaceId: workspaceId,
      isWorkspaceAccessible: isWorkspaceAccessible,
    );
    await refresh();
    return result;
  }

  /// Semantic auto-grouping without requiring predefined folders.
  Future<List<SemanticCluster>> previewSemanticGrouping({
    List<String>? documentIds,
    bool onlyInbox = false,
    ClusterGranularity granularity = ClusterGranularity.balanced,
    bool useAi = true,
  }) async {
    if (!isUnlocked) return const [];
    final ids =
        documentIds ??
        visibleViews
            .where((v) => v.doc.isDeleted == 0 && !v.isArchived)
            .where((v) => !onlyInbox || v.isInbox)
            .map((v) => v.id)
            .toList();
    return autoRouter.previewSemanticGrouping(
      ids,
      onlyInbox: onlyInbox,
      granularity: granularity,
      useAi: useAi,
    );
  }

  /// Applies approved semantic clusters as a single Undo-capable batch.
  Future<String?> applySemanticGrouping(List<SemanticCluster> clusters) async {
    if (!isUnlocked || clusters.isEmpty) return null;
    final visible = [
      for (final c in clusters)
        c.copyWith(
          documentIds: [
            for (final id in c.documentIds)
              if (viewById(id) != null) id,
          ],
        ),
    ].where((c) => c.documentIds.isNotEmpty).toList();
    if (visible.isEmpty) return null;
    final batchId = await autoRouter.applySemanticGrouping(visible);
    lastRoutingBatchId = batchId;
    await refresh();
    return batchId;
  }

  /// Applies approved Dry Run decisions and remembers the batch for Undo.
  Future<String?> applyRoutingBatch(List<RoutingDecision> approved) async {
    if (!isUnlocked || approved.isEmpty) return null;
    final visible = approved
        .where((d) => viewById(d.documentId) != null)
        .toList();
    if (visible.isEmpty) return null;
    final batchId = await autoRouter.applyBatchSort(visible);
    lastRoutingBatchId = batchId;
    await refresh();
    return batchId;
  }

  Future<void> undoRoutingBatch(String batchId) async {
    if (!isUnlocked) return;
    await autoRouter.undoBatchSort(batchId);
    if (lastRoutingBatchId == batchId) lastRoutingBatchId = null;
    await refresh();
  }

  /// Dismisses a medium-confidence routing suggestion without moving.
  Future<void> dismissRoutingSuggestion(String documentId) async {
    if (!isUnlocked) return;
    await autoRouter.dismissRoutingSuggestion(documentId);
    await refresh();
  }

  /// Accepts a medium-confidence suggestion stored in custom fields.
  /// Passing a null [folderId] accepts action-only suggestions (actions are
  /// applied without moving the document).
  Future<void> acceptRoutingSuggestion(
    String documentId,
    String? folderId,
  ) async {
    if (!isUnlocked) return;
    await autoRouter.recordUserFeedback(
      documentId: documentId,
      chosenFolderId: folderId,
    );
    await refresh();
  }

  /// Generates and stores an encrypted WebP thumbnail (<= 30 KB) for an
  /// attachment if it does not have one yet. Safe to call in background.
  Future<void> ensureAttachmentThumbnail(String attachmentId) async {
    if (!isUnlocked) return;
    final repository = _repo;
    if (repository == null) return;
    final rows = await (repository.db.select(
      repository.db.attachments,
    )..where((t) => t.id.equals(attachmentId))).getSingleOrNull();
    if (rows == null ||
        rows.isDeleted != 0 ||
        !repository.blobs.exists(rows.blobUuid)) {
      return;
    }
    final view = viewById(rows.documentId);
    if (view == null || view.doc.isLocked == 1) return;
    // Regenerate when the metadata points to a thumb missing on this device
    // (e.g. freshly synchronised on-demand attachment).
    if ((rows.thumbBlobUuid ?? '').isNotEmpty &&
        repository.blobs.exists(rows.thumbBlobUuid!)) {
      return;
    }
    try {
      final plain = await repository.blobs.decryptBytes(
        rows.blobUuid,
        repository.dek,
        expectedSha256: rows.sha256Hash,
      );
      final webp = await ThumbnailGenerator.generateWebP(
        plain,
        mimeType: rows.mimeType,
        filename: rows.originalFilename,
      );
      if (webp == null || webp.isEmpty) return;
      final stored = await repository.blobs.encryptBytes(webp, repository.dek);
      await (repository.db.update(
        repository.db.attachments,
      )..where((t) => t.id.equals(attachmentId))).write(
        AttachmentsCompanion(
          thumbBlobUuid: d.Value(stored.blobUuid),
          thumbNonceB64: d.Value(stored.nonceB64),
          hlcUpdatedAt: d.Value(repository.clock.tick()),
          originDeviceId: d.Value(repository.deviceId),
        ),
      );
      await repository.logSyncChange(
        'attachment',
        attachmentId,
        table: 'attachments',
        pk: ['id'],
        pkValues: [attachmentId],
      );
    } catch (e) {
      SafeLog.warn(
        'Thumbnail generation failed: ${e.runtimeType}',
        name: 'archive',
      );
    }
  }

  Map<String, String> _onDemandSignedHeaders(Uri uri) {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final sig = SyncAuth.sign(
      syncKey: vault.syncKey,
      deviceId: repo.deviceId,
      tsMs: ts,
      method: 'GET',
      path: uri.path,
      body: const [],
    );
    return {
      'x-docradar-device': repo.deviceId,
      'x-docradar-ts': '$ts',
      'x-docradar-sig': sig,
    };
  }

  Future<Uint8List?> _downloadPagePreview(
    String blobUuid,
    int pageIndex,
    int dpi,
  ) async {
    // Opening a document page is a priority-0 user action: pause background
    // blob sync while the preview request is in flight.
    _onDemandPriorityDepth++;
    try {
      return await _downloadPagePreviewImpl(blobUuid, pageIndex, dpi);
    } finally {
      _onDemandPriorityDepth--;
      if (_onDemandPriorityDepth < 0) _onDemandPriorityDepth = 0;
    }
  }

  Future<Uint8List?> _downloadPagePreviewImpl(
    String blobUuid,
    int pageIndex,
    int dpi,
  ) async {
    var endpoint = pcEndpoint;
    if (endpoint.baseUri == null) {
      endpoint = await refreshPcConnection();
    }
    final base = endpoint.baseUri;
    if (base == null) return null;
    if (base.scheme == 'http' || base.scheme == 'https') {
      final client = createPinnedHttpClient(
        pinnedSha256Hex: endpoint.pinnedCertSha256 ?? '',
        allowUnpinned: (endpoint.pinnedCertSha256 ?? '').isEmpty,
        connectTimeout: const Duration(seconds: 3),
      );
      try {
        final uri = base
            .resolve('/api/v1/blobs/$blobUuid/page/$pageIndex')
            .replace(queryParameters: {'dpi': '$dpi', 'format': 'webp'});
        final req = await client.getUrl(uri);
        _onDemandSignedHeaders(uri).forEach(req.headers.set);
        final resp = await req.close();
        if (resp.statusCode != 200) {
          await resp.drain<void>();
          return null;
        }
        final builder = BytesBuilder(copy: false);
        await for (final chunk in resp) {
          builder.add(chunk);
        }
        final bytes = builder.takeBytes();
        return bytes.isEmpty ? null : bytes;
      } catch (_) {
        return null;
      } finally {
        client.close(force: true);
      }
    }
    return null;
  }

  Future<Uint8List?> _downloadEncryptedBlob(
    String blobUuid, {
    int priority = 1,
    void Function(double)? onProgress,
  }) async {
    final prioritized = priority == 0;
    if (prioritized) _onDemandPriorityDepth++;
    try {
      return await _downloadEncryptedBlobImpl(
        blobUuid,
        priority: priority,
        onProgress: onProgress,
      );
    } finally {
      if (prioritized) {
        _onDemandPriorityDepth--;
        if (_onDemandPriorityDepth < 0) _onDemandPriorityDepth = 0;
      }
    }
  }

  Future<Uint8List?> _downloadEncryptedBlobImpl(
    String blobUuid, {
    int priority = 1,
    void Function(double)? onProgress,
  }) async {
    var endpoint = pcEndpoint;
    if (endpoint.baseUri == null) {
      endpoint = await refreshPcConnection();
    }
    final base = endpoint.baseUri;
    if (base == null) return null;
    if (base.scheme == 'file') {
      try {
        final file = File(p.join(base.toFilePath(), 'blobs', '$blobUuid.enc'));
        if (!file.existsSync()) return null;
        final bytes = await file.readAsBytes();
        onProgress?.call(1);
        return bytes;
      } catch (_) {
        return null;
      }
    }
    if (base.scheme != 'http' && base.scheme != 'https') return null;
    final client = createPinnedHttpClient(
      pinnedSha256Hex: endpoint.pinnedCertSha256 ?? '',
      allowUnpinned: (endpoint.pinnedCertSha256 ?? '').isEmpty,
      connectTimeout: const Duration(seconds: 5),
    );
    final builder = BytesBuilder(copy: false);
    int? total;
    var attempts = 0;
    try {
      // Resumable Range download with a fresh HMAC signature per attempt.
      while (attempts < 5) {
        attempts++;
        final receivedBefore = builder.length;
        final uri = base.resolve('/api/v1/blobs/$blobUuid');
        try {
          final req = await client.getUrl(uri);
          _onDemandSignedHeaders(uri).forEach(req.headers.set);
          if (receivedBefore > 0) {
            req.headers.set('range', 'bytes=$receivedBefore-');
          }
          final resp = await req.close();
          final status = resp.statusCode;
          if (status == 404) {
            await resp.drain<void>();
            return null;
          }
          if (status == 401 || status == 403) {
            await resp.drain<void>();
            return null;
          }
          if (status == 416) {
            await resp.drain<void>();
            if (receivedBefore > 0 && attempts <= 2) {
              builder.clear();
              total = null;
              continue;
            }
            return null;
          }
          if (status != 200 && status != 206) {
            await resp.drain<void>();
            if (attempts < 5) {
              await Future<void>.delayed(
                Duration(milliseconds: 120 * attempts),
              );
              continue;
            }
            return null;
          }
          if (status == 200) {
            builder.clear();
            total = resp.contentLength > 0 ? resp.contentLength : null;
          } else {
            final cr = resp.headers.value('content-range') ?? '';
            final slash = cr.lastIndexOf('/');
            final parsed = slash >= 0
                ? int.tryParse(cr.substring(slash + 1).trim())
                : null;
            if (parsed != null && parsed > 0) total = parsed;
            if (total == null && resp.contentLength > 0) {
              total = receivedBefore + resp.contentLength;
            }
          }
          var received = builder.length;
          await for (final chunk in resp) {
            builder.add(chunk);
            received += chunk.length;
            if (total != null && total > 0) {
              onProgress?.call((received / total).clamp(0.0, 1.0));
            }
          }
          if (total == null || builder.length >= total) {
            onProgress?.call(1);
            return builder.takeBytes();
          }
          // Incomplete response: next iteration requests Range from received.
        } catch (_) {
          if (attempts >= 5) return null;
          await Future<void>.delayed(Duration(milliseconds: 120 * attempts));
        }
      }
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _autoRouteIfEnabled(String documentId) =>
      _autoRouteDocument(documentId);

  Future<void> _autoRouteDocument(
    String documentId, {
    bool force = false,
  }) async {
    if (!isUnlocked || (!force && !settings.archiveAutoRouteEnabled)) return;
    try {
      autoRouter.lastAutoBatchId = null;
      final decision = await autoRouter.autoRouteDocument(documentId);
      if (autoRouter.lastAutoBatchId != null) {
        lastRoutingBatchId = autoRouter.lastAutoBatchId;
      }
      if (decision != null) {
        SafeLog.info(
          'AutoRouter: ${decision.source} ${(decision.confidence * 100).round()}%',
          name: 'archive',
        );
      }
    } catch (e) {
      SafeLog.warn('AutoRouter failed: ${e.runtimeType}', name: 'archive');
    }
  }

  Future<int> autoArchiveClosedDocuments() async {
    if (!isUnlocked) return 0;
    final days = settings.autoArchiveAfterDays;
    if (days <= 0) return 0;
    final count = await archiveRepo.autoArchiveClosedDocuments(afterDays: days);
    if (count > 0) await refresh();
    return count;
  }

  Future<void> archiveDocumentToFolder(
    String documentId, {
    String? folderId,
  }) async {
    if (!isUnlocked) return;
    await archiveRepo.moveDocumentToFolder(
      documentId,
      folderId ?? (await repo.loadView(documentId))?.doc.folderId,
      archived: true,
      auditEvent: 'archived',
    );
    await refresh();
  }

  Future<void> unarchiveDocument(String documentId) async {
    if (!isUnlocked) return;
    await archiveRepo.moveDocumentToFolder(
      documentId,
      (await repo.loadView(documentId))?.doc.folderId,
      archived: false,
      auditEvent: 'unarchived',
    );
    await refresh();
  }

  Future<void> moveDocumentToFolder(
    String documentId,
    String? folderId, {
    bool? archived,
  }) async {
    if (!isUnlocked) return;
    final view = await repo.loadView(documentId);
    final oldFolder = view?.doc.folderId;
    if (folderId != null && folderId != oldFolder && view != null) {
      await autoRouter.recordUserFeedback(
        documentId: documentId,
        chosenFolderId: folderId,
        rejectedFolderId: oldFolder,
      );
      if (archived != null) {
        await archiveRepo.moveDocumentToFolder(
          documentId,
          folderId,
          archived: archived,
        );
      }
    } else {
      await archiveRepo.moveDocumentToFolder(
        documentId,
        folderId,
        archived: archived,
      );
    }
    await refresh();
  }

  Future<void> setDocumentPinnedOffline(String documentId, bool pinned) async {
    if (!isUnlocked) return;
    await repo.patchDocument(
      documentId,
      DocumentsCompanion(isPinnedOffline: d.Value(pinned ? 1 : 0)),
      auditEvent: 'offline_pin_changed',
      auditPayload: {'is_pinned_offline': pinned},
    );
    await refresh();
    if (pinned) unawaited(_prefetchMissingOriginals([documentId]));
  }

  Future<void> setFolderPinnedOffline(String folderId, bool pinned) async {
    if (!isUnlocked) return;
    await blobCacheManager.markFolderPinnedOffline(folderId, pinned);
    await refresh();
    if (pinned) {
      final allFolders = await repo.db.select(repo.db.archiveFolders).get();
      final ids = <String>{folderId};
      var changed = true;
      while (changed) {
        changed = false;
        for (final f in allFolders) {
          if (f.parentId != null && ids.contains(f.parentId) && ids.add(f.id)) {
            changed = true;
          }
        }
      }
      final docIds = <String>[];
      for (final v in visibleViews) {
        if (v.doc.isDeleted == 0 &&
            ids.contains(v.doc.folderId) &&
            v.attachments.any(
              (a) =>
                  a.isDeleted == 0 &&
                  a.role != 'signature' &&
                  !repo.blobs.exists(a.blobUuid),
            )) {
          docIds.add(v.id);
        }
      }
      unawaited(_prefetchMissingOriginals(docIds));
    }
  }

  /// Downloads missing originals of pinned/hot documents on the Android
  /// on-demand client (priority-0 LAN/VPN transfer, not blocking the UI).
  Future<void> _prefetchMissingOriginals(Iterable<String> documentIds) async {
    if (!isUnlocked || kIsWeb || !Platform.isAndroid) return;
    final session = _vaultSession;
    for (final docId in documentIds) {
      if (!isUnlocked || _disposed || session != _vaultSession) return;
      DocumentView? view;
      try {
        view = await repo.loadView(docId);
      } catch (_) {
        continue;
      }
      if (view == null || view.doc.isDeleted != 0) continue;
      for (final att in view.attachments) {
        if (!isUnlocked || _disposed || session != _vaultSession) return;
        if (att.isDeleted != 0 || att.role == 'signature') continue;
        if (repo.blobs.exists(att.blobUuid)) continue;
        try {
          final plain = await _blobCacheManager?.ensureOriginalAvailable(
            att.id,
          );
          if (plain != null) plain.fillRange(0, plain.length, 0);
        } catch (_) {
          // Offline/PC unavailable: stay remote-only and refresh on demand.
          break;
        }
      }
    }
  }

  /// True when the document or any ancestor folder is pinned offline.
  Future<bool> _hasPinnedAncestorFolder(DocumentView v) async {
    var fid = v.doc.folderId;
    if (fid == null && v.doc.isPinnedOffline != 1) return false;
    if (v.doc.isPinnedOffline == 1) return true;
    final all = await repo.db.select(repo.db.archiveFolders).get();
    final byId = {for (final f in all) f.id: f};
    var guard = 0;
    while (fid != null && guard++ < 128) {
      final f = byId[fid];
      if (f == null) return false;
      if (f.isPinnedOffline == 1) return true;
      fid = f.parentId;
    }
    return false;
  }

  /// Re-derives the KEK from [password] and checks the vault KCV without
  /// mutating vault state; used for Legal Hold unlock confirmation.
  Future<bool> verifyMasterPassword(String password) async {
    final meta = vault.meta;
    if (meta == null) return false;
    Uint8List? kek;
    Uint8List? dek;
    try {
      kek = await cryptoService.deriveKek(
        password,
        meta.salt,
        params: meta.kdf,
      );
      dek = await cryptoService.unwrapKey(meta.wrappedDek, kek);
      return cryptoService.computeKcv(dek) == meta.vaultKcv;
    } catch (_) {
      return false;
    } finally {
      kek?.fillRange(0, kek.length, 0);
      dek?.fillRange(0, dek.length, 0);
    }
  }

  Future<bool> setDocumentLegalHold(
    String documentId,
    bool locked, {
    String? password,
    bool stepUpVerified = false,
  }) async {
    if (!isUnlocked) return false;
    if (!locked) {
      if (!stepUpVerified) {
        if (password == null ||
            password.isEmpty ||
            !await verifyMasterPassword(password)) {
          errorMessage = 'Неверный мастер-пароль: снять Legal Hold нельзя.';
          notifyListeners();
          return false;
        }
      }
    }
    await repo.setDocumentLegalHold(documentId, locked);
    await refresh();
    return true;
  }

  Future<PresetImportResult?> importArchivePresets({
    List<String>? presetIds,
  }) async {
    if (!isUnlocked) return null;
    final result = await routingRepo.importPresets(
      presetIds: presetIds,
      workspaceId: await repo.defaultWorkspaceId(),
    );
    await refresh();
    return result;
  }

  Future<BulkImportState?> importFolderToArchive(
    Directory directory, {
    BulkImportOptions options = const BulkImportOptions(),
    BulkImportControl? control,
    void Function(BulkImportState state)? onProgress,
  }) async {
    if (!isUnlocked || busy) return null;
    final service = BulkImportService(
      repo: repo,
      archive: archiveRepo,
      isWorkspaceAccessible: isWorkspaceAccessible,
    );
    final importedDocIds = <String>[];
    final state = await service.importDirectory(
      directory,
      options: options,
      control: control,
      onProgress: onProgress,
      onFileImported: (documentId, attachmentId) async {
        importedDocIds.add(documentId);
      },
    );
    await refresh();
    if (importedDocIds.isNotEmpty && (options.queueOcr || options.autoSort)) {
      // OCR and auto-routing run as a sequential background queue after the
      // import finishes so the progress dialog/UI never blocks per file.
      final session = _vaultSession;
      final task = _processBulkImportPostActions(
        importedDocIds,
        queueOcr: options.queueOcr,
        autoSort: options.autoSort,
        session: session,
      );
      _bulkPostActions = task;
      unawaited(
        task.whenComplete(() {
          if (identical(_bulkPostActions, task)) _bulkPostActions = null;
        }),
      );
    }
    return state;
  }

  Future<void> _processBulkImportPostActions(
    List<String> docIds, {
    required bool queueOcr,
    required bool autoSort,
    required int session,
  }) async {
    bool active() => !_disposed && isUnlocked && session == _vaultSession;
    try {
      if (queueOcr) cancelRequested = false;
      for (final docId in docIds) {
        if (!active() || cancelRequested) return;
        var hasText = false;
        if (queueOcr) {
          final view = await repo.loadView(docId);
          if (!active()) return;
          if (view == null) continue;
          final pending = view.attachments
              .where(
                (a) =>
                    a.isDeleted == 0 &&
                    const {
                      'pending',
                      'failed',
                      'cancelled',
                    }.contains(a.ocrStatus),
              )
              .toList();
          for (final att in pending) {
            if (!active() || cancelRequested) return;
            // Wait until any user-initiated OCR finishes; abort if the vault
            // is closed or the user requests cancellation.
            while (ocrRunningIds.isNotEmpty) {
              if (!active() || cancelRequested) return;
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
            if (!active() || cancelRequested) return;
            final job = await runOcrForAttachment(
              att.id,
              autoRoute: false,
              isCancelled: () => !active() || cancelRequested,
            );
            if (!active() || cancelRequested) return;
            if (job != null &&
                job.outcome.text.trim().isNotEmpty &&
                !job.outcome.preservedExistingText) {
              hasText = true;
            }
          }
        }
        if (!active() || cancelRequested) return;
        if (autoSort) {
          await _autoRouteDocument(docId, force: true);
        } else if (hasText) {
          await _autoRouteDocument(docId, force: false);
        }
      }
      if (active()) await refresh();
    } catch (e) {
      SafeLog.warn(
        'Bulk import post-actions failed: ${e.runtimeType}',
        name: 'archive',
      );
    }
  }

  Future<bool> _isHotDocumentForAutoPin(String documentId) async {
    if (!settings.archiveAutoPinHot) return false;
    DocumentView? view;
    try {
      view = await repo.loadView(documentId);
    } catch (_) {
      view = null;
    }
    if (view == null || view.doc.isDeleted != 0) return false;
    final status = view.traffic.status;
    if (const {
      TrafficStatus.overdue,
      TrafficStatus.critical,
      TrafficStatus.warning,
    }.contains(status)) {
      return true;
    }
    return view.doc.docType == 'prescription' &&
        status != TrafficStatus.done &&
        status != TrafficStatus.archived;
  }

  /// Android on-demand cache maintenance: LRU eviction by the configured
  /// budget plus safe Auto-Offload of already-synced local scans.
  Future<void> runArchiveCacheMaintenance() async {
    if (!isUnlocked) return;
    // TZ: originals live permanently on Windows primary vault; only the
    // Android on-demand client evicts/offloads cached originals.
    if (kIsWeb || !Platform.isAndroid) return;
    final manager = _blobCacheManager;
    if (manager == null) return;
    try {
      final budgetBytes =
          settings.archiveCacheLimitMb.clamp(100, 10240) * 1024 * 1024;
      await manager.evictColdCache(maxCacheBytes: budgetBytes);
      final days = settings.archiveOffloadAfterDays;
      if (days > 0) {
        await manager.offloadSyncedScans(
          keepLocalDuration: Duration(days: days),
        );
      }
      // Materialise offline pins + auto-pin for hot docs: flags protect files
      // from eviction, but missing originals must actually be downloaded.
      final prefetch = <String>[];
      for (final v in visibleViews) {
        if (v.doc.isDeleted != 0) continue;
        final missing = v.attachments.any(
          (a) =>
              a.isDeleted == 0 &&
              a.role != 'signature' &&
              !repo.blobs.exists(a.blobUuid),
        );
        if (!missing) continue;
        if (await _hasPinnedAncestorFolder(v) ||
            await _isHotDocumentForAutoPin(v.id)) {
          prefetch.add(v.id);
        }
      }
      if (prefetch.isNotEmpty) unawaited(_prefetchMissingOriginals(prefetch));
    } catch (e) {
      SafeLog.warn(
        'Archive cache maintenance failed: ${e.runtimeType}',
        name: 'archive',
      );
    }
  }

  Future<List<FtsSnippetHit>> searchSnippets(String query) async {
    if (!isUnlocked || query.trim().isEmpty) return const [];
    final visibleIds = visibleViews.map((v) => v.id).toSet();
    final hits = (await repo.db.ftsSearchSnippets(query.trim()))
        .where((h) => visibleIds.contains(h.documentId))
        .toList();
    if (hits.length >= 3 || query.trim().length < 3) return hits;
    final seen = hits.map((h) => h.documentId).toSet();
    final fuzzy = await searchFuzzyDocuments(query.trim(), limit: 15);
    for (final fh in fuzzy) {
      if (seen.add(fh.documentId)) {
        hits.add(
          FtsSnippetHit(
            documentId: fh.documentId,
            snippet: '≈ ${fh.snippet}',
            rank: -fh.score,
          ),
        );
      }
    }
    return hits;
  }

  void toggleBundleTray(String documentId) {
    if (bundleTrayIds.contains(documentId)) {
      bundleTrayIds.remove(documentId);
    } else if (viewById(documentId) != null) {
      bundleTrayIds.add(documentId);
    }
    notifyListeners();
  }

  void clearBundleTray() {
    if (bundleTrayIds.isEmpty) return;
    bundleTrayIds.clear();
    notifyListeners();
  }

  List<DocumentView> get bundleTrayViews {
    final out = <DocumentView>[];
    for (final id in bundleTrayIds) {
      final v = viewById(id);
      if (v != null) out.add(v);
    }
    return out;
  }

  /// Probes paired LAN/VPN endpoints (pinned TLS handshake endpoint) and the
  /// optional encrypted mirror folder. Used by the Archive PC status badge.
  Future<EndpointResolver> _buildPcResolver() async {
    final devices = await repo.db.select(repo.db.pairedDevices).get();
    final active = devices
        .where((d) => d.isRevoked == 0 && d.deviceRole != 'on_demand_client')
        .toList();
    final lan = <EndpointCandidate>[];
    final vpn = <EndpointCandidate>[];
    void addCandidate(
      List<EndpointCandidate> out,
      String rawHost,
      int port,
      String fp,
      EndpointTransport transport,
    ) {
      final host = rawHost.trim();
      if (host.isEmpty) return;
      final formatted = host.contains(':') && !host.startsWith('[')
          ? '[$host]'
          : host;
      try {
        final uri = Uri.parse('https://$formatted:$port');
        if (uri.host.isNotEmpty) {
          out.add(
            EndpointCandidate(
              uri: uri,
              transport: transport,
              pinnedCertSha256: fp,
            ),
          );
        }
      } catch (_) {}
    }

    for (final d in active) {
      final fp = d.certFingerprintSha256;
      addCandidate(
        lan,
        d.lastKnownIp ?? '',
        d.lastKnownPort ?? settings.syncPort,
        fp,
        EndpointTransport.lan,
      );
      addCandidate(vpn, d.vpnHost ?? '', d.vpnPort, fp, EndpointTransport.vpn);
    }
    final mirror = <EndpointCandidate>[];
    final mirrorPath = settings.syncFolderPath.trim();
    final mirrorAllowed =
        active.isEmpty || active.any((d) => d.fallbackMirrorEnabled == 1);
    if (mirrorAllowed && mirrorPath.isNotEmpty) {
      mirror.add(
        EndpointCandidate(
          uri: Uri.file(mirrorPath),
          transport: EndpointTransport.mirror,
        ),
      );
    }
    return EndpointResolver(
      lanCandidates: lan,
      vpnCandidates: vpn,
      mirrorCandidates: mirror,
      probe: _probeEndpoint,
    );
  }

  void _startPcStatusMonitor() {
    if (kIsWeb || !Platform.isAndroid) return;
    _stopPcStatusMonitor();
    final monitor = PcStatusMonitor(
      resolverProvider: _buildPcResolver,
      interval: const Duration(seconds: 20),
      onChanged: (resolved) {
        if (!isUnlocked) return;
        if (pcEndpoint.transport != resolved.transport ||
            pcEndpoint.baseUri != resolved.baseUri ||
            pcEndpoint.pinnedCertSha256 != resolved.pinnedCertSha256) {
          pcEndpoint = resolved;
          notifyListeners();
        }
      },
    );
    _pcMonitor = monitor;
    monitor.start();
  }

  void _stopPcStatusMonitor() {
    _pcMonitor?.dispose();
    _pcMonitor = null;
  }

  Future<ResolvedEndpoint> refreshPcConnection() async {
    if (!isUnlocked || pcChecking) return pcEndpoint;
    pcChecking = true;
    notifyListeners();
    try {
      final resolver = await _buildPcResolver();
      final resolved = await resolver.resolvePrimaryVault();
      pcEndpoint = resolved;
      return resolved;
    } catch (e) {
      SafeLog.warn(
        'PC endpoint probe failed: ${e.runtimeType}',
        name: 'archive',
      );
      pcEndpoint = const ResolvedEndpoint(transport: EndpointTransport.offline);
      return pcEndpoint;
    } finally {
      pcChecking = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Inspection mode (E4.1)
  // ---------------------------------------------------------------------------

  void enterInspectionMode(Iterable<String> docIds, {String title = ''}) {
    final ids = <String>{};
    for (final id in docIds) {
      if (viewById(id) != null) ids.add(id);
    }
    if (ids.isEmpty) return;
    _inspectionMode = true;
    _inspectionDocIds = ids;
    final trimmed = title.trim();
    _inspectionTitle = trimmed.isEmpty ? 'Режим показа' : trimmed;
    notifyListeners();
  }

  void enterInspectionForFolder(String folderId, {String? title}) {
    final descendants = <String>{folderId};
    var changed = true;
    while (changed) {
      changed = false;
      for (final f in archiveFolders) {
        final parent = f.parentId;
        if (parent != null &&
            descendants.contains(parent) &&
            descendants.add(f.id)) {
          changed = true;
        }
      }
    }
    final ids = <String>[
      for (final v in visibleViews)
        if (v.doc.folderId != null && descendants.contains(v.doc.folderId))
          v.id,
    ];
    String folderName = title ?? '';
    if (folderName.isEmpty) {
      for (final f in archiveFolders) {
        if (f.id == folderId) {
          folderName = f.name;
          break;
        }
      }
    }
    enterInspectionMode(
      ids,
      title: folderName.isEmpty ? 'Папка архива' : folderName,
    );
  }

  void exitInspectionMode() {
    if (!_inspectionMode) return;
    _inspectionMode = false;
    _inspectionDocIds = const {};
    _inspectionTitle = '';
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Requisites / cover letter / OCR diff / financial calendar (E3/E4)
  // ---------------------------------------------------------------------------

  String requisitesFor(DocumentView view) => RequisitesFormatter.format(
    docType: view.doc.docType,
    title: view.title,
    docNumber: view.doc.docNumber,
    issueDate: view.issueDate,
    issuer: view.doc.issuer,
    dueDate: view.effectiveDueDate ?? view.dueDate,
  );

  CoverLetterContext coverLetterContextFor(
    DocumentView view, {
    String? addressee,
    String? template,
  }) => CoverLetterContext(
    docTitle: view.title,
    docType: view.doc.docType,
    docNumber: view.doc.docNumber ?? '',
    issueDate: view.issueDate,
    issuer: view.doc.issuer ?? '',
    ownerName: view.doc.ownerName ?? '',
    dueDate: view.effectiveDueDate ?? view.dueDate,
    executedItems: [
      for (final a in view.actionItems)
        if (a.isDeleted == 0 && a.status == 'done') a.description,
    ],
    attachments: [
      for (final a in view.attachments)
        if (a.isDeleted == 0) a.originalFilename,
    ],
    today: isUnlocked ? repo.today : DateTime.now(),
    addressee: addressee,
  );

  Future<String> ocrTextForDocument(String docId) async {
    if (!isUnlocked) return '';
    final view = await repo.loadView(docId);
    if (view == null) return '';
    final parts = <String>[];
    final atts = [...view.attachments]
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    for (final a in atts) {
      if (a.isDeleted != 0) continue;
      final text = ((await repo.readOcrText(a)) ?? '').trim();
      if (text.isNotEmpty) parts.add(text);
    }
    return parts.join('\n\n');
  }

  Future<({String oldText, String newText})?> versionOcrTexts(
    String docId,
  ) async {
    if (!isUnlocked) return null;
    final view = await repo.loadView(docId);
    final parentId = view?.doc.parentVersionId;
    if (view == null || parentId == null || parentId.isEmpty) return null;
    return (
      oldText: await ocrTextForDocument(parentId),
      newText: await ocrTextForDocument(docId),
    );
  }

  List<FinancialCalendarWindow> get financialWindows {
    if (!isUnlocked)
      return FinancialCalendar.compute(const [], today: DateTime.now());
    final inputs = <FinancialCalendarInput>[];
    for (final v in visibleViews) {
      final due = v.effectiveDueDate ?? v.dueDate;
      if (due == null) continue;
      inputs.add(
        FinancialCalendarInput(
          documentId: v.id,
          title: v.title,
          category: v.doc.category ?? '',
          dueDate: due,
          costAmount: v.effectiveCost,
          costCurrency: v.effectiveCurrency,
          isDeleted: v.doc.isDeleted == 1,
          isArchived: v.isArchived,
          isDone: v.status == TrafficStatus.done,
        ),
      );
    }
    return FinancialCalendar.compute(inputs, today: repo.today);
  }

  // ---------------------------------------------------------------------------
  // Embedded Web access & TunnelManager (W2/W3, E2.3)
  // ---------------------------------------------------------------------------

  static const String _tunnelTokenKey = 'docradar.web.tunnel.token';
  static const String _telegramTokenKey = 'docradar.telegram.bot_token';
  static const String _webPinKey = 'docradar.web.pin';
  static const String _webTotpSecretKey = 'docradar.web.totp.secret';
  static const String _aiApiKeyKey = 'docradar.ai.api_key';
  String _webTotpSecret = '';
  String _aiApiKey = '';
  final AiDocumentRouter aiRouter = AiDocumentRouter();

  bool get webTotpEnabled =>
      settings.webTotpEnabled && _webTotpSecret.trim().isNotEmpty;
  String? get currentWebTotpSecret =>
      _webTotpSecret.trim().isEmpty ? null : _webTotpSecret.trim();
  String? get currentWebTotpUri {
    final sec = currentWebTotpSecret;
    if (sec == null) return null;
    return TotpService.buildOtpAuthUri(secret: sec);
  }

  AiRoutingConfig get currentAiRoutingConfig => AiRoutingConfig(
    mode: settings.aiRoutingMode,
    localPreset: settings.aiLocalPreset,
    baseUrl: settings.aiBaseUrl,
    model: settings.aiModel,
    apiKey: _aiApiKey,
    timeoutSeconds: settings.aiTimeoutSeconds,
    redactPii: settings.aiRedactPii,
    onlyFallback: settings.aiOnlyFallback,
  );

  Future<void> _loadWebTotpSecret() async {
    try {
      _webTotpSecret = ((await secureStore.read(_webTotpSecretKey)) ?? '').trim();
    } catch (_) {
      _webTotpSecret = '';
    }
  }

  Future<String> enableWebTotp() async {
    var sec = _webTotpSecret.trim();
    if (sec.isEmpty) {
      sec = TotpService.generateSecret();
      _webTotpSecret = sec;
      try {
        await secureStore.write(_webTotpSecretKey, sec);
      } catch (_) {}
    }
    await updateSettings((s) => s.webTotpEnabled = true);
    notifyListeners();
    return sec;
  }

  Future<void> disableWebTotp() async {
    await updateSettings((s) => s.webTotpEnabled = false);
    notifyListeners();
  }

  Future<String> rotateWebTotpSecret() async {
    final sec = TotpService.generateSecret();
    _webTotpSecret = sec;
    try {
      await secureStore.write(_webTotpSecretKey, sec);
    } catch (_) {}
    await updateSettings((s) => s.webTotpEnabled = true);
    notifyListeners();
    return sec;
  }

  Future<void> _loadAiApiKey() async {
    try {
      _aiApiKey = ((await secureStore.read(_aiApiKeyKey)) ?? '').trim();
    } catch (_) {
      _aiApiKey = '';
    }
  }

  Future<String> readAiApiKey() async {
    if (_aiApiKey.isNotEmpty) return _aiApiKey;
    await _loadAiApiKey();
    return _aiApiKey;
  }

  Future<void> saveAiApiKey(String key) async {
    final trimmed = key.trim();
    _aiApiKey = trimmed;
    if (trimmed.isEmpty) {
      await secureStore.delete(_aiApiKeyKey);
    } else {
      await secureStore.write(_aiApiKeyKey, trimmed);
    }
    notifyListeners();
  }

  Future<AiConnectionStatus> testAiRoutingConnection({
    AiRoutingConfig? configOverride,
  }) => aiRouter.testConnection(configOverride ?? currentAiRoutingConfig);

  Future<List<String>> fetchAiRoutingModels({
    AiRoutingConfig? configOverride,
  }) => aiRouter.listModels(configOverride ?? currentAiRoutingConfig);

  // ---------------------------------------------------------------------------
  // TZ v2.0: Power, Telegram E2EE Bridge, Hybrid AI Orchestrator, Privacy Gate,
  // Smart Inspector, Persistent RAG Chat, Semantic Version Audit & ASN
  // ---------------------------------------------------------------------------

  Future<List<PowerScheduleRow>> listPowerSchedules() async =>
      _powerService?.listSchedules() ?? const [];

  Future<PowerScheduleRow?> savePowerSchedule({
    String? id,
    required PowerTriggerMode triggerMode,
    required String cronOrTimeExpression,
    int activeDurationMinutes = 60,
    PowerCompletionPolicy completionPolicy =
        PowerCompletionPolicy.waitTasksWithCap,
    TargetPowerState targetPowerState = TargetPowerState.hibernate,
    bool startWebTunnel = true,
    bool startTgBridge = true,
    bool isEnabled = true,
  }) async {
    final s = _powerService;
    if (s == null) return null;
    final row = await s.saveSchedule(
      id: id,
      triggerMode: triggerMode,
      cronOrTimeExpression: cronOrTimeExpression,
      activeDurationMinutes: activeDurationMinutes,
      completionPolicy: completionPolicy,
      targetPowerState: targetPowerState,
      startWebTunnel: startWebTunnel,
      startTgBridge: startTgBridge,
      isEnabled: isEnabled,
    );
    notifyListeners();
    return row;
  }

  Future<void> deletePowerSchedule(String id) async {
    await _powerService?.deleteSchedule(id);
    notifyListeners();
  }

  Future<List<PowerEventRow>> listPowerEvents({int limit = 40}) async =>
      _powerService?.recentEvents(limit: limit) ?? const [];

  Future<PowerCapabilitiesReport> diagnosePowerCapabilities() async =>
      _powerService?.bridge.diagnoseCapabilities() ??
      const PowerCapabilitiesReport(
        supported: false,
        supportsS0ModernStandby: false,
        supportsS3Sleep: false,
        supportsS4Hibernate: false,
        wakeTimersEnabled: false,
        rawOutput: 'Хранилище заблокировано.',
      );

  Future<OneClickSetupResult> runOneClickPowerSetup() async {
    final s = _powerService;
    if (s == null) {
      return OneClickSetupResult(
        ok: false,
        steps: const [
          (name: 'Хранилище', ok: false, message: 'Хранилище заблокировано.'),
        ],
        capabilities: await diagnosePowerCapabilities(),
      );
    }
    final scheds = await s.listSchedules();
    final now = DateTime.now().toUtc();
    DateTime? nextWake;
    for (final row in scheds) {
      final candidate = PowerSchedulerService.computeNextWakeUtc(row, now);
      if (candidate != null &&
          (nextWake == null || candidate.isBefore(nextWake))) {
        nextWake = candidate;
      }
    }
    final res = await s.bridge.runOneClickPowerSetup(nextWakeUtc: nextWake);
    await s.logEvent(
      eventType: 'ONE_CLICK_SETUP',
      details: {'ok': res.ok, 'steps': res.steps.length},
    );
    notifyListeners();
    return res;
  }

  Future<OmniCoreStatus> refreshOmniCoreStatus() async {
    final st = await omniCore.probeAndRegister();
    notifyListeners();
    return st;
  }

  /// Fires enabled power schedules automatically while the vault is unlocked.
  void _armPowerScheduleTimer() {
    _powerScheduleTimer?.cancel();
    final now = DateTime.now().toUtc();
    _powerLastCheckUtc = now;
    _powerLastStartUtc.clear();
    _powerScheduleTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_checkPowerSchedules()),
    );
  }

  Future<void> _checkPowerSchedules() async {
    final s = _powerService;
    if (s == null || !isUnlocked) {
      _powerScheduleTimer?.cancel();
      _powerScheduleTimer = null;
      return;
    }
    final now = DateTime.now().toUtc();
    final last = _powerLastCheckUtc ?? now;
    _powerLastCheckUtc = now;
    if (s.window.active) return;
    try {
      for (final row in await s.listSchedules()) {
        final seeded = _powerLastStartUtc.putIfAbsent(row.id, () => last);
        if (PowerSchedulerService.isDue(
          row,
          lastCheckUtc: last,
          nowUtc: now,
          lastStartUtc: seeded,
        )) {
          _powerLastStartUtc[row.id] = now;
          await startPowerWindowNow(row);
          break;
        }
      }
    } catch (_) {}
  }

  Future<void> startPowerWindowNow(PowerScheduleRow schedule) async {
    final s = _powerService;
    if (s == null) return;
    await s.startWindow(schedule);
    lastPowerDecision = null;
    _powerTickTimer?.cancel();
    _powerTickTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_onPowerTick()),
    );
    notifyListeners();
  }

  Future<void> _onPowerTick() async {
    final s = _powerService;
    if (s == null || !isUnlocked) {
      _powerTickTimer?.cancel();
      _powerTickTimer = null;
      return;
    }
    // Keep the encrypted Telegram bridge queue moving during an active window.
    if (s.window.active && settings.tgBridgeChatId.trim().isNotEmpty) {
      try {
        final sched = (await s.listSchedules())
            .where((r) => r.id == s.window.scheduleId)
            .firstOrNull;
        if (sched != null && sched.startTgBridge == 1) {
          await flushTgBridgeQueue();
        }
      } catch (_) {}
    }
    final decision = await s.evaluateTick(
      hasBackgroundTasks:
          busy || importing || syncing || ocrRunningIds.isNotEmpty,
      hasActiveRemoteSessions: webAccessActive,
    );
    lastPowerDecision = decision;
    if (decision.action == PowerTickAction.enterPowerState ||
        decision.action == PowerTickAction.batteryEmergencyHibernate) {
      _powerTickTimer?.cancel();
      _powerTickTimer = null;
      await s.bridge.enterPowerState(
        decision.targetState ?? TargetPowerState.hibernate,
      );
    }
    notifyListeners();
  }

  Future<void> extendPowerWindow(int minutes) async {
    await _powerService?.extendWindow(minutes: minutes);
    lastPowerDecision = null;
    notifyListeners();
  }

  Future<void> cancelPowerSleep() async {
    _powerTickTimer?.cancel();
    _powerTickTimer = null;
    lastPowerDecision = null;
    await _powerService?.cancelPendingSleep();
    notifyListeners();
  }

  Future<({int sent, int failed, int deferred, String? error})>
  flushTgBridgeQueue() async {
    final bridge = _tgBridge;
    if (bridge == null || !isUnlocked) {
      return (sent: 0, failed: 0, deferred: 0, error: 'Хранилище заблокировано.');
    }
    final token = await telegramToken();
    final chatId = settings.tgBridgeChatId.trim().isNotEmpty
        ? settings.tgBridgeChatId.trim()
        : settings.telegramChatId.trim();
    if (token.isEmpty || chatId.isEmpty) {
      return (
        sent: 0,
        failed: 0,
        deferred: 0,
        error:
            'Укажите Bot Token (в «Настройки → Telegram») и Chat ID супергруппы.',
      );
    }
    final threadIds = <TgTopicType, int>{};
    for (final entry in settings.tgBridgeTopicIds.entries) {
      threadIds[TgTopicType.fromDb(entry.key)] = entry.value;
    }
    final transport = TelegramBotTopicTransport(
      botToken: token,
      supergroupChatId: chatId,
      topicThreadIds: threadIds,
    );
    final res = await bridge.flushQueue(
      transport: transport,
      fileNameSalt: Uint8List.fromList(utf8.encode(vault.vaultId)),
    );
    notifyListeners();
    return (
      sent: res.sent,
      failed: res.failed,
      deferred: res.deferred,
      error: null,
    );
  }

  Future<TgQueueStats> tgBridgeStats() async =>
      _tgBridge?.stats() ??
      const TgQueueStats(pending: 0, sent: 0, failed: 0);

  Future<void> enqueueSignedControlCommand(TgRemoteCommand command) async {
    final bridge = _tgBridge;
    if (bridge == null || !isUnlocked) return;
    final seq = DateTime.now().toUtc().millisecondsSinceEpoch;
    final packet = await bridge.createSignedCommand(
      command: command,
      seqNo: seq,
      controlSeed32: vault.controlAuthSeedV2,
    );
    final salt = utf8.encode(vault.vaultId);
    await bridge.enqueueControlCommand(
      packet: packet,
      tgPayloadKey32: vault.tgPayloadKeyV2,
      fileNameSalt: Uint8List.fromList(salt),
    );
    notifyListeners();
  }

  Future<List<AiProviderRow>> listAiProviders() async =>
      _aiOrchestrator?.listProviders() ?? const [];

  Future<AiProviderRow?> saveAiProvider({
    String? id,
    required String name,
    required String providerType,
    required String endpointOrBotUsername,
    required String modelId,
    String? apiKeyPlaintext,
    bool supportsVision = false,
    bool allowRedactedCloud = false,
    int priorityOrder = 100,
    bool isEnabled = true,
  }) async {
    final orch = _aiOrchestrator;
    if (orch == null) return null;
    final row = await orch.saveProvider(
      id: id,
      name: name,
      providerType: providerType,
      endpointOrBotUsername: endpointOrBotUsername,
      modelId: modelId,
      apiKeyPlaintext: apiKeyPlaintext,
      supportsVision: supportsVision,
      allowRedactedCloud: allowRedactedCloud,
      priorityOrder: priorityOrder,
      isEnabled: isEnabled,
    );
    notifyListeners();
    return row;
  }

  Future<void> setAiProviderEnabled(String id, bool enabled) async {
    await _aiOrchestrator?.setProviderEnabled(id, enabled);
    notifyListeners();
  }

  Future<void> deleteAiProvider(String id) async {
    await _aiOrchestrator?.deleteProvider(id);
    notifyListeners();
  }

  Future<AiPrivacyTier> resolveDocumentPrivacyTier(DocumentView view) async {
    final gate = _aiPrivacyGate;
    if (gate == null) return AiPrivacyTier.airgappedLocalOnly;
    final ancestors = <String>[];
    var fid = view.doc.folderId;
    var guard = 0;
    final byId = {for (final f in archiveFolders) f.id: f};
    while (fid != null && guard++ < 64) {
      ancestors.add(fid);
      fid = byId[fid]?.parentId;
    }
    return gate.resolveTier(
      documentId: view.id,
      ancestorFolderIds: ancestors,
    );
  }

  Future<void> setPrivacyRule({
    required String scopeType,
    required String scopeId,
    required AiPrivacyTier tier,
    List<String> customRedactionTerms = const [],
  }) async {
    await _aiPrivacyGate?.setRule(
      scopeType: scopeType,
      scopeId: scopeId,
      tier: tier,
      customRedactionTerms: customRedactionTerms,
    );
    notifyListeners();
  }

  Future<AiDocumentInsightRow?> loadDocumentInsight(String documentId) async =>
      _aiWorkflows?.loadInsight(documentId);

  Future<AiDocumentInsightRow> runSmartInspector(DocumentView view) async {
    final wf = _aiWorkflows;
    if (wf == null) throw StateError('Хранилище заблокировано.');
    final parts = <String>[];
    for (final a in view.attachments) {
      final t = (await repo.readOcrText(a) ?? '').trim();
      if (t.isNotEmpty) parts.add(t);
    }
    final ancestors = <String>[];
    var fid = view.doc.folderId;
    var guard = 0;
    final byId = {for (final f in archiveFolders) f.id: f};
    while (fid != null && guard++ < 64) {
      ancestors.add(fid);
      fid = byId[fid]?.parentId;
    }
    final row = await wf.inspectDocument(
      view: view,
      ocrText: parts.join('\n\n'),
      ancestorFolderIds: ancestors,
    );
    notifyListeners();
    return row;
  }

  Future<String> draftAiMotivatedResponse(DocumentView view) async {
    final wf = _aiWorkflows;
    if (wf == null) throw StateError('Хранилище заблокировано.');
    final parts = <String>[];
    for (final a in view.attachments) {
      final t = (await repo.readOcrText(a) ?? '').trim();
      if (t.isNotEmpty) parts.add(t);
    }
    return wf.draftMotivatedResponse(target: view, targetOcr: parts.join('\n\n'));
  }

  Future<List<VersionRiskItem>> auditDocumentVersionRisks(
    DocumentView currentView,
  ) async {
    final wf = _aiWorkflows;
    if (wf == null) throw StateError('Хранилище заблокировано.');
    final parentId = currentView.doc.parentVersionId;
    if (parentId == null) return const [];
    final parentView = viewById(parentId);
    if (parentView == null) return const [];
    Future<String> ocrOf(DocumentView v) async {
      final out = <String>[];
      for (final a in v.attachments) {
        final t = (await repo.readOcrText(a) ?? '').trim();
        if (t.isNotEmpty) out.add(t);
      }
      return out.join('\n\n');
    }

    final t1 = await resolveDocumentPrivacyTier(parentView);
    final t2 = await resolveDocumentPrivacyTier(currentView);
    return wf.auditVersionRisks(
      oldTitle: parentView.doc.title,
      oldOcr: await ocrOf(parentView),
      newTitle: currentView.doc.title,
      newOcr: await ocrOf(currentView),
      tier: AiPrivacyTier.strictest(t1, t2),
    );
  }

  Future<List<AiRagSessionRow>> listRagSessions() async =>
      _aiWorkflows?.listRagSessions() ?? const [];

  Future<List<AiRagMessageRow>> loadRagMessages(String sessionId) async =>
      _aiWorkflows?.loadRagMessages(sessionId) ?? const [];

  Future<void> deleteRagSession(String sessionId) async {
    await _aiWorkflows?.deleteRagSession(sessionId);
    notifyListeners();
  }

  Future<
    ({
      String sessionId,
      AiRagMessageRow assistantMessage,
      List<RagCitation> citations,
    })
  >
  sendRagMessage({
    String? sessionId,
    required String question,
    List<DocumentView>? scopeDocs,
  }) async {
    final wf = _aiWorkflows;
    if (wf == null) throw StateError('Хранилище заблокировано.');
    return wf.askRagChat(
      sessionId: sessionId,
      question: question,
      docs: scopeDocs ?? visibleViews,
      readOcr: (v) async {
        final parts = <String>[];
        for (final a in v.attachments) {
          final t = (await repo.readOcrText(a) ?? '').trim();
          if (t.isNotEmpty) parts.add(t);
        }
        return parts.join('\n\n');
      },
    );
  }

  Future<int> assignDocumentAsn(String documentId) async {
    final database = db;
    if (database == null) throw StateError('Хранилище заблокировано.');
    final asn = await AsnService.assignNextAsn(database, documentId);
    await refresh();
    return asn;
  }

  Future<Uint8List> buildAsnSeparatorPdf({int count = 1}) async {
    Uint8List? fontBytes;
    try {
      final data = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      fontBytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } catch (_) {}
    final database = db;
    final startAsn = database == null ? null : await AsnService.nextAsn(database);
    return AsnService.buildQrSeparatorPdf(
      ttfFontBytes: fontBytes,
      startAsn: startAsn,
      count: count,
    );
  }

  Future<({bool ok, String message})> pullAiOllamaModel(
    String model, {
    AiRoutingConfig? configOverride,
  }) => aiRouter.pullOllamaModel(configOverride ?? currentAiRoutingConfig, model);

  Future<({String answer, List<String> citedIds})?> askAiAboutDocuments({
    required String question,
    required List<({String id, String title, String snippet})> contexts,
  }) => aiRouter.askDocuments(
    config: currentAiRoutingConfig,
    question: question,
    contexts: contexts,
  );

  /// Runs a non-destructive multi-step diagnostic against the configured
  /// WebDAV server (`PROPFIND` → `MKCOL` → `PUT/GET` → `DELETE`).
  Future<WebDavDiagnosticReport> testWebDavConnectionFull({
    String? folderOverride,
  }) async {
    final url = settings.webdavUrl.trim();
    if (url.isEmpty) {
      return const WebDavDiagnosticReport(
        steps: [
          WebDavDiagnosticStep(
            name: 'Конфигурация',
            ok: false,
            message: 'Не указан адрес WebDAV в настройках резервных копий.',
          ),
        ],
      );
    }
    final portableErr = _portableWebDavError(url);
    if (portableErr != null) {
      return WebDavDiagnosticReport(
        steps: [
          WebDavDiagnosticStep(
            name: 'Безопасность',
            ok: false,
            message: portableErr,
          ),
        ],
      );
    }
    final password = await secureStore.read('docradar.webdav.password') ?? '';
    final folder = (folderOverride ?? settings.webdavSyncFolder).trim();
    final store = WebDavSyncStore(
      url: url,
      user: settings.webdavUser,
      password: password,
      folder: folder.isEmpty ? 'docradar-sync' : folder,
    );
    return store.runDiagnostic();
  }

  /// Creates or updates a user-defined [InspectionChecklist] persisted in
  /// `saved_presets`.
  Future<InspectionChecklist> saveInspectionChecklist({
    String? id,
    required String name,
    String description = '',
    required List<InspectionChecklistItem> items,
  }) async {
    final repository = repo;
    final cleanName = name.trim().isEmpty ? 'Мой чек-лист' : name.trim();
    final payload = InspectionChecklist(
      id: id ?? '',
      name: cleanName,
      description: description.trim(),
      items: items,
    ).toJson();
    if (id == null || id.isEmpty) {
      final preset = await repository.savePreset(
        InspectionChecklist.presetType,
        cleanName,
        payload,
      );
      await refresh();
      return InspectionChecklist.fromPreset(
        id: preset.id,
        name: preset.name,
        config: payload,
      );
    }
    await repository.updatePreset(id, cleanName, payload);
    await refresh();
    return InspectionChecklist.fromPreset(
      id: id,
      name: cleanName,
      config: payload,
    );
  }

  Future<void> deleteInspectionChecklist(String id) async {
    if (id.startsWith('builtin_')) return;
    await repo.deletePreset(id);
    await refresh();
  }

  /// Builds a printable Russian «Акт о выделении к уничтожению» PDF using the
  /// bundled Cyrillic Roboto font.
  Future<Uint8List> buildDestructionActPdf(
    List<DocumentView> docs, {
    String organization = 'Организация',
    String actNumber = '1',
  }) async {
    Uint8List? fontBytes;
    try {
      final data = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      fontBytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } catch (_) {}
    return DestructionActService.buildPdf(
      docs,
      ttfFontBytes: fontBytes,
      organization: organization,
      actNumber: actNumber,
    );
  }
  static const String _quickStartPasswordKey = 'docradar.quickstart.password';
  String _webAccessPin = '';
  static final RegExp _webPinPattern = RegExp(r'^\d{6}$');

  Future<void> _loadQuickStartState() async {
    try {
      final pw = (await secureStore.read(_quickStartPasswordKey))?.trim() ?? '';
      hasQuickStartKey = pw.isNotEmpty;
    } catch (_) {
      hasQuickStartKey = false;
    }
  }

  /// Generates a strong random local password, creates & opens the vault,
  /// seeds the full starter pack (folders, smart folders, AutoRouter rules,
  /// tags, 8 demo documents with PDFs/OCR/signatures/diff/Legal Hold and 3
  /// dossiers) and prepares 1-click remote Web access with zero user input.
  Future<bool> quickStartVault({bool autoStartWebAccess = true}) async {
    if (busy) return false;
    errorMessage = null;
    _setBusy(true, 'Подготовка готового рабочего пространства');
    try {
      const alphabet =
          'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789!@#\$%^&*-_';
      final rnd = Random.secure();
      final password = List<String>.generate(
        24,
        (_) => alphabet[rnd.nextInt(alphabet.length)],
      ).join();
      await vault.createVault(password);
      await secureStore.write(_quickStartPasswordKey, password);
      hasQuickStartKey = true;
      onboardingRecoveryKey = null;
      await _openVault();
      await StarterPackService.seedReadyWorkspace(controller: this);
      settings.webAccessMode = 'quick';
      if (autoStartWebAccess) {
        settings.webAccessEnabled = true;
      }
      await _persistSettingsQuietly();
      if (autoStartWebAccess &&
          !kIsWeb &&
          (Platform.isWindows || Platform.isLinux || Platform.isMacOS) &&
          !Platform.environment.containsKey('FLUTTER_TEST')) {
        unawaited(startWebAccess(modeOverride: TunnelMode.quick));
      }
      return true;
    } catch (e) {
      errorMessage = _friendlyError(e);
      return false;
    } finally {
      _setBusy(false);
    }
  }

  Future<bool> unlockWithQuickStart() async {
    if (busy) return false;
    String pw = '';
    try {
      pw = (await secureStore.read(_quickStartPasswordKey)) ?? '';
    } catch (_) {}
    if (pw.isEmpty) {
      hasQuickStartKey = false;
      errorMessage = 'Ключ быстрого входа не найден. Введите мастер-пароль.';
      notifyListeners();
      return false;
    }
    return unlock(pw);
  }

  Future<void> disableQuickStartPassword() async {
    try {
      await secureStore.delete(_quickStartPasswordKey);
    } catch (_) {}
    hasQuickStartKey = false;
    notifyListeners();
  }

  /// Idempotently populates the unlocked vault with all preset folders, smart
  /// folders, AutoRouter rules, starter tags, demo documents and dossiers.
  Future<StarterPackResult?> populateStarterWorkspace() async {
    if (!isUnlocked || busy) return null;
    _setBusy(true, 'Заполнение готового комплекта');
    try {
      return await StarterPackService.seedReadyWorkspace(controller: this);
    } catch (e) {
      errorMessage = _friendlyError(e);
      return null;
    } finally {
      _setBusy(false);
    }
  }

  /// True when the compiled Flutter Web client (`web_client/index.html` or
  /// `build/web/index.html`) is available for the embedded server to serve.
  bool get isWebClientBuilt {
    try {
      final dir = _resolveWebClientDir();
      return File(p.join(dir.path, 'index.html')).existsSync();
    } catch (_) {
      return false;
    }
  }

  Future<void> _loadWebAccessPin() async {
    String stored = '';
    try {
      stored = ((await secureStore.read(_webPinKey)) ?? '').trim();
    } catch (_) {}
    final legacy = settings.webAccessPin.trim();
    var migrated = false;
    if (_webPinPattern.hasMatch(stored)) {
      _webAccessPin = stored;
      migrated = true;
    } else if (_webPinPattern.hasMatch(legacy)) {
      _webAccessPin = legacy;
      try {
        await secureStore.write(_webPinKey, legacy);
        migrated = true;
      } catch (_) {
        // Keep the legacy fallback in config.json until the secure store works.
      }
    } else {
      _webAccessPin = '';
    }
    if (migrated && settings.webAccessPin.isNotEmpty) {
      settings.webAccessPin = '';
      try {
        await settings.save(settingsFile);
      } catch (_) {}
    }
  }

  String ensureWebPin() {
    final current = _webAccessPin.trim();
    if (_webPinPattern.hasMatch(current)) return current;
    final pin = WebAuthService.generatePin();
    _webAccessPin = pin;
    unawaited(_persistGeneratedPin(pin));
    return pin;
  }

  Future<void> _persistGeneratedPin(String pin) async {
    try {
      await secureStore.write(_webPinKey, pin);
      if (settings.webAccessPin.isNotEmpty) {
        settings.webAccessPin = '';
        await _persistSettingsQuietly();
      }
    } catch (_) {
      if (isPortable) {
        // Portable invariant: never write the web PIN in plaintext into
        // data/config.json. Keep it in memory for the current session only.
        SafeLog.warn(
          'Portable secure store failed; web PIN kept in memory only',
          name: 'web',
        );
        return;
      }
      // Secure storage unavailable: keep an old-build fallback so the user
      // does not lose access to the web PIN; migrated on next successful init.
      settings.webAccessPin = pin;
      await _persistSettingsQuietly(includeLegacyWebPin: true);
    }
  }

  String get currentWebAccessPin => ensureWebPin();

  Future<void> _persistSettingsQuietly({
    bool includeLegacyWebPin = false,
  }) async {
    try {
      await settings.save(
        settingsFile,
        includeLegacyWebPin: includeLegacyWebPin,
      );
    } catch (_) {}
  }

  Directory _resolveWebClientDir() {
    final candidates = <Directory>[
      if (pathsResolver != null)
        Directory(p.join(pathsResolver!.executableDir.path, 'web_client')),
      Directory(p.join(appDir.path, 'web_client')),
      Directory(p.join(Directory.current.path, 'build', 'web')),
    ];
    for (final dir in candidates) {
      if (dir.existsSync()) return dir;
    }
    return candidates.first;
  }

  TunnelMode _parseTunnelMode(String raw) => switch (raw.trim().toLowerCase()) {
    'named' => TunnelMode.named,
    'tailscale' => TunnelMode.tailscale,
    _ => TunnelMode.quick,
  };

  Future<void> _ensureWebServerStarted() async {
    if (webAccessServer?.isRunning == true) return;
    ensureWebPin();
    final auth = WebAuthService(
      db: repo.db,
      pinProvider: ensureWebPin,
      totpSecretProvider: () => settings.webTotpEnabled ? _webTotpSecret : null,
      idleTimeoutMinutes: () => _webSessionIdleLimitMinutes,
    );
    final backend = WebVaultBackend(
      repo: repo,
      vault: vault,
      deviceName: device.name,
      schemaVersion: 5,
      idleTimeoutMinutes: () => settings.webIdleTimeoutMinutes,
      onImported: (docId, attId) {
        unawaited(_onWebImported(docId, attId));
      },
      isVisible: isViewAccessible,
      isWorkspaceAccessible: (id) =>
          !inspectionMode && isWorkspaceAccessible(id),
      canUpload: () => !inspectionMode,
      releasesProvider: (refresh) => webReleasesPayload(refresh: refresh),
    );
    final server = WebAccessServer(
      webClientDir: _resolveWebClientDir(),
      auth: auth,
      backend: backend,
      port: settings.webAccessPort,
      version: appVersionName,
    );
    await server.start();
    webAccessServer = server;
    _webAuth = auth;
  }

  void _startWebSupervisor() {
    _webSupervisorTimer?.cancel();
    _webSupervisorTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_webSupervisorTick()),
    );
  }

  void _stopWebSupervisor() {
    _webSupervisorTimer?.cancel();
    _webSupervisorTimer = null;
  }

  Future<String> _prepareCloudflaredBinary(TunnelMode mode) async {
    if (mode == TunnelMode.tailscale || !Platform.isWindows) {
      return 'cloudflared';
    }
    final exe = await cloudflaredDownloader.ensureBinary(appDir: appDir);
    return exe.path;
  }

  String _resolveTailscalePath() {
    if (Platform.isWindows) {
      for (final candidate in const [
        r'C:\Program Files\Tailscale\tailscale.exe',
        r'C:\Program Files (x86)\Tailscale\tailscale.exe',
      ]) {
        if (File(candidate).existsSync()) return candidate;
      }
    }
    return 'tailscale';
  }

  Future<TunnelState> _launchSupervisedTunnel({
    required TunnelMode mode,
    required String token,
    required String domain,
    required String cloudflaredPath,
  }) async {
    await _tunnelSub?.cancel();
    _tunnelSub = null;
    final oldTunnel = tunnelManager;
    tunnelManager = null;
    if (oldTunnel != null) {
      await oldTunnel.stop();
      await oldTunnel.dispose();
    }
    final server = webAccessServer;
    if (server == null || !server.isRunning) {
      return const TunnelState(status: TunnelStatus.offline);
    }
    final tunnel = TunnelManager(
      localPort: server.actualPort,
      cloudflaredPath: cloudflaredPath,
      tailscalePath: _resolveTailscalePath(),
      preferredProtocol: 'http2',
      // Quick Tunnel DNS may need tens of seconds to propagate; the health
      // check retries until this deadline (with a DoH fallback).
      healthTimeout: const Duration(seconds: 60),
      keepAlive: true,
      monitorInterval: const Duration(seconds: 30),
      restartBackoff: const <Duration>[
        Duration(seconds: 2),
        Duration(seconds: 5),
        Duration(seconds: 15),
        Duration(seconds: 30),
      ],
    );
    tunnelManager = tunnel;
    _tunnelSub = tunnel.stream.listen((state) {
      if (!_webAccessDesired || _disposed) return;
      if (state.status == TunnelStatus.online) {
        webAccessMessage = null;
        unawaited(
          DesktopService.instance.updateWebAccessStatus(state.publicUrl),
        );
      } else if (state.status == TunnelStatus.starting) {
        webAccessMessage = state.message == 'reconnecting'
            ? 'Локальный сервер активен (${webAccessLocalUrl ?? ''}). Переподключение туннеля…'
            : null;
      } else if (state.status == TunnelStatus.error) {
        webAccessMessage =
            'Локальный сервер активен (${webAccessLocalUrl ?? ''}). Ошибка туннеля (${state.message ?? 'неизвестно'}) — автоповтор…';
      } else if (state.status == TunnelStatus.offline) {
        unawaited(
          DesktopService.instance.updateWebAccessStatus(webAccessLocalUrl),
        );
      }
      notifyListeners();
    });
    return tunnel.start(
      mode: mode,
      token: token.isEmpty ? null : token,
      domain: domain.isEmpty ? null : domain,
    );
  }

  Future<void> _webSupervisorTick() async {
    if (_webSupervisorBusy ||
        webAccessBusy ||
        !_webAccessDesired ||
        !isUnlocked ||
        _disposed) {
      return;
    }
    _webSupervisorBusy = true;
    final gen = _webStartGen;
    bool stale() =>
        _disposed || !isUnlocked || !_webAccessDesired || gen != _webStartGen;
    try {
      final mode = _webDesiredMode ?? _parseTunnelMode(settings.webAccessMode);
      final token =
          _webDesiredToken ??
          ((await secureStore.read(_tunnelTokenKey)) ?? '').trim();
      final domain = (_webDesiredDomain ?? settings.webAccessDomain).trim();
      if (stale()) return;

      var serverRestarted = false;
      if (webAccessServer?.isRunning != true) {
        try {
          await _ensureWebServerStarted();
          serverRestarted = true;
          if (stale()) {
            await webAccessServer?.stop();
            return;
          }
          SafeLog.info('Web server auto-restarted by supervisor', name: 'web');
          unawaited(
            DesktopService.instance.updateWebAccessStatus(
              webAccessPublicUrl ?? webAccessLocalUrl,
            ),
          );
          notifyListeners();
        } catch (e) {
          webAccessMessage =
              'Автовосстановление сервера не удалось: ${_friendlyError(e)}. Повтор через 15 с…';
          notifyListeners();
          return;
        }
      }

      if (tunnelManager == null || serverRestarted) {
        try {
          final cloudflaredPath = await _prepareCloudflaredBinary(mode);
          if (stale()) return;
          await _launchSupervisedTunnel(
            mode: mode,
            token: token,
            domain: domain,
            cloudflaredPath: cloudflaredPath,
          );
        } catch (e) {
          if (stale()) return;
          webAccessMessage =
              'Локальный сервер работает (${webAccessLocalUrl ?? ''}). Ожидание сети для туннеля…';
          notifyListeners();
        }
      }
    } finally {
      _webSupervisorBusy = false;
    }
  }

  /// Convenience 1-click toggle used by desktop Dashboard/Sidebar controls.
  Future<String?> toggleWebAccess() async {
    if (webAccessActive) {
      await stopWebAccess();
      return null;
    }
    return startWebAccess();
  }

  Future<String?> startWebAccess({
    TunnelMode? modeOverride,
    String? tokenOverride,
    String? domainOverride,
    bool persistEnabled = true,
  }) async {
    if (!isUnlocked) return 'Хранилище заблокировано.';
    if (kIsWeb ||
        !(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return 'Веб-доступ доступен только на ПК (Windows).';
    }
    if (webAccessBusy) return 'Настройка веб-доступа уже выполняется.';
    webAccessBusy = true;
    final gen = ++_webStartGen;
    bool stale() => _disposed || !isUnlocked || gen != _webStartGen;
    webAccessMessage = null;
    notifyListeners();
    try {
      final mode = modeOverride ?? _parseTunnelMode(settings.webAccessMode);
      final token =
          tokenOverride ??
          ((await secureStore.read(_tunnelTokenKey)) ?? '').trim();
      final domain = (domainOverride ?? settings.webAccessDomain).trim();
      if (stale()) return 'Веб-доступ остановлен.';
      if (mode == TunnelMode.named &&
          (token.isEmpty || domain.isEmpty)) {
        final msg = 'Для Named Tunnel укажите домен и Cloudflare Tunnel Token.';
        webAccessMessage = msg;
        notifyListeners();
        return msg;
      }

      await _ensureWebServerStarted();
      if (stale()) {
        await webAccessServer?.stop();
        webAccessServer = null;
        _webAuth = null;
        return 'Веб-доступ остановлен.';
      }

      _webAccessDesired = true;
      _webDesiredMode = mode;
      _webDesiredToken = token;
      _webDesiredDomain = domain;
      if (persistEnabled) {
        settings.webAccessEnabled = true;
        settings.webAccessMode = mode.name;
        await _persistSettingsQuietly();
      }
      _startWebSupervisor();
      unawaited(
        DesktopService.instance.updateWebAccessStatus(webAccessLocalUrl),
      );
      notifyListeners();

      String cloudflaredPath;
      try {
        cloudflaredPath = await _prepareCloudflaredBinary(mode);
        if (stale()) return 'Веб-доступ остановлен.';
      } catch (e) {
        if (stale()) return 'Веб-доступ остановлен.';
        webAccessMessage =
            'Локальный сервер работает (${webAccessServer!.localUrl}). Ожидание сети для запуска туннеля…';
        notifyListeners();
        return null;
      }

      final state = await _launchSupervisedTunnel(
        mode: mode,
        token: token,
        domain: domain,
        cloudflaredPath: cloudflaredPath,
      );
      if (stale()) {
        await stopWebAccess(disableSetting: false);
        return 'Веб-доступ остановлен.';
      }
      if (state.status == TunnelStatus.online) {
        webAccessMessage = null;
        unawaited(
          DesktopService.instance.updateWebAccessStatus(state.publicUrl),
        );
      } else {
        // Keep both the local server and keepAlive tunnel watchdog running
        // until the user explicitly stops Web access.
        webAccessMessage =
            'Локальный сервер активен (${webAccessServer!.localUrl}). Туннель переподключается автоматически…';
        unawaited(
          DesktopService.instance.updateWebAccessStatus(webAccessLocalUrl),
        );
      }
      notifyListeners();
      return null;
    } catch (e) {
      if (!_webAccessDesired) {
        await stopWebAccess(disableSetting: false);
      }
      webAccessMessage = _friendlyError(e);
      notifyListeners();
      return webAccessMessage;
    } finally {
      webAccessBusy = false;
      notifyListeners();
    }
  }

  Future<void> stopWebAccess({bool disableSetting = true}) async {
    _webStartGen++;
    _webAccessDesired = false;
    _webDesiredMode = null;
    _webDesiredToken = null;
    _webDesiredDomain = null;
    _stopWebSupervisor();
    await _tunnelSub?.cancel();
    _tunnelSub = null;
    final tunnel = tunnelManager;
    tunnelManager = null;
    if (tunnel != null) {
      try {
        await tunnel.stop();
        await tunnel.dispose();
      } catch (_) {}
    }
    final server = webAccessServer;
    webAccessServer = null;
    _webAuth = null;
    if (server != null) {
      try {
        await server.stop();
      } catch (e) {
        SafeLog.warn('Web server stop failed: ${e.runtimeType}', name: 'web');
      }
    }
    if (disableSetting && settings.webAccessEnabled) {
      settings.webAccessEnabled = false;
      await _persistSettingsQuietly();
    }
    webAccessMessage = null;
    unawaited(DesktopService.instance.updateWebAccessStatus(null));
    notifyListeners();
  }

  Future<void> saveTunnelToken(String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      await secureStore.delete(_tunnelTokenKey);
    } else {
      await secureStore.write(_tunnelTokenKey, trimmed);
    }
  }

  Future<String> readTunnelToken() async =>
      ((await secureStore.read(_tunnelTokenKey)) ?? '').trim();

  Future<String> rotateWebAccessPin() async {
    final pin = WebAuthService.generatePin();
    _webAccessPin = pin;
    await _persistGeneratedPin(pin);
    await revokeAllWebSessions();
    return pin;
  }

  Future<List<WebSession>> webSessions({int limit = 20}) async {
    final repository = _repo;
    if (repository == null) return const [];
    final auth =
        _webAuth ??
        WebAuthService(
          db: repository.db,
          pinProvider: ensureWebPin,
          idleTimeoutMinutes: () => _webSessionIdleLimitMinutes,
        );
    return auth.recentSessions(limit: limit);
  }

  Future<int> revokeAllWebSessions() async {
    final repository = _repo;
    if (repository == null) return 0;
    final auth =
        _webAuth ??
        WebAuthService(
          db: repository.db,
          pinProvider: ensureWebPin,
          idleTimeoutMinutes: () => _webSessionIdleLimitMinutes,
        );
    final n = await auth.revokeAll();
    if (isUnlocked) await refresh();
    return n;
  }

  Future<void> _onWebImported(String docId, String attachmentId) async {
    if (!isUnlocked) return;
    await refresh();
    unawaited(() async {
      try {
        final view = await repo.loadView(docId);
        Attachment? att;
        for (final a in view?.attachments ?? const <Attachment>[]) {
          if (a.id == attachmentId) att = a;
        }
        if (att == null) return;
        final store = blobs;
        if (store == null) return;
        File? tmp;
        try {
          tmp = await store.decryptToTemp(
            att.blobUuid,
            repo.dek,
            filename: att.originalFilename,
            expectedSha256: att.sha256Hash,
          );
          final outcome = await ocr.recognizeFile(
            tmp,
            filename: att.originalFilename,
            mimeType: att.mimeType,
            options: settings.ocrOptions,
          );
          await repo.updateAttachmentOcr(
            att.id,
            ocrText: outcome.text,
            qualityScore: outcome.qualityScore,
            status: outcome.dbStatus,
            pageCount: outcome.pageCount > 0 ? outcome.pageCount : 1,
          );
          if (outcome.text.trim().isNotEmpty) {
            final suggestions = OcrFieldParser(calendar: calendar)
                .parse(outcome.text, today: repo.today);
            await _applySuggestions(
              docId,
              suggestions,
              fallbackTitle: att.originalFilename,
            );
          }
          await _autoRouteIfEnabled(docId);
        } finally {
          if (tmp != null) store.deleteTempFile(tmp);
        }
        await refresh();
      } catch (e) {
        SafeLog.warn(
          'Web import post-processing failed: ${e.runtimeType}',
          name: 'web',
        );
      }
    }());
  }

  // ---------------------------------------------------------------------------
  // Telegram backup alerts & Wake-on-LAN (E5)
  // ---------------------------------------------------------------------------

  Future<String> telegramToken() async =>
      ((await secureStore.read(_telegramTokenKey)) ?? '').trim();

  Future<void> saveTelegramToken(String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      await secureStore.delete(_telegramTokenKey);
    } else {
      await secureStore.write(_telegramTokenKey, trimmed);
    }
  }

  Future<bool> sendTelegramTest() async {
    if (kIsWeb ||
        !(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return false;
    }
    final token = await telegramToken();
    return telegramNotifier.sendTest(
      enabled: settings.telegramEnabled,
      token: token,
      chatId: settings.telegramChatId,
    );
  }

  Future<void> _maybeSendTelegramAlerts(NotificationPlan plan) async {
    if (kIsWeb ||
        !(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return;
    }
    if (!settings.telegramEnabled) return;
    final chatId = settings.telegramChatId.trim();
    if (chatId.isEmpty) return;
    final token = await telegramToken();
    if (token.isEmpty) return;
    final now = DateTime.now();
    final items = <TelegramAlertItem>[];
    for (final v in visibleViews) {
      if (v.isInbox || v.isArchived) continue;
      if (v.status == TrafficStatus.done ||
          v.status == TrafficStatus.archived) {
        continue;
      }
      if (v.effectiveDueDate == null) continue;
      final category = (v.doc.category ?? '').trim();
      items.add(
        TelegramAlertItem(
          title: v.title,
          category: category.isNotEmpty ? category : v.docTypeRu,
          daysLeft: v.daysLeft,
        ),
      );
    }
    if (items.isEmpty) return;
    items.sort(
      (a, b) => (a.daysLeft ?? 999999).compareTo(b.daysLeft ?? 999999),
    );
    String two(int n) => n.toString().padLeft(2, '0');
    final dayKey = '${now.year}-${two(now.month)}-${two(now.day)}';
    if (settings.dailyDigestEnabled &&
        now.hour >= settings.digestHour &&
        settings.telegramLastDigestDate != dayKey) {
      final sent = await telegramNotifier.sendDigest(
        enabled: true,
        token: token,
        chatId: chatId,
        items: items,
        now: now,
      );
      if (sent) {
        await updateSettings((s) => s.telegramLastDigestDate = dayKey);
      }
    }
    final critical = items
        .where((item) => item.daysLeft != null && item.daysLeft! <= 3)
        .toList();
    if (critical.isNotEmpty) {
      final key = critical.map((e) => '${e.category}:${e.daysLeft}').join('|');
      if (key != settings.telegramLastUrgentKey) {
        final sent = await telegramNotifier.sendList(
          enabled: true,
          token: token,
          chatId: chatId,
          items: critical,
          now: now,
        );
        if (sent) {
          await updateSettings((s) => s.telegramLastUrgentKey = key);
        }
      }
    }
  }

  Future<String?> wakePc() async {
    final devices = await pairedDevices();
    final macs = <String>[];
    for (final d in devices) {
      if (d.isRevoked != 0) continue;
      final mac = (d.macAddress ?? '').trim();
      if (mac.isNotEmpty && !macs.contains(mac)) macs.add(mac);
    }
    if (macs.isEmpty) {
      return 'MAC-адрес ПК неизвестен. Перепривяжите ПК через QR-код в разделе «Синхронизация».';
    }
    final svc = WakeOnLanService();
    var sent = false;
    final broadcasts = <String>{'255.255.255.255'};
    for (final d in devices) {
      if (d.isRevoked != 0) continue;
      final ip = (d.lastKnownIp ?? '').trim();
      final parts = ip.split('.');
      if (parts.length == 4 && parts.every((p) => int.tryParse(p) != null)) {
        broadcasts.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
      }
    }
    for (final mac in macs) {
      for (final b in broadcasts) {
        if (await svc.send(mac, broadcastAddress: b)) sent = true;
      }
    }
    return sent
        ? null
        : 'Не удалось отправить Magic Packet. Проверьте подключение к локальной сети.';
  }

  Future<bool> _probeEndpoint(Uri uri, String? pinnedSha256) async {
    if (uri.scheme == 'file') {
      try {
        return Directory(uri.toFilePath()).existsSync();
      } catch (_) {
        return false;
      }
    }
    final client = createPinnedHttpClient(
      pinnedSha256Hex: pinnedSha256 ?? '',
      allowUnpinned: (pinnedSha256 ?? '').isEmpty,
      connectTimeout: const Duration(milliseconds: 700),
    );
    try {
      final req = await client
          .getUrl(uri.resolve('/api/v1/handshake'))
          .timeout(const Duration(milliseconds: 700));
      final resp = await req.close().timeout(const Duration(milliseconds: 800));
      await resp.drain<void>();
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Graceful shutdown for window close/tray Quit: locks the vault, stops the
  /// tunnel/server and scrubs temporary decrypted files before process exit.
  Future<void> prepareForExit() async {
    try {
      if (stage == VaultStage.unlocked || _repo != null) {
        await lock();
      } else {
        await stopWebAccess(disableSetting: false);
        await DatabaseKillSwitch.scrubVaultTemp(vaultDir);
      }
    } catch (_) {}
  }

  void dispose() {
    _disposed = true;
    _vaultSession++;
    _onDemandPriorityDepth = 0;
    _bulkPostActions = null;
    _stopPcStatusMonitor();
    _refreshDebounce?.cancel();
    _snoozeTimer?.cancel();
    _snoozeTimer = null;
    _notificationsDebounce?.cancel();
    _notificationsDebounce = null;
    _alertTimer?.cancel();
    _alertTimer = null;
    _liveReconnect?.cancel();
    _linkSub?.cancel();
    _updateTimer?.cancel();
    _updateTimer = null;
    _updateKickTimer?.cancel();
    _updateKickTimer = null;
    _powerTickTimer?.cancel();
    _powerTickTimer = null;
    _powerScheduleTimer?.cancel();
    _powerScheduleTimer = null;
    unawaited(_syncDiscovery.dispose());
    _webAccessDesired = false;
    _stopWebSupervisor();
    unawaited(_tunnelSub?.cancel());
    final tunnel = tunnelManager;
    tunnelManager = null;
    if (tunnel != null) unawaited(tunnel.dispose());
    final server = webAccessServer;
    webAccessServer = null;
    if (server != null) unawaited(server.stop());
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
