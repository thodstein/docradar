import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Small DOM helpers for the Flutter Web client (Memory-only blob URLs,
/// clipboard, downloads and file drag & drop).
class WebDom {
  WebDom._();

  /// Opens a validated external https URL in a new browser tab.
  static bool openExternal(String url) {
    final value = url.trim();
    if (value.isEmpty ||
        value.length > 2048 ||
        RegExp(r'[\x00-\x1f\s]').hasMatch(value)) {
      return false;
    }
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return false;
    }
    try {
      web.window.open(uri.toString(), '_blank', 'noopener,noreferrer');
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> copyText(String text) async {
    await web.window.navigator.clipboard.writeText(text).toDart;
  }

  /// Creates a Blob URL in RAM. Caller must call [revokeUrl] when closing.
  static String createBlobUrl(Uint8List bytes, String mimeType) {
    final blob = web.Blob(
      <web.BlobPart>[bytes.toJS].toJS,
      web.BlobPropertyBag(type: mimeType),
    );
    return web.URL.createObjectURL(blob);
  }

  static void revokeUrl(String url) {
    try {
      web.URL.revokeObjectURL(url);
    } catch (_) {}
  }

  static void downloadBytes(String filename, Uint8List bytes, String mime) {
    final url = createBlobUrl(bytes, mime);
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = filename
      ..style.display = 'none';
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    Future<void>.delayed(const Duration(seconds: 5), () => revokeUrl(url));
  }

  /// Clears Flutter Web's transient DOM <input>/<textarea> mirrors so a typed
  /// PIN/master password never lingers in DOM memory after login or lock.
  static void scrubTextInputs() {
    try {
      final inputs = web.document.querySelectorAll('input');
      for (var i = 0; i < inputs.length; i++) {
        final node = inputs.item(i);
        if (node == null) continue;
        final input = node as web.HTMLInputElement;
        if (input.className.contains('transparentTextEditing') ||
            input.className.contains('flt-text-editing') ||
            input.getAttribute('data-semantics-role') == 'text-field') {
          input.value = '';
          input.setAttribute('value', '');
        }
      }
      final areas = web.document.querySelectorAll('textarea');
      for (var i = 0; i < areas.length; i++) {
        final node = areas.item(i);
        if (node == null) continue;
        final area = node as web.HTMLTextAreaElement;
        if (area.className.contains('transparentTextEditing') ||
            area.className.contains('flt-text-editing') ||
            area.getAttribute('data-semantics-role') == 'text-field') {
          area.value = '';
          area.textContent = '';
        }
      }
    } catch (_) {}
  }

  static void sendLogoutBeacon(String token) {
    if (token.isEmpty) return;
    try {
      // POST the token in a plain JSON body over the same-origin TLS beacon,
      // never in the URL query string (proxy/tunnel logs).
      final body = web.Blob(
        <web.BlobPart>[
          jsonEncode({'token': token}).toJS,
        ].toJS,
        web.BlobPropertyBag(type: 'application/json'),
      );
      web.window.navigator.sendBeacon('/api/v1/auth/logout', body);
    } catch (_) {}
  }

  /// Registers `beforeunload` so closing the tab immediately revokes the
  /// browser session (no keys or decrypted data are persisted).
  static JSFunction installBeforeUnload(void Function() onUnload) {
    final listener = ((web.Event event) {
      onUnload();
    }).toJS;
    web.window.addEventListener('beforeunload', listener);
    return listener;
  }

  static void removeBeforeUnload(JSFunction listener) {
    try {
      web.window.removeEventListener('beforeunload', listener);
    } catch (_) {}
  }

  /// Registers a document-wide drag & drop handler for files. Returns a
  /// disposer removing the listeners.
  static void Function() installFileDrop(
    Future<void> Function(String name, String mime, Uint8List bytes) onFile,
    void Function(bool dragging)? onDragState,
  ) {
    final overListener = ((web.Event event) {
      event.preventDefault();
      onDragState?.call(true);
    }).toJS;
    final leaveListener = ((web.Event event) {
      onDragState?.call(false);
    }).toJS;
    final dropListener = ((web.Event event) {
      event.preventDefault();
      onDragState?.call(false);
      final drag = event as web.DragEvent;
      final files = drag.dataTransfer?.files;
      if (files == null || files.length == 0) return;
      Future<void>(() async {
        for (var i = 0; i < files.length; i++) {
          final file = files.item(i);
          if (file == null) continue;
          try {
            final buffer = await file.arrayBuffer().toDart;
            final bytes = buffer.toDart.asUint8List();
            final type = file.type.trim().isEmpty
                ? 'application/octet-stream'
                : file.type;
            await onFile(file.name, type, bytes);
          } catch (_) {}
        }
      });
    }).toJS;
    web.document.addEventListener('dragover', overListener);
    web.document.addEventListener('dragleave', leaveListener);
    web.document.addEventListener('drop', dropListener);
    return () {
      web.document.removeEventListener('dragover', overListener);
      web.document.removeEventListener('dragleave', leaveListener);
      web.document.removeEventListener('drop', dropListener);
    };
  }
}
