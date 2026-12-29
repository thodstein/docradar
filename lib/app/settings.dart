import 'dart:convert';
import 'dart:io';

import '../core/ocr/ocr_options.dart';

/// Non-sensitive local preferences persisted next to the vault.
/// They never contain document content, passwords or key material.
class AppSettings {
  AppSettings({
    this.themeMode = 'system',
    this.themeAccent = 'petrol',
    this.themeDensity = 'standard',
    this.highContrast = false,
    this.notificationsEnabled = true,
    this.hideNotificationTitles = false,
    this.reminderDaysBefore = 3,
    this.dailyDigestEnabled = true,
    this.digestHour = 9,
    this.digestMinute = 0,
    this.trayEnabled = true,
    this.minimizeToTray = true,
    this.autostart = false,
    this.panicHotkeyEnabled = true,
    this.lockOnHide = false,
    this.autoLockMinutes = 5,
    this.pauseAutoLockMinutes = 1,
    this.secureScreen = true,
    this.trashRetentionDays = 90,
    this.telegramEnabled = false,
    this.telegramChatId = '',
    this.telegramLastDigestDate = '',
    this.telegramLastUrgentKey = '',
    this.tgBridgeChatId = '',
    this.tgBridgeTopicIds = const {},
    this.webAccessEnabled = false,
    this.webAccessPort = 47821,
    this.webAccessPin = '',
    this.webAccessMode = 'quick',
    this.webAccessDomain = '',
    this.webIdleTimeoutMinutes = 10,
    this.webTotpEnabled = false,
    this.quietHoursEnabled = false,
    this.quietStartHour = 23,
    this.quietEndHour = 8,
    this.syncPort = 47653,
    this.lastBackupAt,
    this.webdavUrl = '',
    this.webdavUser = '',
    this.webdavFolder = 'docradar-backups',
    this.webdavSyncFolder = 'docradar-sync',
    this.webdavRetention = 7,
    this.backupAutoEnabled = false,
    this.backupIntervalDays = 1,
    this.backupRetention = 10,
    this.watchFolderEnabled = false,
    this.watchFolderPath = '',
    this.watchFolderAction = 'move',
    this.syncFolderPath = '',
    this.syncDownloadPolicy = 'hybrid',
    this.autoUpdateEnabled = true,
    this.autoUpdateFolder = '',
    this.autoUpdateAutoInstall = false,
    this.autoUpdateOnlineEnabled = true,
    this.autoUpdateMirrorUrl = '',
    List<String>? registryColumns,
    this.registryGroupBy = 'none',
    this.ocrLanguage = 'rus+eng',
    this.ocrPsm = 6,
    this.ocrPreprocess = 'auto',
    this.ocrAutoCrop = true,
    this.ocrDeskew = true,
    this.ocrRetryLowQuality = true,
    this.ocrAutoRotate90 = true,
    this.ocrMaxPages = 40,
    this.ocrRasterDpi = 250,
    this.ocrAutoOnImport = true,
    this.scanDefaultFilter = 'bw',
    this.scanAutoCrop = true,
    this.scanAutoStraighten = true,
    this.archiveAutoRouteEnabled = true,
    this.autoArchiveAfterDays = 0,
    this.routingHighThreshold = 0.80,
    this.routingMediumThreshold = 0.50,
    this.archiveCacheLimitMb = 500,
    this.archiveOffloadAfterDays = 7,
    this.archiveAutoPinHot = false,
    this.aiRoutingMode = 'off',
    this.aiLocalPreset = 'ollama',
    this.aiBaseUrl = 'http://127.0.0.1:11434',
    this.aiModel = '',
    this.aiTimeoutSeconds = 20,
    this.aiRedactPii = true,
    this.aiOnlyFallback = true,
  }) : registryColumns = registryColumns ?? const [];

  String themeMode; // system | light | dark

  /// Accent palette id (`petrol` | `indigo` | `emerald` | `amber`).
  String themeAccent;

  /// UI density id (`compact` | `standard` | `comfortable`).
  String themeDensity;

  /// Increases border and secondary-text contrast for low-vision users.
  bool highContrast;

  bool notificationsEnabled;

