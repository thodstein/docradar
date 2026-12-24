import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import 'package:win32_registry/win32_registry.dart';

import '../core/platform/app_paths_resolver.dart';
import '../core/utils/safe_log.dart';

/// Desktop-only integration for Windows: window sizing, tray icon, global
/// Panic Lock hotkey (Ctrl+Shift+L) and autostart via HKCU\...\Run.
/// Every method is a no-op on Android.
class DesktopService with WindowListener, TrayListener {
  DesktopService._();
  static final DesktopService instance = DesktopService._();

  bool _initialized = false;
  bool _trayReady = false;
  bool _preventClose = false;
  bool _hotkeyRegistered = false;
  Future<void> Function()? onPanicLock;
  Future<void> Function()? onShowFromTray;
  Future<void> Function()? onTrayLock;
  Future<void> Function()? onTraySync;
  Future<void> Function()? onHidden;
  Future<void> Function()? onTrayWebStop;
  Future<void> Function()? onQuit;
  Future<void> Function()? onTrayWebOpen;
  String? _webUrl;
  bool _trayUnlocked = false;
  bool _minimizeToTray = false;
  bool _quitting = false;

  /// `flutter test` runs on the host OS but without native plugins; platform
  /// channels are unavailable there, so every desktop integration is disabled.
  static final bool _isFlutterTest =
      !kIsWeb && Platform.environment['FLUTTER_TEST'] == 'true';

