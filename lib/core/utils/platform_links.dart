import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridges Android `VIEW` intents (`docradar://...`) into Dart.
///
/// On cold start the native side returns `getInitialLink()`; while the app is
/// already running, `MainActivity.onNewIntent` pushes `onLink` events over the
/// same channel. Every link is routed through `AppController.handleDeepLink`.
class PlatformLinks {
  PlatformLinks._();

  static const MethodChannel _channel = MethodChannel('ru.docradar/links');
  static bool _receiving = false;
  static void Function(String link)? _onLink;

  /// Registers [onLink] and subscribes to Android deep-link intents.
  /// Safe no-op on desktop, web and in unit tests.
  static Future<void> start(void Function(String link) onLink) async {
    _onLink = onLink;
    if (kIsWeb || !Platform.isAndroid) return;
    if (!_receiving) {
      _receiving = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onLink' && call.arguments is String) {
          final value = (call.arguments as String).trim();
          if (value.isNotEmpty) _onLink?.call(value);
        }
        return null;
      });
    }
    try {
      final initial = await _channel.invokeMethod<String>('getInitialLink');
      if (initial != null && initial.trim().isNotEmpty) {
        _onLink?.call(initial.trim());
      }
    } catch (_) {}
  }
}