  /// Privacy mode for lock screen/notification shade: hide document titles
  /// and numbers from notification titles/bodies (payload keeps the doc id).
  bool hideNotificationTitles;

  int reminderDaysBefore;
  bool dailyDigestEnabled;
  int digestHour;
  int digestMinute;
  bool trayEnabled;
  bool minimizeToTray;
  bool autostart;
  bool panicHotkeyEnabled;
  bool lockOnHide;

  /// Inactivity auto-lock timeout in minutes; 0 means "never".
  int autoLockMinutes;

  /// Auto-lock delay when the app is sent to background (`paused`):
  /// 0 = immediately, 1 / 5 / 15 minutes (default 1).
  int pauseAutoLockMinutes;

  /// Android FLAG_SECURE (hide the app preview in the recents/overview).
  bool secureScreen;

  /// Trash auto-purge retention: 30 / 90 days, 0 = keep forever.
  int trashRetentionDays;

  /// Optional Telegram backup alerts (PC only, off by default). Only the
  /// Chat ID is stored here; the Bot Token lives in OS secure storage.
  bool telegramEnabled;
  String telegramChatId;
  String telegramLastDigestDate;
  String telegramLastUrgentKey;

  /// Non-secret Telegram E2EE Bridge supergroup & topic thread IDs.
  /// Bot token lives strictly in OS secure storage (`docradar.telegram.bot_token`).
  String tgBridgeChatId;
  Map<String, int> tgBridgeTopicIds;

  /// Embedded Web access (W2/W3): local shelf server + tunnel publishing.
  bool webAccessEnabled;
  int webAccessPort;
  String webAccessPin;
  String webAccessMode;
  String webAccessDomain;
  int webIdleTimeoutMinutes;

  /// Notification quiet hours (local time, inclusive start, exclusive end).
  bool quietHoursEnabled;
  int quietStartHour;
  int quietEndHour;

  int syncPort;
  int? lastBackupAt;
  String webdavUrl;
  String webdavUser;
  String webdavFolder;
  String webdavSyncFolder;
  int webdavRetention;

  /// Scheduled local backups: enabled flag, interval in days (1/7) and how
  /// many newest copies to keep in `vault/backups`.
  bool backupAutoEnabled;
  int backupIntervalDays;
  int backupRetention;

  /// Watch-folder (Windows): directory, enabled flag and what to do with the
  /// original after successful encrypted import: move | delete | keep.
  bool watchFolderEnabled;
  String watchFolderPath;
  String watchFolderAction;

  /// Encrypted sync folder transport (local folder / Syncthing / NAS).
  String syncFolderPath;

  /// Android blob download policy: full | hybrid | on_demand.
  String syncDownloadPolicy;

  /// Offline auto-update (folder with `docradar_update.json` + package copied
  /// from a GitHub Actions artifact/release or a synced folder/USB drive).
  /// Empty [autoUpdateFolder] means `<appDir>/updates`.
  bool autoUpdateEnabled;
  String autoUpdateFolder;

  /// When true, a verified update is installed automatically on check;
  /// otherwise the UI offers an explicit «Установить» action.
  bool autoUpdateAutoInstall;

  /// Background checks also query GitHub Releases and the mirror URL. Manual
  /// «Проверить обновления» always queries all enabled sources. No tokens or
  /// secrets are stored; only public release metadata is fetched.
  bool autoUpdateOnlineEnabled;

  /// Optional fallback mirror: HTTPS base URL (or direct `*.json` manifest
  /// URL) hosting `docradar_update.json` + package files, or a local/UNC
  /// folder path. Empty = not configured.
  String autoUpdateMirrorUrl;

  /// Registry table: visible column keys and row grouping
  /// (none | status | category | workspace | owner).
  List<String> registryColumns;
  String registryGroupBy;

  /// Offline OCR tuning (languages, PSM, preprocessing, raster limits).
  String ocrLanguage;
  int ocrPsm;
  String ocrPreprocess;
  bool ocrAutoCrop;
  bool ocrDeskew;
  bool ocrRetryLowQuality;
  bool ocrAutoRotate90;
  int ocrMaxPages;
  double ocrRasterDpi;
  bool ocrAutoOnImport;

  /// Scanner defaults used for new captures (bw | gray | color | original).
  String scanDefaultFilter;
  bool scanAutoCrop;
  bool scanAutoStraighten;

