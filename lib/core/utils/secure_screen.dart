import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android `FLAG_SECURE` toggle (hides screenshots and the app preview in the
/// recents overview). No-op on desktop and in tests.
class SecureScreen {
  SecureScreen._();

  static const MethodChannel _channel = MethodChannel('ru.docradar/security');
  static bool _applied = false;

  static bool get applied => _applied;

  static Future<void> setEnabled(bool enabled) async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (_applied == enabled) return;
    try {
      await _channel.invokeMethod<void>('setSecureScreen', enabled);
      _applied = enabled;
    } catch (_) {}
  }
}
