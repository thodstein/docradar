import 'dart:convert';
import 'dart:io';

/// Non-sensitive local preferences persisted next to the vault.
/// They never contain document content, passwords or key material.
class AppSettings {
  AppSettings({
    this.themeMode = 'system',
    this.notificationsEnabled = true,
    this.reminderDaysBefore = 3,
    this.dailyDigestEnabled = true,
    this.digestHour = 9,
    this.digestMinute = 0,
    this.trayEnabled = true,
    this.minimizeToTray = true,
    this.autostart = false,
    this.panicHotkeyEnabled = true,
    this.lockOnHide = false,
    this.syncPort = 47653,
    this.lastBackupAt,
    this.webdavUrl = '',
    this.webdavUser = '',
    this.webdavFolder = 'docradar-backups',
    this.webdavRetention = 7,
  });

  String themeMode; // system | light | dark
  bool notificationsEnabled;
  int reminderDaysBefore;
  bool dailyDigestEnabled;
  int digestHour;
  int digestMinute;
  bool trayEnabled;
  bool minimizeToTray;
  bool autostart;
  bool panicHotkeyEnabled;
  bool lockOnHide;
  int syncPort;
  int? lastBackupAt;
  String webdavUrl;
  String webdavUser;
  String webdavFolder;
  int webdavRetention;

  Map<String, dynamic> toJson() => {
        'theme_mode': themeMode,
        'notifications_enabled': notificationsEnabled,
        'reminder_days_before': reminderDaysBefore,
        'daily_digest_enabled': dailyDigestEnabled,
        'digest_hour': digestHour,
        'digest_minute': digestMinute,
        'tray_enabled': trayEnabled,
        'minimize_to_tray': minimizeToTray,
        'autostart': autostart,
        'panic_hotkey_enabled': panicHotkeyEnabled,
        'lock_on_hide': lockOnHide,
        'sync_port': syncPort,
        'last_backup_at': lastBackupAt,
        'webdav_url': webdavUrl,
        'webdav_user': webdavUser,
        'webdav_folder': webdavFolder,
        'webdav_retention': webdavRetention,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        themeMode: (json['theme_mode'] ?? 'system').toString(),
        notificationsEnabled: json['notifications_enabled'] != false,
        reminderDaysBefore: (json['reminder_days_before'] as num?)?.toInt() ?? 3,
        dailyDigestEnabled: json['daily_digest_enabled'] != false,
        digestHour: (json['digest_hour'] as num?)?.toInt() ?? 9,
        digestMinute: (json['digest_minute'] as num?)?.toInt() ?? 0,
        trayEnabled: json['tray_enabled'] != false,
        minimizeToTray: json['minimize_to_tray'] != false,
        autostart: json['autostart'] == true,
        panicHotkeyEnabled: json['panic_hotkey_enabled'] != false,
        lockOnHide: json['lock_on_hide'] == true,
        syncPort: (json['sync_port'] as num?)?.toInt() ?? 47653,
        lastBackupAt: (json['last_backup_at'] as num?)?.toInt(),
        webdavUrl: (json['webdav_url'] ?? '').toString(),
        webdavUser: (json['webdav_user'] ?? '').toString(),
        webdavFolder: (json['webdav_folder'] ?? 'docradar-backups').toString(),
        webdavRetention: (json['webdav_retention'] as num?)?.toInt() ?? 7,
      );

  static AppSettings load(File file) {
    try {
      if (file.existsSync()) {
        final map = jsonDecode(file.readAsStringSync());
        if (map is Map) return AppSettings.fromJson(map.cast<String, dynamic>());
      }
    } catch (_) {}
    return AppSettings();
  }

  Future<void> save(File file) async {
    file.parent.createSync(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(toJson()), flush: true);
    if (file.existsSync()) await file.delete();
    await tmp.rename(file.path);
  }
}

/// Local device identity (stored beside the vault; not secret).
class DeviceIdentity {
  const DeviceIdentity({required this.id, required this.name, required this.platform});
  final String id;
  final String name;
  final String platform;

  Map<String, dynamic> toJson() => {'device_id': id, 'device_name': name, 'platform': platform};

  factory DeviceIdentity.fromJson(Map<String, dynamic> json) => DeviceIdentity(
        id: json['device_id'].toString(),
        name: (json['device_name'] ?? 'Устройство').toString(),
        platform: (json['platform'] ?? 'unknown').toString(),
      );
}
