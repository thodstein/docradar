import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;

/// Operational mode of the DocRadar host integration.
enum OmniCoreMode {
  /// Connected to an active OmniCoreHostService via Windows Named Pipe.
  attached,

  /// Running standalone without OmniCore (embedded Dart/Win32 fallback).
  standaloneFallback,
}

/// Declarative plugin manifest registered with OmniCoreHostService (TZ v2.0).
class OmniCoreManifest {
  const OmniCoreManifest({
    this.moduleId = 'docradar',
    this.displayName = 'DocRadar',
    this.cryptoNamespace = 'docradar',
    this.telegramTopics = const [
      '#dr_sync_delta',
      '#dr_blobs_inbox',
      '#dr_on_demand',
      '#dr_control',
      '#dr_ai_brief',
    ],
    this.hotFolders = const ['Входящие_Сканы'],
    this.privacyDefault = 'AIRGAPPED_LOCAL_ONLY',
    this.voiceIntents = const [
      'docradar.list_overdue_prescriptions',
      'docradar.attach_file_to_card',
      'docradar.start_sync_window',
      'docradar.enter_hibernate',
      'docradar.run_smart_inspector',
    ],
  });

  final String moduleId;
  final String displayName;
  final String cryptoNamespace;
  final List<String> telegramTopics;
  final List<String> hotFolders;
  final String privacyDefault;
  final List<String> voiceIntents;

  Map<String, dynamic> toJson() => {
    'module_id': moduleId,
    'display_name': displayName,
    'crypto_namespace': cryptoNamespace,
    'telegram_topics': telegramTopics,
    'hot_folders': hotFolders,
    'privacy_default': privacyDefault,
    'voice_intents': voiceIntents,
  };
}

class OmniCoreStatus {
  const OmniCoreStatus({
    required this.mode,
    required this.pipePath,
    required this.manifest,
    this.message = '',
  });

  final OmniCoreMode mode;
  final String pipePath;
  final OmniCoreManifest manifest;
  final String message;

  bool get isAttached => mode == OmniCoreMode.attached;
}

/// Client bridge for `packages/omnicore_sdk` semantics.
///
/// Attempts a lightweight non-blocking handshake with the Windows Named Pipe
/// `\\.\pipe\omnicore_host`. If OmniCore is not installed (or on Android/Web),
/// cleanly falls back to [OmniCoreMode.standaloneFallback] so all DocRadar
/// subsystems continue operating locally without interruption.
class OmniCoreClient {
  OmniCoreClient({
    this.pipePath = r'\\.\pipe\omnicore_host',
    this.manifest = const OmniCoreManifest(),
  });

  final String pipePath;
  final OmniCoreManifest manifest;

  OmniCoreStatus _status = const OmniCoreStatus(
    mode: OmniCoreMode.standaloneFallback,
    pipePath: r'\\.\pipe\omnicore_host',
    manifest: OmniCoreManifest(),
    message: 'Автономный режим (встроенные сервисы DocRadar).',
  );

  OmniCoreStatus get status => _status;

  Future<OmniCoreStatus> probeAndRegister({
    Duration timeout = const Duration(milliseconds: 250),
  }) async {
    if (kIsWeb || !Platform.isWindows) {
      _status = OmniCoreStatus(
        mode: OmniCoreMode.standaloneFallback,
        pipePath: pipePath,
        manifest: manifest,
        message: 'Автономный режим (платформа без Windows Session 0).',
      );
      return _status;
    }

    try {
      final pipeFile = File(pipePath);
      final exists = await pipeFile.exists().timeout(timeout);
      if (!exists) {
        _status = OmniCoreStatus(
          mode: OmniCoreMode.standaloneFallback,
          pipePath: pipePath,
          manifest: manifest,
          message: 'Хост OmniCore не обнаружен — активен автономный fallback-режим.',
        );
        return _status;
      }

      // Send declarative manifest JSON over Named Pipe if accessible.
      final raf = await pipeFile
          .open(mode: FileMode.writeOnlyAppend)
          .timeout(timeout);
      try {
        final payload = utf8.encode('${jsonEncode(manifest.toJson())}\n');
        await raf.writeFrom(payload).timeout(timeout);
      } finally {
        await raf.close();
      }
      _status = OmniCoreStatus(
        mode: OmniCoreMode.attached,
        pipePath: pipePath,
        manifest: manifest,
        message: 'Подключён к OmniCoreHostService (module_id=${manifest.moduleId}).',
      );
    } catch (_) {
      _status = OmniCoreStatus(
        mode: OmniCoreMode.standaloneFallback,
        pipePath: pipePath,
        manifest: manifest,
        message: 'Автономный режим (встроенные сервисы DocRadar).',
      );
    }
    return _status;
  }
}
