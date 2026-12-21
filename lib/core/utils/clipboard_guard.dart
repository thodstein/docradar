import 'package:flutter/services.dart';

/// Clipboard helper that remembers whether DocRadar put anything sensitive on
/// the system clipboard so Panic Lock / lock can wipe it immediately.
class ClipboardGuard {
  ClipboardGuard._();

  static bool _copiedByApp = false;

  /// Whether the last DocRadar copy is still (possibly) on the clipboard.
  static bool get hasAppCopied => _copiedByApp;

  static Future<void> copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    _copiedByApp = true;
  }

  /// Clears the clipboard only when DocRadar itself wrote to it, so unrelated
  /// user clipboard content is never destroyed.
  static Future<void> clearIfAppCopied() async {
    if (!_copiedByApp) return;
    _copiedByApp = false;
    try {
      await Clipboard.setData(const ClipboardData(text: ''));
    } catch (_) {}
  }

  static void reset() => _copiedByApp = false;
}
