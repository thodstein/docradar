import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';

import '../services/desktop_service.dart';
import '../services/notification_service.dart';
import '../ui/screens/lock_screen.dart';
import '../ui/screens/onboarding_screen.dart';
import 'app_controller.dart';
import 'router.dart';
import 'scope.dart';
import 'settings.dart';
import 'theme.dart';

/// Root of the application.
///
/// Wraps everything in an [AppScope] (an `InheritedNotifier<AppController>`) so
/// every route and dialog can read the controller with `AppScope.of(context)`
/// and rebuilds automatically when the controller notifies.
class DocRadarApp extends StatefulWidget {
  const DocRadarApp({super.key, required this.controller});

  final AppController controller;

  @override
  State<DocRadarApp> createState() => _DocRadarAppState();
}

class _DocRadarAppState extends State<DocRadarApp> with WidgetsBindingObserver {
  AppController get _controller => widget.controller;

  GoRouter? _router;
  bool _platformStarted = false;
  bool _deepLinkScheduled = false;
  DateTime _lastActivity = DateTime.now();
  Timer? _idleTimer;
  Timer? _backgroundLockTimer;
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_onControllerChanged);
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    _idleTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _checkIdleLock(),
    );
    // ignore: discarded_futures
    _bootstrap();
  }

  bool _onHardwareKey(KeyEvent event) {
    _markActivity();
    return false;
  }

  void _markActivity() {
    _lastActivity = DateTime.now();
  }

  /// Locks the vault after the configured inactivity timeout (auto-lock).
  void _checkIdleLock() {
    final s = _settingsOrNull();
    if (s == null || s.autoLockMinutes <= 0) return;
    if (!_controller.isUnlocked || _controller.onboardingRecoveryKey != null)
      return;
    final idle = DateTime.now().difference(_lastActivity);
    if (idle >= Duration(minutes: s.autoLockMinutes)) {
      _lastActivity = DateTime.now();
      if (_controller.busy || _controller.importing || _controller.syncing)
        return;
      unawaited(_controller.lock());
    }
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _backgroundLockTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onControllerChanged);
    _router?.dispose();
    _router = null;
    _controller.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    if (_platformStarted) return;
    _platformStarted = true;
    try {
      await DesktopService.instance.init(
        onPanic: () => _controller.panicLock(),
        onShow: () => DesktopService.instance.showWindow(),
        onLock: () => _controller.lock(),
        onSync: () async {
          if (!_controller.isUnlocked) return;
          final devices = await _controller.pairedDevices();
          final active = devices
              .where(
                (d) => d.isRevoked == 0 && (d.lastKnownIp ?? '').isNotEmpty,
              )
              .toList();
          if (active.isNotEmpty) await _controller.syncWithDevice(active.first);
        },
        onHiddenCb: () async {
          if (_controller.isUnlocked && _controller.settings.lockOnHide) {
            await _controller.lock();
          }
        },
        onWebStop: () => _controller.stopWebAccess(),
        onWebOpenCb: () async {
          await DesktopService.instance.showWindow();
          final router = _router;
          if (router != null) router.go('/web-access');
        },
        onQuitCb: () async {
          await _controller.prepareForExit();
          exit(0);
        },
      );
    } catch (_) {}
    try {
      await NotificationService.instance.init(
        onTap: (payload) => _controller.handleDeepLink(payload),
        onAction: (actionId, payload) =>
            _controller.handleNotificationAction(actionId, payload),
      );
    } catch (_) {}
    unawaited(_controller.init());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final backgroundedAt = _backgroundedAt;
      _backgroundedAt = null;
      _backgroundLockTimer?.cancel();
      _backgroundLockTimer = null;
      if (backgroundedAt == null ||
          !mounted ||
          !_controller.isUnlocked ||
          _controller.onboardingRecoveryKey != null) {
        return;
      }
      AppSettings? s;
      try {
        s = _controller.settings;
      } catch (_) {}
      if (s == null || s.lockOnHide) return;
      final delayMinutes = s.pauseAutoLockMinutes;
      if (delayMinutes <= 0 ||
          DateTime.now().difference(backgroundedAt) >=
              Duration(minutes: delayMinutes)) {
        _triggerBackgroundLock();
      }
      return;
    }
    if (state != AppLifecycleState.hidden && state != AppLifecycleState.paused)
      return;
    if (!mounted) return;
    if (!_controller.isUnlocked || _controller.onboardingRecoveryKey != null)
      return;
    _backgroundedAt ??= DateTime.now();
    AppSettings? s;
    try {
      s = _controller.settings;
    } catch (_) {}
    if (s != null && s.lockOnHide) {
      unawaited(_controller.lock());
      return;
    }
    // E1: background auto-lock timeout (Сразу / 1 / 5 / 15 минут, default 1).
    final delayMinutes = s?.pauseAutoLockMinutes ?? 1;
    if (delayMinutes <= 0) {
      unawaited(_controller.lock());
      return;
    }
    _backgroundLockTimer?.cancel();
    _backgroundLockTimer = Timer(
      Duration(minutes: delayMinutes),
      _triggerBackgroundLock,
    );
  }

  void _triggerBackgroundLock() {
    if (!mounted || !_controller.isUnlocked) return;
    if (_controller.onboardingRecoveryKey != null) return;
    if (_controller.busy || _controller.importing || _controller.syncing) {
      // Never drop the background lock while a sync/import/OCR operation is
      // running; retry shortly and lock as soon as it finishes.
      _backgroundLockTimer?.cancel();
      _backgroundLockTimer = Timer(
        const Duration(seconds: 2),
        _triggerBackgroundLock,
      );
      return;
    }
    unawaited(_controller.lock());
  }

  void _onControllerChanged() {
    if (_controller.stage == VaultStage.unlocked &&
        _controller.onboardingRecoveryKey == null) {
      _scheduleDeepLinkCheck();
    }
  }

  /// Applies a pending `docradar://` link (from notifications or share intent)
  /// after the router is attached, once the vault is unlocked.
  void _scheduleDeepLinkCheck() {
    if (_deepLinkScheduled) return;
    _deepLinkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _deepLinkScheduled = false;
      if (!mounted) return;
      final router = _router;
      if (router == null) return;
      if (!_controller.isUnlocked || _controller.onboardingRecoveryKey != null)
        return;
      if (_controller.inspectionMode) return;
      final raw = _controller.consumePendingDeepLink();
      if (raw == null) return;
      final target = _routeForDeepLink(raw);
      if (target != null) router.go(target);
    });
  }

  static String? _routeForDeepLink(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != 'docradar') return null;
    // `docradar://doc/<id>` parses the entity into `host` and the id into
    // `pathSegments`, while `docradar:///doc/<id>` keeps both in the path.
    final seg = <String>[
      if (uri.host.isNotEmpty) uri.host,
      ...uri.pathSegments.where((s) => s.isNotEmpty),
    ];
    final qp = uri.queryParameters;
    String route(String path, [Map<String, String> extra = const {}]) {
      final merged = <String, String>{...extra, ...qp};
      return merged.isEmpty
          ? path
          : Uri(path: path, queryParameters: merged).toString();
    }

    if (seg.length >= 2 && seg[0] == 'doc') return route('/doc/${seg[1]}');
    if (seg.length >= 2 && seg[0] == 'archive' && seg[1] == 'routing') {
      return route('/archive/routing');
    }
    if (seg.length >= 2 && seg[0] == 'dossier')
      return route('/dossiers', {'open': seg[1]});
    if (seg.isNotEmpty) {
      return switch (seg[0]) {
        'archive' => route('/archive'),
        'inbox' => route('/inbox'),
        'registry' => route('/registry'),
        'dossiers' => route('/dossiers'),
        'reports' => route('/reports'),
        'scan' => route('/scan'),
        'calculator' => route('/calculator'),
        'templates' => route('/templates'),
        'duplicates' => route('/duplicates'),
        'help' => route('/help'),
        'matrix' => route('/matrix'),
        'audit' => route('/audit'),
        'sync' => route('/sync'),
        'settings' => route('/settings'),
        'trash' => route('/trash'),
        _ => '/',
      };
    }
    return '/';
  }

  AppSettings? _settingsOrNull() {
    try {
      return _controller.settings;
    } catch (_) {
      return null;
    }
  }

  ThemeMode _themeMode() => switch (_settingsOrNull()?.themeMode) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  static const _delegates = <LocalizationsDelegate<dynamic>>[
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ];

  /// The application UI is Russian-only; Material widgets are localized in
  /// Russian too so dates, pickers and dialogs never mix languages.
  static const _supportedLocales = <Locale>[Locale('ru')];

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _markActivity(),
      onPointerMove: (_) => _markActivity(),
      onPointerSignal: (_) => _markActivity(),
      child: AppScope(
        controller: _controller,
        child: Builder(builder: _buildApp),
      ),
    );
  }

  Widget _buildApp(BuildContext context) {
    // Depend on the controller so the root switches screens on stage changes.
    final c = AppScope.of(context);
    final mode = _themeMode();
    final s = _settingsOrNull();
    final accentId = s?.themeAccent ?? 'petrol';
    final densityId = s?.themeDensity ?? 'standard';
    final highContrast = s?.highContrast ?? false;
    final lightTheme = DocRadarTheme.light(
      accentId: accentId,
      densityId: densityId,
      highContrast: highContrast,
    );
    final darkTheme = DocRadarTheme.dark(
      accentId: accentId,
      densityId: densityId,
      highContrast: highContrast,
    );
    final stage = c.stage;
    final showOnboarding =
        stage == VaultStage.onboarding ||
        (stage == VaultStage.unlocked && c.onboardingRecoveryKey != null);

    if (showOnboarding) {
      return MaterialApp(
        key: const ValueKey('docradar-onboarding'),
        title: 'DocRadar',
        debugShowCheckedModeBanner: false,
        theme: lightTheme,
        darkTheme: darkTheme,
        themeMode: mode,
        locale: const Locale('ru'),
        supportedLocales: _supportedLocales,
        localizationsDelegates: _delegates,
        home: const OnboardingScreen(),
      );
    }

    if (stage == VaultStage.locked) {
      return MaterialApp(
        key: const ValueKey('docradar-locked'),
        title: 'DocRadar',
        debugShowCheckedModeBanner: false,
        theme: lightTheme,
        darkTheme: darkTheme,
        themeMode: mode,
        locale: const Locale('ru'),
        supportedLocales: _supportedLocales,
        localizationsDelegates: _delegates,
        home: const LockScreen(),
      );
    }

    if (stage == VaultStage.unlocked) {
      _router ??= createAppRouter(c);
      _scheduleDeepLinkCheck();
      return MaterialApp.router(
        key: const ValueKey('docradar-shell'),
        title: 'DocRadar',
        debugShowCheckedModeBanner: false,
        theme: lightTheme,
        darkTheme: darkTheme,
        themeMode: mode,
        locale: const Locale('ru'),
        supportedLocales: _supportedLocales,
        localizationsDelegates: _delegates,
        routerConfig: _router!,
      );
    }

    return MaterialApp(
      key: const ValueKey('docradar-splash'),
      title: 'DocRadar',
      debugShowCheckedModeBanner: false,
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: mode,
      locale: const Locale('ru'),
      supportedLocales: _supportedLocales,
      localizationsDelegates: _delegates,
      home: _SplashScreen(error: c.errorMessage),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen({this.error});

  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = AppScope.of(context);
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              theme.colorScheme.surface,
              theme.colorScheme.primaryContainer.withValues(
                alpha: theme.brightness == Brightness.dark ? 0.25 : 0.45,
              ),
            ],
          ),
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: DocRadarColors.petrol,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: DocRadarColors.petrol.withValues(alpha: 0.32),
                          blurRadius: 28,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.radar_rounded,
                      color: Colors.white,
                      size: 46,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'DocRadar',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Локальное зашифрованное хранилище документов и сроков',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 28),
                  if (error == null) ...[
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.6),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Подготовка хранилища…',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: DocRadarColors.trafficOverdue.withValues(
                          alpha: 0.1,
                        ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: DocRadarColors.trafficOverdue.withValues(
                            alpha: 0.35,
                          ),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: DocRadarColors.trafficOverdue,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              error!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: () => controller.retryInit(),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Повторить'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