  /// Archive automation: route OCR'd imports automatically through rules/
  /// classifier, and auto-archive closed documents after N days (0 = off).
  bool archiveAutoRouteEnabled;
  int autoArchiveAfterDays;

  /// AutoRouter confidence thresholds (high = auto move, medium = suggestion).
  double routingHighThreshold;
  double routingMediumThreshold;

  /// Android on-demand blob cache budget (MB) and Auto-Offload retention days.
  int archiveCacheLimitMb;
  int archiveOffloadAfterDays;

  /// Android option: keep urgent documents (red/orange/yellow lights and open
  /// prescriptions) pinned offline so LRU/Auto-Offload never evicts them.
  bool archiveAutoPinHot;

  /// Optional Web access TOTP (RFC 6238). Secret lives strictly in secure
  /// storage (`docradar.web.totp.secret`), never in `settings.json`.
  bool webTotpEnabled;

  /// Optional AI-assisted document sorting (non-secret preferences only; API
  /// key lives strictly in platform secure storage under `docradar.ai.api_key`).
  String aiRoutingMode; // off | local | custom_api
  String aiLocalPreset; // ollama | lm_studio | llama_cpp | custom_local
  String aiBaseUrl;
  String aiModel;
  int aiTimeoutSeconds;
  bool aiRedactPii;
  bool aiOnlyFallback;

  OcrOptions get ocrOptions => OcrOptions(
    languages: ocrLanguage,
    psm: ocrPsm,
    preprocess: OcrPreprocessModeX.parse(ocrPreprocess),
    autoCrop: ocrAutoCrop,
    deskew: ocrDeskew,
    retryLowQuality: ocrRetryLowQuality,
    autoRotate90: ocrAutoRotate90,
    maxRasterPages: ocrMaxPages,
    rasterDpi: ocrRasterDpi,
  );

  static const _ocrLanguages = {'rus+eng', 'rus', 'eng'};
  static const _ocrPsms = {3, 4, 6, 7, 11};
  static const _ocrPreprocessModes = {'auto', 'contrast', 'document', 'off'};
  static const _scanFilters = {'bw', 'gray', 'color', 'original'};

