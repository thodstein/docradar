import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../core/crypto/drb1.dart';
import '../core/webauth/web_crypto.dart';

class WebApiException implements Exception {
  WebApiException(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => message;
}

class WebVaultMeta {
  const WebVaultMeta({
    required this.vaultId,
    required this.saltB64,
    required this.kdf,
    required this.wrappedDek,
    required this.vaultKcv,
    required this.deviceName,
    required this.idleTimeoutMinutes,
  });

  final String vaultId;
  final String saltB64;
  final Map<String, dynamic> kdf;
  final Map<String, dynamic> wrappedDek;
  final String vaultKcv;
  final String deviceName;
  final int idleTimeoutMinutes;

  factory WebVaultMeta.fromJson(Map<String, dynamic> json) => WebVaultMeta(
    vaultId: (json['vault_id'] ?? '').toString(),
    saltB64: (json['salt_b64'] ?? '').toString(),
    kdf: ((json['kdf'] as Map?) ?? const {}).cast<String, dynamic>(),
    wrappedDek: ((json['wrapped_dek'] as Map?) ?? const {})
        .cast<String, dynamic>(),
    vaultKcv: (json['vault_kcv'] ?? '').toString(),
    deviceName: (json['device_name'] ?? 'Компьютер').toString(),
    idleTimeoutMinutes: (json['idle_timeout_minutes'] as num?)?.toInt() ?? 10,
  );
}

class WebPackageFile {
  const WebPackageFile({
    required this.bytes,
    required this.format,
    required this.mimeType,
  });
  final Uint8List bytes;
  final String format;
  final String mimeType;
}

/// Zero-Knowledge API client for the browser: the master password and DEK
/// never leave RAM; all metadata responses and previews are decrypted locally.
class WebApiClient {
  WebApiClient({Dio? dio, String? baseUrl})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: baseUrl ?? Uri.base.origin,
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 120),
              sendTimeout: const Duration(seconds: 120),
              validateStatus: (s) => s != null && s < 500,
            ),
          );

  final Dio _dio;

  static String _newUuid() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static String _errorMessage(int status, dynamic data) {
    if (data is Map) {
      final code = (data['error'] ?? '').toString();
      return switch (code) {
        'wrong_pin' => 'Неверный PIN-код веб-сессии.',
        'too_many_attempts' =>
          'Слишком много неудачных попыток. Попробуйте через 5 минут.',
        'pin_not_configured' => 'PIN веб-сессии не настроен на компьютере.',
        'vault_locked' => 'Хранилище на компьютере заблокировано.',
        'unauthorized' => 'Сессия истекла. Войдите заново.',
        _ => code.isEmpty ? 'Ошибка сервера ($status).' : code,
      };
    }
    return 'Ошибка сервера ($status).';
  }

  Future<Map<String, dynamic>> health() async {
    try {
      final r = await _dio.get<dynamic>('/api/v1/health');
      if (r.data is Map) {
        return (r.data as Map).cast<String, dynamic>();
      }
      if (r.data is String) {
        return (jsonDecode(r.data as String) as Map).cast<String, dynamic>();
      }
      return const {};
    } on DioException {
      throw WebApiException('Нет связи с компьютером DocRadar.');
    }
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> body, {
    String? token,
  }) async {
    try {
      final r = await _dio.post<dynamic>(
        path,
        data: jsonEncode(body),
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {if (token != null) 'authorization': 'Bearer $token'},
          responseType: ResponseType.plain,
        ),
      );
      final status = r.statusCode ?? 0;
      dynamic decoded = r.data;
      if (decoded is String && decoded.trim().isNotEmpty) {
        try {
          decoded = jsonDecode(decoded);
        } catch (_) {}
      }
      if (status >= 200 && status < 300 && decoded is Map) {
        return decoded.cast<String, dynamic>();
      }
      throw WebApiException(_errorMessage(status, decoded), status: status);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      throw WebApiException(
        status != null
            ? _errorMessage(status, e.response?.data)
            : 'Нет связи с компьютером DocRadar.',
        status: status,
      );
    }
  }

  Future<WebVaultMeta> prepare(String pin) async {
    final data = await _postJson('/api/v1/auth/prepare', {'pin': pin});
    return WebVaultMeta.fromJson(data);
  }

  Future<String> login(String pin) async {
    final data = await _postJson('/api/v1/auth/login', {'pin': pin});
    final token = (data['token'] ?? '').toString();
    if (token.isEmpty) throw WebApiException('Сервер не выдал сессию.');
    return token;
  }

  Future<void> logout(String? token) async {
    final t = (token ?? '').trim();
    if (t.isEmpty) return;
    try {
      await _dio.post<dynamic>(
        '/api/v1/auth/logout',
        data: jsonEncode({'token': t}),
        options: Options(
          contentType: Headers.jsonContentType,
          responseType: ResponseType.plain,
        ),
      );
    } catch (_) {}
  }

  /// Derives the KEK from the master password locally, unwraps the DEK in RAM
  /// and verifies `vault_kcv`. Throws [WebApiException] on a wrong password.
  static Future<Uint8List> unlockDek({
    required String masterPassword,
    required WebVaultMeta meta,
  }) async {
    try {
      final salt = base64Decode(meta.saltB64);
      final dek = await WebCrypto.unwrapDek(
        password: masterPassword,
        salt: salt,
        kdf: meta.kdf,
        wrappedDek: meta.wrappedDek,
      );
      if (WebCrypto.computeKcv(dek) != meta.vaultKcv) {
        dek.fillRange(0, dek.length, 0);
        throw WebApiException('Неверный мастер-пароль.');
      }
      return dek;
    } on WebApiException {
      rethrow;
    } catch (_) {
      throw WebApiException('Неверный мастер-пароль или повреждённые данные.');
    }
  }

  Future<dynamic> getEncrypted(
    String path,
    Uint8List webKey,
    String token, {
    Map<String, dynamic>? query,
  }) async {
    Response<dynamic> r;
    try {
      r = await _dio.get<dynamic>(
        path,
        queryParameters: query,
        options: Options(
          headers: {'authorization': 'Bearer $token'},
          responseType: ResponseType.plain,
        ),
      );
    } on DioException {
      throw WebApiException('Нет связи с компьютером DocRadar.');
    }
    final status = r.statusCode ?? 0;
    dynamic decoded = r.data;
    if (decoded is String && decoded.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(decoded);
      } catch (_) {}
    }
    if (status != 200 || decoded is! Map || decoded['enc'] == null) {
      throw WebApiException(_errorMessage(status, decoded), status: status);
    }
    return WebCrypto.decryptJson(webKey, decoded['enc'].toString());
  }

  Future<Uint8List> _getBytes(
    String path,
    String token, {
    Map<String, dynamic>? query,
  }) async {
    Response<dynamic> r;
    try {
      r = await _dio.get<dynamic>(
        path,
        queryParameters: query,
        options: Options(
          headers: {'authorization': 'Bearer $token'},
          responseType: ResponseType.bytes,
        ),
      );
    } on DioException {
      throw WebApiException('Нет связи с компьютером DocRadar.');
    }
    final status = r.statusCode ?? 0;
    final data = r.data;
    if (status != 200) {
      dynamic decoded;
      if (data is List<int>) {
        try {
          decoded = jsonDecode(utf8.decode(data));
        } catch (_) {}
      }
      throw WebApiException(_errorMessage(status, decoded), status: status);
    }
    if (data is Uint8List) return data;
    if (data is List<int>) return Uint8List.fromList(data);
    return Uint8List(0);
  }

  Future<Uint8List> pagePreview({
    required String blobUuid,
    required int page,
    required Uint8List webKey,
    required String token,
  }) async {
    final encrypted = await _getBytes(
      '/api/v1/blobs/$blobUuid/page/$page',
      token,
      query: {'dpi': 120, 'format': 'webp'},
    );
    return WebCrypto.decryptBytes(webKey, encrypted);
  }

  /// Downloads the raw DRB1 blob and decrypts it in browser RAM.
  Future<Uint8List> originalDecrypted({
    required String blobUuid,
    required Uint8List dek,
    required String token,
  }) async {
    final encrypted = await _getBytes('/api/v1/blobs/$blobUuid', token);
    return Drb1ChunkCipher.decrypt(encrypted, dek, blobUuid);
  }

  /// Creates or updates a document card via an encrypted JSON envelope.
  Future<Map<String, dynamic>> upsertDocument({
    String? id,
    required String title,
    String? docType,
    String? docNumber,
    String? issuer,
    String? notes,
    String? folderId,
    int? dueDateMs,
    required Uint8List webKey,
    required String token,
  }) async {
    final envelope = await WebCrypto.encryptJson(webKey, {
      if (id != null && id.isNotEmpty) 'id': id,
      'title': title,
      if (docType != null && docType.isNotEmpty) 'doc_type': docType,
      if (docNumber != null) 'doc_number': docNumber,
      if (issuer != null) 'issuer': issuer,
      if (notes != null) 'notes': notes,
      if (folderId != null) 'folder_id': folderId,
      if (dueDateMs != null) 'due_date_ms': dueDateMs,
    });
    Response<dynamic> r;
    try {
      r = await _dio.post<dynamic>(
        '/api/v1/documents',
        data: jsonEncode({'enc': envelope}),
        options: Options(
          headers: {
            'authorization': 'Bearer $token',
            'content-type': 'application/json; charset=utf-8',
          },
          responseType: ResponseType.plain,
        ),
      );
    } on DioException {
      throw WebApiException('Не удалось сохранить документ: нет связи.');
    }
    final status = r.statusCode ?? 0;
    dynamic decoded = r.data;
    if (decoded is String && decoded.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(decoded);
      } catch (_) {}
    }
    if (status != 200 || decoded is! Map || decoded['enc'] == null) {
      throw WebApiException(_errorMessage(status, decoded), status: status);
    }
    return ((await WebCrypto.decryptJson(
      webKey,
      decoded['enc'].toString(),
    )) as Map).cast<String, dynamic>();
  }

  /// Creates a new archive folder via an encrypted JSON envelope.
  Future<Map<String, dynamic>> createFolder({
    required String name,
    String? parentId,
    required Uint8List webKey,
    required String token,
  }) async {
    final envelope = await WebCrypto.encryptJson(webKey, {
      'name': name,
      if (parentId != null && parentId.isNotEmpty) 'parent_id': parentId,
    });
    Response<dynamic> r;
    try {
      r = await _dio.post<dynamic>(
        '/api/v1/folders',
        data: jsonEncode({'enc': envelope}),
        options: Options(
          headers: {
            'authorization': 'Bearer $token',
            'content-type': 'application/json; charset=utf-8',
          },
          responseType: ResponseType.plain,
        ),
      );
    } on DioException {
      throw WebApiException('Не удалось создать папку: нет связи.');
    }
    final status = r.statusCode ?? 0;
    dynamic decoded = r.data;
    if (decoded is String && decoded.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(decoded);
      } catch (_) {}
    }
    if (status != 200 || decoded is! Map || decoded['enc'] == null) {
      throw WebApiException(_errorMessage(status, decoded), status: status);
    }
    return ((await WebCrypto.decryptJson(
      webKey,
      decoded['enc'].toString(),
    )) as Map).cast<String, dynamic>();
  }

  /// Moves a document to [folderId] (or root when null) via encrypted envelope.
  Future<Map<String, dynamic>> moveDocument({
    required String documentId,
    String? folderId,
    bool? isArchived,
    required Uint8List webKey,
    required String token,
  }) async {
    final envelope = await WebCrypto.encryptJson(webKey, {
      'folder_id': folderId ?? '',
      if (isArchived != null) 'is_archived': isArchived,
    });
    Response<dynamic> r;
    try {
      r = await _dio.post<dynamic>(
        '/api/v1/documents/$documentId/move',
        data: jsonEncode({'enc': envelope}),
        options: Options(
          headers: {
            'authorization': 'Bearer $token',
            'content-type': 'application/json; charset=utf-8',
          },
          responseType: ResponseType.plain,
        ),
      );
    } on DioException {
      throw WebApiException('Не удалось переместить документ: нет связи.');
    }
    final status = r.statusCode ?? 0;
    dynamic decoded = r.data;
    if (decoded is String && decoded.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(decoded);
      } catch (_) {}
    }
    if (status != 200 || decoded is! Map || decoded['enc'] == null) {
      throw WebApiException(_errorMessage(status, decoded), status: status);
    }
    return ((await WebCrypto.decryptJson(
      webKey,
      decoded['enc'].toString(),
    )) as Map).cast<String, dynamic>();
  }

  /// Public GitHub Releases metadata + update manifest summary from the PC.
  Future<Map<String, dynamic>> releases({
    required Uint8List webKey,
    required String token,
    bool refresh = false,
  }) async {
    final data = await getEncrypted(
      '/api/v1/releases',
      webKey,
      token,
      query: refresh ? {'refresh': '1'} : null,
    );
    return ((data as Map?) ?? const {}).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> uploadEncrypted({
    required Uint8List plainBytes,
    required String filename,
    required String mimeType,
    required String? folderId,
    required Uint8List dek,
    required Uint8List webKey,
    required String token,
    void Function(double fraction)? onProgress,
  }) async {
    final blobUuid = _newUuid();
    final encrypted = await Drb1ChunkCipher.encrypt(plainBytes, dek, blobUuid);
    final sha = WebCrypto.sha256Hex(plainBytes);
    final envelope = await WebCrypto.encryptJson(webKey, {
      'blob_uuid': blobUuid,
      'filename': filename,
      'mime_type': mimeType,
      'folder_id': folderId,
      'nonce_b64': base64Encode(encrypted.baseNonce),
      'sha256': sha,
      'size_bytes': encrypted.bytes.length,
      'plain_bytes': plainBytes.length,
      'data_b64': base64Encode(encrypted.bytes),
    });
    Response<dynamic> r;
    try {
      r = await _dio.post<dynamic>(
        '/api/v1/upload',
        data: envelope,
        onSendProgress: (sent, total) {
          if (total > 0) onProgress?.call((sent / total).clamp(0.0, 1.0));
        },
        options: Options(
          headers: {
            'authorization': 'Bearer $token',
            'content-type': 'text/plain; charset=utf-8',
          },
          responseType: ResponseType.plain,
        ),
      );
    } on DioException {
      throw WebApiException('Не удалось загрузить файл: нет связи.');
    }
    final status = r.statusCode ?? 0;
    dynamic decoded = r.data;
    if (decoded is String && decoded.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(decoded);
      } catch (_) {}
    }
    if (status != 200) {
      throw WebApiException(_errorMessage(status, decoded), status: status);
    }
    if (decoded is! Map || decoded['enc'] == null) {
      throw WebApiException('Неожиданный ответ сервера загрузки.');
    }
    return ((await WebCrypto.decryptJson(
      webKey,
      decoded['enc'].toString(),
    )) as Map).cast<String, dynamic>();
  }

  Future<WebPackageFile> exportBundle({
    required List<String> documentIds,
    required String format,
    required Uint8List webKey,
    required String token,
  }) async {
    Response<dynamic> r;
    try {
      r = await _dio.get<dynamic>(
        '/api/v1/export',
        queryParameters: {'ids': documentIds.join(','), 'format': format},
        options: Options(
          headers: {'authorization': 'Bearer $token'},
          responseType: ResponseType.bytes,
        ),
      );
    } on DioException {
      throw WebApiException('Не удалось сформировать пакет.');
    }
    final status = r.statusCode ?? 0;
    final data = r.data;
    if (status != 200) {
      dynamic decoded;
      if (data is List<int>) {
        try {
          decoded = jsonDecode(utf8.decode(data.cast<int>()));
        } catch (_) {}
      }
      throw WebApiException(_errorMessage(status, decoded), status: status);
    }
    if (data is! List<int>) {
      throw WebApiException(
        'Неожиданный ответ сервера экспорта.',
        status: status,
      );
    }
    final encrypted = data is Uint8List
        ? data
        : Uint8List.fromList(data.cast<int>());
    final clear = await WebCrypto.decryptBytes(webKey, encrypted);
    return WebPackageFile(
      bytes: clear,
      format: (r.headers.value('x-docradar-format') ?? format).toLowerCase(),
      mimeType:
          r.headers.value('x-docradar-mime') ??
          (format == 'pdf' ? 'application/pdf' : 'application/zip'),
    );
  }
}
