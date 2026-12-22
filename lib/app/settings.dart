import 'dart:convert';
import 'dart:io';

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
    this.secureScreen = false,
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
    List<String>? registryColumns,
    this.registryGroupBy = 'none',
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

  /// Android FLAG_SECURE (hide the app preview in the recents/overview).
  bool secureScreen;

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

  /// Registry table: visible column keys and row grouping
  /// (none | status | category | workspace | owner).
  List<String> registryColumns;
  String registryGroupBy;

  Map<String, dynamic> toJson() => {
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
    'secure_screen': secureScreen,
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
    'registry_columns': registryColumns,
    'registry_group_by': registryGroupBy,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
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
    secureScreen: json['secure_screen'] == true,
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
    registryColumns: (json['registry_columns'] as List?)
        ?.map((e) => e.toString())
        .toList(),
    registryGroupBy: (json['registry_group_by'] ?? 'none').toString(),
  );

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

  Future<void> save(File file) async {
    file.parent.createSync(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(toJson()),
      flush: true,
    );
    if (file.existsSync()) await file.delete();
    await tmp.rename(file.path);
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