  Map<String, dynamic> toJson({bool includeLegacyWebPin = false}) => {
    'theme_mode': themeMode,
    'theme_accent': themeAccent,
    'theme_density': themeDensity,
    'high_contrast': highContrast,
    'notifications_enabled': notificationsEnabled,
    'hide_notification_titles': hideNotificationTitles,
    'reminder_days_before': reminderDaysBefore,
    'daily_digest_enabled': dailyDigestEnabled,
    'digest_hour': digestHour,
    'digest_minute': digestMinute,
    'tray_enabled': trayEnabled,
    'minimize_to_tray': minimizeToTray,
    'autostart': autostart,
    'panic_hotkey_enabled': panicHotkeyEnabled,
    'lock_on_hide': lockOnHide,
    'auto_lock_minutes': autoLockMinutes,
    'pause_auto_lock_minutes': pauseAutoLockMinutes,
    'secure_screen': secureScreen,
    'secure_screen_version': 2,
    'trash_retention_days': trashRetentionDays,
    'telegram_enabled': telegramEnabled,
    'telegram_chat_id': telegramChatId,
    'telegram_last_digest_date': telegramLastDigestDate,
    'telegram_last_urgent_key': telegramLastUrgentKey,
    'tg_bridge_chat_id': tgBridgeChatId,
    'tg_bridge_topic_ids': tgBridgeTopicIds,
    'web_access_enabled': webAccessEnabled,
    'web_access_port': webAccessPort,
    // Legacy only: new builds keep the PIN in the OS/portable secure store;
    // written here only as an explicit fallback if secure storage fails.
    if (includeLegacyWebPin) 'web_access_pin': webAccessPin,
    'web_access_mode': webAccessMode,
    'web_access_domain': webAccessDomain,
    'web_idle_timeout_minutes': webIdleTimeoutMinutes,
    'quiet_hours_enabled': quietHoursEnabled,
    'quiet_start_hour': quietStartHour,
    'quiet_end_hour': quietEndHour,
    'sync_port': syncPort,
    'last_backup_at': lastBackupAt,
    'webdav_url': webdavUrl,
    'webdav_user': webdavUser,
    'webdav_folder': webdavFolder,
    'webdav_sync_folder': webdavSyncFolder,
    'webdav_retention': webdavRetention,
    'backup_auto_enabled': backupAutoEnabled,
    'backup_interval_days': backupIntervalDays,
    'backup_retention': backupRetention,
    'watch_folder_enabled': watchFolderEnabled,
    'watch_folder_path': watchFolderPath,
    'watch_folder_action': watchFolderAction,
    'sync_folder_path': syncFolderPath,
    'sync_download_policy': syncDownloadPolicy,
    'auto_update_enabled': autoUpdateEnabled,
    'auto_update_folder': autoUpdateFolder,
    'auto_update_auto_install': autoUpdateAutoInstall,
    'auto_update_online_enabled': autoUpdateOnlineEnabled,
    'auto_update_mirror_url': autoUpdateMirrorUrl,
    'registry_columns': registryColumns,
    'registry_group_by': registryGroupBy,
    'ocr_language': ocrLanguage,
    'ocr_psm': ocrPsm,
    'ocr_preprocess': ocrPreprocess,
    'ocr_auto_crop': ocrAutoCrop,
    'ocr_deskew': ocrDeskew,
    'ocr_retry_low_quality': ocrRetryLowQuality,
    'ocr_auto_rotate_90': ocrAutoRotate90,
    'ocr_max_pages': ocrMaxPages,
    'ocr_raster_dpi': ocrRasterDpi,
    'ocr_auto_on_import': ocrAutoOnImport,
    'scan_default_filter': scanDefaultFilter,
    'scan_auto_crop': scanAutoCrop,
    'scan_auto_straighten': scanAutoStraighten,
    'archive_auto_route_enabled': archiveAutoRouteEnabled,
    'auto_archive_after_days': autoArchiveAfterDays,
    'routing_high_threshold': routingHighThreshold,
    'routing_medium_threshold': routingMediumThreshold,
    'archive_cache_limit_mb': archiveCacheLimitMb,
    'archive_offload_after_days': archiveOffloadAfterDays,
    'archive_auto_pin_hot': archiveAutoPinHot,
    'web_totp_enabled': webTotpEnabled,
    'ai_routing_mode': aiRoutingMode,
    'ai_local_preset': aiLocalPreset,
    'ai_base_url': aiBaseUrl,
    'ai_model': aiModel,
    'ai_timeout_seconds': aiTimeoutSeconds,
    'ai_redact_pii': aiRedactPii,
    'ai_only_fallback': aiOnlyFallback,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final lang = (json['ocr_language'] ?? 'rus+eng').toString();
    final psm = (json['ocr_psm'] as num?)?.toInt() ?? 6;
    final preprocess = (json['ocr_preprocess'] ?? 'auto').toString();
    final filter = (json['scan_default_filter'] ?? 'bw').toString();
    return AppSettings(
      themeMode: (json['theme_mode'] ?? 'system').toString(),
      themeAccent: (json['theme_accent'] ?? 'petrol').toString(),
      themeDensity: (json['theme_density'] ?? 'standard').toString(),
      highContrast: json['high_contrast'] == true,
      notificationsEnabled: json['notifications_enabled'] != false,
      hideNotificationTitles: json['hide_notification_titles'] == true,
      reminderDaysBefore: (json['reminder_days_before'] as num?)?.toInt() ?? 3,
      dailyDigestEnabled: json['daily_digest_enabled'] != false,
      digestHour: (json['digest_hour'] as num?)?.toInt() ?? 9,
      digestMinute: (json['digest_minute'] as num?)?.toInt() ?? 0,
      trayEnabled: json['tray_enabled'] != false,
      minimizeToTray: json['minimize_to_tray'] != false,
      autostart: json['autostart'] == true,
      panicHotkeyEnabled: json['panic_hotkey_enabled'] != false,
      lockOnHide: json['lock_on_hide'] == true,
      autoLockMinutes: (json['auto_lock_minutes'] as num?)?.toInt() ?? 5,
      pauseAutoLockMinutes:
          (json['pause_auto_lock_minutes'] as num?)?.toInt() ?? 1,
      secureScreen:
          ((json['secure_screen_version'] as num?)?.toInt() ?? 1) < 2 ||
          json['secure_screen'] != false,
      trashRetentionDays: (json['trash_retention_days'] as num?)?.toInt() ?? 90,
      telegramEnabled: json['telegram_enabled'] == true,
      telegramChatId: (json['telegram_chat_id'] ?? '').toString(),
      telegramLastDigestDate: (json['telegram_last_digest_date'] ?? '')
          .toString(),
      telegramLastUrgentKey: (json['telegram_last_urgent_key'] ?? '')
          .toString(),
      tgBridgeChatId: (json['tg_bridge_chat_id'] ?? '').toString(),
      tgBridgeTopicIds: () {
        final raw = json['tg_bridge_topic_ids'];
        if (raw is! Map) return <String, int>{};
        final out = <String, int>{};
        raw.forEach((k, v) {
          final parsed = (v is num) ? v.toInt() : int.tryParse(v.toString());
          if (parsed != null && parsed > 0) out[k.toString()] = parsed;
        });
        return out;
      }(),
      webAccessEnabled: json['web_access_enabled'] == true,
      webAccessPort: (json['web_access_port'] as num?)?.toInt() ?? 47821,
      webAccessPin: (json['web_access_pin'] ?? '').toString(),
      webAccessMode: (json['web_access_mode'] ?? 'quick').toString(),
      webAccessDomain: (json['web_access_domain'] ?? '').toString(),
      webIdleTimeoutMinutes:
          (json['web_idle_timeout_minutes'] as num?)?.toInt() ?? 10,
      quietHoursEnabled: json['quiet_hours_enabled'] == true,
      quietStartHour: (json['quiet_start_hour'] as num?)?.toInt() ?? 23,
      quietEndHour: (json['quiet_end_hour'] as num?)?.toInt() ?? 8,
      syncPort: (json['sync_port'] as num?)?.toInt() ?? 47653,
      lastBackupAt: (json['last_backup_at'] as num?)?.toInt(),
      webdavUrl: (json['webdav_url'] ?? '').toString(),
      webdavUser: (json['webdav_user'] ?? '').toString(),
      webdavFolder: (json['webdav_folder'] ?? 'docradar-backups').toString(),
      webdavSyncFolder: (json['webdav_sync_folder'] ?? 'docradar-sync')
          .toString(),
      webdavRetention: (json['webdav_retention'] as num?)?.toInt() ?? 7,
      backupAutoEnabled: json['backup_auto_enabled'] == true,
      backupIntervalDays: (json['backup_interval_days'] as num?)?.toInt() ?? 1,
      backupRetention: (json['backup_retention'] as num?)?.toInt() ?? 10,
      watchFolderEnabled: json['watch_folder_enabled'] == true,
      watchFolderPath: (json['watch_folder_path'] ?? '').toString(),
      watchFolderAction: (json['watch_folder_action'] ?? 'move').toString(),
      syncFolderPath: (json['sync_folder_path'] ?? '').toString(),
      syncDownloadPolicy: (json['sync_download_policy'] ?? 'hybrid').toString(),
      autoUpdateEnabled: json['auto_update_enabled'] != false,
      autoUpdateFolder: (json['auto_update_folder'] ?? '').toString(),
      autoUpdateAutoInstall: json['auto_update_auto_install'] == true,
      autoUpdateOnlineEnabled: json['auto_update_online_enabled'] != false,
      autoUpdateMirrorUrl: (json['auto_update_mirror_url'] ?? '').toString(),
      registryColumns: (json['registry_columns'] as List?)
          ?.map((e) => e.toString())
          .toList(),
      registryGroupBy: (json['registry_group_by'] ?? 'none').toString(),
      ocrLanguage: _ocrLanguages.contains(lang) ? lang : 'rus+eng',
      ocrPsm: _ocrPsms.contains(psm) ? psm : 6,
      ocrPreprocess: _ocrPreprocessModes.contains(preprocess)
          ? preprocess
          : 'auto',
      ocrAutoCrop: json['ocr_auto_crop'] != false,
      ocrDeskew: json['ocr_deskew'] != false,
      ocrRetryLowQuality: json['ocr_retry_low_quality'] != false,
      ocrAutoRotate90: json['ocr_auto_rotate_90'] != false,
      ocrMaxPages: ((json['ocr_max_pages'] as num?)?.toInt() ?? 40).clamp(
        1,
        500,
      ),
      ocrRasterDpi: ((json['ocr_raster_dpi'] as num?)?.toDouble() ?? 250).clamp(
        150.0,
        300.0,
      ),
      ocrAutoOnImport: json['ocr_auto_on_import'] != false,
      scanDefaultFilter: _scanFilters.contains(filter) ? filter : 'bw',
      scanAutoCrop: json['scan_auto_crop'] != false,
      scanAutoStraighten: json['scan_auto_straighten'] != false,
      archiveAutoRouteEnabled: json['archive_auto_route_enabled'] != false,
      autoArchiveAfterDays:
          ((json['auto_archive_after_days'] as num?)?.toInt() ?? 0).clamp(
            0,
            3650,
          ),
      routingHighThreshold:
          ((json['routing_high_threshold'] as num?)?.toDouble() ?? 0.80).clamp(
            0.50,
            0.99,
          ),
      routingMediumThreshold:
          ((json['routing_medium_threshold'] as num?)?.toDouble() ?? 0.50)
              .clamp(0.20, 0.79),
      archiveCacheLimitMb:
          ((json['archive_cache_limit_mb'] as num?)?.toInt() ?? 500).clamp(
            100,
            10240,
          ),
      archiveOffloadAfterDays:
          ((json['archive_offload_after_days'] as num?)?.toInt() ?? 7).clamp(
            0,
            365,
          ),
      archiveAutoPinHot: json['archive_auto_pin_hot'] == true,
      webTotpEnabled: json['web_totp_enabled'] == true,
      aiRoutingMode: const {'off', 'local', 'custom_api'}
              .contains((json['ai_routing_mode'] ?? 'off').toString())
          ? (json['ai_routing_mode'] ?? 'off').toString()
          : 'off',
      aiLocalPreset: const {
        'ollama',
        'lm_studio',
        'llama_cpp',
        'custom_local',
      }.contains((json['ai_local_preset'] ?? 'ollama').toString())
          ? (json['ai_local_preset'] ?? 'ollama').toString()
          : 'ollama',
      aiBaseUrl:
          (json['ai_base_url'] ?? 'http://127.0.0.1:11434').toString().trim(),
      aiModel: (json['ai_model'] ?? '').toString().trim(),
      aiTimeoutSeconds:
          ((json['ai_timeout_seconds'] as num?)?.toInt() ?? 20).clamp(5, 90),
      aiRedactPii: json['ai_redact_pii'] != false,
      aiOnlyFallback: json['ai_only_fallback'] != false,
    );
  }