  bool get isDesktop =>
      !kIsWeb &&
      !_isFlutterTest &&
      (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
  bool get trayReady => _trayReady;
  bool get hotkeyRegistered => _hotkeyRegistered;

  static final panicHotKey = HotKey(
    identifier: 'docradar-panic-lock',
    key: PhysicalKeyboardKey.keyL,
    modifiers: [HotKeyModifier.control, HotKeyModifier.shift],
    scope: HotKeyScope.system,
  );

  Future<void> init({
    Future<void> Function()? onPanic,
    Future<void> Function()? onShow,
    Future<void> Function()? onLock,
    Future<void> Function()? onSync,
    Future<void> Function()? onHiddenCb,
    Future<void> Function()? onWebStop,
    Future<void> Function()? onQuitCb,
    Future<void> Function()? onWebOpenCb,
  }) async {
    onPanicLock = onPanic ?? onPanicLock;
    onShowFromTray = onShow ?? onShowFromTray;
    onTrayLock = onLock ?? onTrayLock;
    onTraySync = onSync ?? onTraySync;
    onHidden = onHiddenCb ?? onHidden;
    onTrayWebStop = onWebStop ?? onTrayWebStop;
    onQuit = onQuitCb ?? onQuit;
    onTrayWebOpen = onWebOpenCb ?? onTrayWebOpen;
    if (!isDesktop || _initialized) return;
    _initialized = true;
    final wm = WindowManager.instance;
    try {
      await wm.ensureInitialized();
      if (Platform.isWindows) {
        await wm.waitUntilReadyToShow(
          const WindowOptions(
            title: 'DocRadar',
            size: Size(1320, 860),
            minimumSize: Size(900, 640),
            center: true,
          ),
          () async {
            if (_launchedAutostart) {
              // Started by the autostart entry: stay in the tray, do not steal
              // focus from the user's desktop.
              await wm.hide();
            } else {
              await wm.show();
              await wm.focus();
            }
          },
        );
      }
      wm.addListener(this);
    } catch (e) {
      SafeLog.warn('Window init failed: ${e.runtimeType}', name: 'desktop');
    }
  }

  /// True when the app was started via the `--autostart` HKCU Run entry.
  bool get launchedAutostart =>
      !kIsWeb && Platform.executableArguments.contains('--autostart');
  bool get _launchedAutostart => launchedAutostart;

  /// Updates tray tooltip (lock state / sync status) so the user sees the
  /// vault state without restoring the window.
  Future<void> updateTrayStatus({
    required bool unlocked,
    String? summary,
  }) async {
    _trayUnlocked = unlocked;
    if (!Platform.isWindows || !_trayReady) return;
    try {
      final tail = unlocked ? 'разблокировано' : 'заблокировано';
      final extra = (summary == null || summary.isEmpty) ? '' : ' · $summary';
      final web = _webUrl == null ? '' : ' · 🌐 $_webUrl';
      await TrayManager.instance.setToolTip('DocRadar — $tail$extra$web');
    } catch (_) {}
  }

  /// Updates the tray menu with the Web access indicator and Kill Switch.
  Future<void> updateWebAccessStatus(String? url) async {
    _webUrl = (url == null || url.trim().isEmpty) ? null : url.trim();
    if (!Platform.isWindows || !_trayReady) return;
    try {
      await _applyTrayMenu();
      await updateTrayStatus(unlocked: _trayUnlocked);
    } catch (_) {}
  }

  Future<void> _applyTrayMenu() async {
    final items = <MenuItem>[
      MenuItem(key: 'show', label: 'Открыть DocRadar'),
      if (_webUrl != null) ...[
        MenuItem(key: 'web-status', label: '🟢 Веб-доступ активен: $_webUrl'),
        MenuItem(key: 'web-copy', label: 'Копировать ссылку'),
        MenuItem(key: 'web-qr', label: 'QR-код и настройки веб-доступа'),
        MenuItem(key: 'web-stop', label: 'Остановить веб-доступ'),
      ],
      MenuItem.separator(),
      MenuItem(key: 'lock', label: 'Заблокировать (Panic Lock)'),
      MenuItem(key: 'sync', label: 'Синхронизировать сейчас'),
      MenuItem.separator(),
      MenuItem(key: 'quit', label: 'Выход'),
    ];
    await TrayManager.instance.setContextMenu(Menu(items: items));
  }

  Future<void> setPreventClose(bool value) async {
    if (!isDesktop || !_initialized) return;
    if (_preventClose == value) return;
    try {
      await WindowManager.instance.setPreventClose(value);
      _preventClose = value;
    } catch (_) {}
  }

  Future<void> setMinimizeToTray(bool value) async {
    _minimizeToTray = value;
  }

  Future<void> _quit() async {
    if (_quitting) return;
    _quitting = true;
    try {
      final cb = onQuit;
      if (cb != null) {
        await cb();
      } else {
        exit(0);
      }
    } catch (_) {
      exit(0);
    }
  }

  Future<void> setTrayEnabled(bool enabled) async {
    if (!Platform.isWindows || !_initialized) return;
    if (enabled) {
      await _setupTray();
    } else if (_trayReady) {
      try {
        TrayManager.instance.removeListener(this);
        await TrayManager.instance.destroy();
      } catch (_) {}
      _trayReady = false;
    }
  }

  Future<String?> _trayIconPath() async {
    try {
      final dir =
          AppPathsResolver.active?.dataDir ??
          await getApplicationSupportDirectory();
      final cached = File(p.join(dir.path, 'tray_icon.ico'));
      if (!cached.existsSync() || cached.lengthSync() < 100) {
        cached.parent.createSync(recursive: true);
        final data = await rootBundle.load('assets/icon/tray_icon.ico');
        await cached.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
      }
      return cached.path;
    } catch (e) {
      SafeLog.warn(
        'Tray icon resolve failed: ${e.runtimeType}',
        name: 'desktop',
      );
      return null;
    }
  }

  Future<void> _setupTray() async {
    if (_trayReady) return;
    try {
      final tm = TrayManager.instance;
      final icon = await _trayIconPath();
      if (icon != null) await tm.setIcon(icon);
      await tm.setToolTip('DocRadar — локальное хранилище документов');
      await _applyTrayMenu();
      tm.addListener(this);
      _trayReady = true;
    } catch (e) {
      SafeLog.warn('Tray setup failed: ${e.runtimeType}', name: 'desktop');
    }
  }

  Future<void> showWindow() async {
    if (!isDesktop || !_initialized) return;
    try {
      await WindowManager.instance.show();
      await WindowManager.instance.focus();
    } catch (_) {}
  }

  Future<void> hideToTray() async {
    if (!isDesktop || !_initialized) return;
    if (!_trayReady) return;
    try {
      await WindowManager.instance.hide();
      await onHidden?.call();
    } catch (_) {}
  }

  Future<void> panicHide() async {
    if (!isDesktop || !_initialized) return;
    try {
      await WindowManager.instance.hide();
    } catch (_) {}
  }

  Future<void> registerPanicHotkey(bool enabled) async {
    if (!isDesktop) return;
    try {
      if (enabled) {
        if (_hotkeyRegistered) return;
        await HotKeyManager.instance.register(
          panicHotKey,
          keyDownHandler: (_) => onPanicLock?.call(),
        );
        _hotkeyRegistered = true;
      } else if (_hotkeyRegistered) {
        await HotKeyManager.instance.unregister(panicHotKey);
        _hotkeyRegistered = false;
      }
    } catch (e) {
      SafeLog.warn(
        'Panic hotkey registration failed: ${e.runtimeType}',
        name: 'desktop',
      );
      _hotkeyRegistered = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Autostart (HKCU\Software\Microsoft\Windows\CurrentVersion\Run)
  // ---------------------------------------------------------------------------

  static const _runKeyPath = r'Software\Microsoft\Windows\CurrentVersion\Run';
  static const _runValueName = 'DocRadar';

  bool get autostartSupported =>
      Platform.isWindows && !AppPathsResolver.isPortable;

  bool get autostartEnabled {
    if (!Platform.isWindows) return false;
    try {
      final key = RegistryKey.openCurrentUser();
      try {
        final sub = key.open(_runKeyPath);
        try {
          return sub.getValue(_runValueName) != null;
        } finally {
          sub.close();
        }
      } finally {
        key.close();
      }
    } catch (_) {
      return false;
    }
  }

  Future<bool> setAutostart(bool enabled) async {
    if (!Platform.isWindows || AppPathsResolver.isPortable) return false;
    try {
      final key = RegistryKey.openCurrentUser(RegistryAccess.readWrite);
      try {
        final sub = key.create(
          _runKeyPath,
          config: const RegistryOpenConfig(
            access: RegistryAccess.readWrite,
            create: true,
          ),
        );
        try {
          if (enabled) {
            final exe = Platform.resolvedExecutable;
            sub.setValue(
              _runValueName,
              RegistryValue.string('"$exe" --autostart'),
            );
          } else {
            sub.removeValue(_runValueName);
          }
        } finally {
          sub.close();
        }
      } finally {
        key.close();
      }
      return autostartEnabled == enabled;
    } catch (e) {
      SafeLog.warn(
        'Autostart registry update failed: ${e.runtimeType}',
        name: 'desktop',
      );
      return false;
    }
  }

  // WindowListener / TrayListener
  @override
  void onWindowClose() {
    if (_trayReady && _minimizeToTray) {
      hideToTray();
    } else {
      unawaited(_quit());
    }
  }

  @override
  void onTrayIconMouseDown() {
    onShowFromTray?.call();
  }

  @override
  void onTrayIconRightMouseDown() {
    TrayManager.instance.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        onShowFromTray?.call();
      case 'lock':
        onTrayLock?.call();
      case 'sync':
        onTraySync?.call();
      case 'web-status':
        onShowFromTray?.call();
      case 'web-qr':
        final openWeb = onTrayWebOpen;
        if (openWeb != null) {
          unawaited(openWeb());
        } else {
          onShowFromTray?.call();
        }
      case 'web-copy':
        final url = _webUrl;
        if (url != null) {
          unawaited(Clipboard.setData(ClipboardData(text: url)));
        }
      case 'web-stop':
        onTrayWebStop?.call();
      case 'quit':
        unawaited(_quit());
    }
  }
}