  static AppSettings load(File file) {
    try {
      if (file.existsSync()) {
        final map = jsonDecode(file.readAsStringSync());
        if (map is Map)
          return AppSettings.fromJson(map.cast<String, dynamic>());
      }
    } catch (_) {}
    return AppSettings();
  }

  Future<void> save(File file, {bool includeLegacyWebPin = false}) async {
    try {
      if (!file.parent.existsSync()) {
        file.parent.createSync(recursive: true);
      }
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
        const JsonEncoder.withIndent('  ')
            .convert(toJson(includeLegacyWebPin: includeLegacyWebPin)),
        flush: true,
      );
      if (!tmp.existsSync()) return;
      if (file.existsSync()) await file.delete();
      await tmp.rename(file.path);
    } on FileSystemException {
      // Directory may have been torn down while a background save finished.
    }
  }
}

/// Local device identity (stored beside the vault; not secret).
class DeviceIdentity {
  const DeviceIdentity({
    required this.id,
    required this.name,
    required this.platform,
  });
  final String id;
  final String name;
  final String platform;

  Map<String, dynamic> toJson() => {
    'device_id': id,
    'device_name': name,
    'platform': platform,
  };

  factory DeviceIdentity.fromJson(Map<String, dynamic> json) => DeviceIdentity(
    id: json['device_id'].toString(),
    name: (json['device_name'] ?? 'Устройство').toString(),
    platform: (json['platform'] ?? 'unknown').toString(),
  );
}
