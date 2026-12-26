import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' as d;
import 'package:shelf/shelf.dart';

import '../../core/database/app_database.dart';
import '../webauth/totp_service.dart';

/// Browser session journal + PIN rate limiting (E2.3 / W2).
///
/// Sessions live in the `web_sessions` table. Tokens are random 256-bit hex
/// strings; the server accepts them only via `Authorization: Bearer <token>`
/// and rejects revoked sessions with HTTP 401.
class WebAuthService {
  WebAuthService({
    required this.db,
    required this.pinProvider,
    this.totpSecretProvider,
    DateTime Function()? now,
    this.maxAttempts = 5,
    this.lockoutDuration = const Duration(minutes: 5),
    this.idleTimeoutMinutes,
  }) : _now = now ?? DateTime.now;

  final AppDatabase db;
  final String Function() pinProvider;

  /// Optional RFC 6238 Base32 TOTP secret provider. When non-empty, a valid
  /// 6-digit TOTP code is accepted alongside the PIN (with replay protection
  /// and the same 5-attempt lockout).
  final String? Function()? totpSecretProvider;
  final DateTime Function() _now;
  final int maxAttempts;
  final Duration lockoutDuration;
  int? _lastTotpStep;

  /// Server-side idle timeout: tokens unused longer than this are revoked
  /// even if the browser tab vanished without delivering its logout beacon.
  final int Function()? idleTimeoutMinutes;

  static const Duration maxSessionAge = Duration(hours: 24);

  final Map<String, _AttemptState> _attempts = {};
  int _globalFailures = 0;
  DateTime? _globalLockedUntil;

  static String generatePin() {
    final rnd = Random.secure();
    final b = StringBuffer();
    for (var i = 0; i < 6; i++) {
      b.write(rnd.nextInt(10));
    }
    return b.toString();
  }

  static String generateToken() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(32, (_) => rnd.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static bool constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  /// Validates the web access PIN with per-client rate limiting: after
  /// [maxAttempts] failures the client is locked for [lockoutDuration].
  Future<({bool ok, String? error, int status})> verifyPin(
    String pin, {
    String clientIp = '',
  }) async {
    final key = clientIp.isEmpty ? 'unknown' : clientIp;
    final now = _now();
    // Global lockout cannot be bypassed by spoofing X-Forwarded-For or by
    // rotating source addresses through the tunnel.
    if (_globalLockedUntil != null) {
      if (now.isBefore(_globalLockedUntil!)) {
        return (ok: false, error: 'too_many_attempts', status: 429);
      }
      _globalLockedUntil = null;
      _globalFailures = 0;
    }
    // Bound memory: drop stale per-IP entries when the map grows.
    if (_attempts.length > 128) {
      _attempts.removeWhere(
        (_, s) =>
            s.failures == 0 ||
            (s.lockedUntil != null && !now.isBefore(s.lockedUntil!)),
      );
      if (_attempts.length > 256) _attempts.clear();
    }
    final state = _attempts.putIfAbsent(key, _AttemptState.new);
    if (state.lockedUntil != null && now.isBefore(state.lockedUntil!)) {
      return (ok: false, error: 'too_many_attempts', status: 429);
    }
    if (state.lockedUntil != null && !now.isBefore(state.lockedUntil!)) {
      state.lockedUntil = null;
      state.failures = 0;
    }
    final expected = pinProvider().trim();
    final totpSecret = totpSecretProvider?.call()?.trim() ?? '';
    if (expected.isEmpty && totpSecret.isEmpty) {
      return (ok: false, error: 'pin_not_configured', status: 403);
    }
    final provided = pin.trim();
    var ok = expected.isNotEmpty && constantTimeEquals(provided, expected);
    if (!ok && totpSecret.isNotEmpty) {
      final matchedStep = TotpService.verifyCode(
        totpSecret,
        provided,
        now: now,
        window: 1,
        lastUsedStep: _lastTotpStep,
      );
      if (matchedStep != null) {
        _lastTotpStep = matchedStep;
        ok = true;
      }
    }
    if (!ok) {
      state.failures++;
      _globalFailures++;
      if (state.failures >= maxAttempts) {
        state.lockedUntil = now.add(lockoutDuration);
      }
      if (_globalFailures >= maxAttempts) {
        _globalLockedUntil = now.add(lockoutDuration);
        return (ok: false, error: 'too_many_attempts', status: 429);
      }
      if (state.lockedUntil != null) {
        return (ok: false, error: 'too_many_attempts', status: 429);
      }
      return (ok: false, error: 'wrong_pin', status: 401);
    }
    state.failures = 0;
    state.lockedUntil = null;
    _globalFailures = 0;
    _globalLockedUntil = null;
    return (ok: true, error: null, status: 200);
  }

  Future<WebSession> createSession({
    required String clientIp,
    required String userAgent,
  }) async {
    final token = generateToken();
    final ts = _now().millisecondsSinceEpoch;
    await db
        .into(db.webSessions)
        .insert(
          WebSessionsCompanion.insert(
            id: token,
            createdAt: ts,
            lastSeenAt: ts,
            clientIp: d.Value(clientIp),
            userAgent: d.Value(userAgent),
            isRevoked: const d.Value(0),
          ),
        );
    return (await (db.select(
      db.webSessions,
    )..where((t) => t.id.equals(token))).getSingle());
  }

  /// Returns the active session for [bearerToken] or null when the token is
  /// unknown/revoked. Updates `last_seen_at` at most once per 30 seconds.
  Future<WebSession?> authenticate(
    String? bearerToken, {
    String clientIp = '',
  }) async {
    final token = (bearerToken ?? '').trim();
    if (token.isEmpty) return null;
    final row =
        await (db.select(db.webSessions)
              ..where((t) => t.id.equals(token) & t.isRevoked.equals(0)))
            .getSingleOrNull();
    if (row == null) return null;
    final now = _now().millisecondsSinceEpoch;
    final idleLimit = (idleTimeoutMinutes?.call() ?? 10) * 60000;
    final expiredByIdle = idleLimit > 0 && now - row.lastSeenAt > idleLimit;
    final expiredByAge = now - row.createdAt > maxSessionAge.inMilliseconds;
    if (expiredByIdle || expiredByAge) {
      await (db.update(db.webSessions)..where((t) => t.id.equals(token))).write(
        const WebSessionsCompanion(isRevoked: d.Value(1)),
      );
      return null;
    }
    if (now - row.lastSeenAt >= 30000) {
      await (db.update(db.webSessions)..where((t) => t.id.equals(token))).write(
        WebSessionsCompanion(lastSeenAt: d.Value(now)),
      );
      return row.copyWith(lastSeenAt: now);
    }
    return row;
  }

  Future<bool> logout(String? token) async {
    final id = (token ?? '').trim();
    if (id.isEmpty) return false;
    final updated =
        await (db.update(db.webSessions)..where((t) => t.id.equals(id))).write(
          const WebSessionsCompanion(isRevoked: d.Value(1)),
        );
    return updated > 0;
  }

  /// «Завершить все сессии» / «Выйти везде»: instantly revokes every token.
  Future<int> revokeAll() async {
    final active = await (db.select(
      db.webSessions,
    )..where((t) => t.isRevoked.equals(0))).get();
    await (db.update(db.webSessions)..where((t) => t.isRevoked.equals(0)))
        .write(const WebSessionsCompanion(isRevoked: d.Value(1)));
    return active.length;
  }

  Future<List<WebSession>> recentSessions({int limit = 20}) async {
    final rows = await (db.select(
      db.webSessions,
    )..orderBy([(t) => d.OrderingTerm.desc(t.lastSeenAt)])).get();
    return rows.take(limit).toList();
  }
}

class _AttemptState {
  int failures = 0;
  DateTime? lockedUntil;
}

/// Shelf middleware enforcing the browser session token on `/api/v1/*`
/// routes, except the explicitly public health/auth endpoints.
class WebAuthMiddleware {
  WebAuthMiddleware(this.auth);

  final WebAuthService auth;

  static const Set<String> publicPaths = {
    '/api/v1/health',
    '/api/v1/auth/prepare',
    '/api/v1/auth/login',
    '/api/v1/auth/logout',
  };

  static String clientIpOf(Request request) {
    // Never trust client-controlled X-Forwarded-For/X-Real-IP: only the
    // actual socket peer address is used for the session journal. Global PIN
    // lockout in WebAuthService protects against IP rotation/tunnel spoofing.
    try {
      final info = request.context['shelf.io.connection_info'];
      if (info != null) {
        final remote = (info as dynamic).remoteAddress;
        final value = remote.toString().trim();
        if (value.isNotEmpty) return value;
      }
    } catch (_) {}
    return '127.0.0.1';
  }

  static String? bearerOf(Request request) {
    final header = request.headers['authorization'];
    if (header == null) return null;
    final trimmed = header.trim();
    if (trimmed.toLowerCase().startsWith('bearer ')) {
      return trimmed.substring(7).trim();
    }
    return null;
  }

  bool _needsAuth(Request request) {
    final path = request.requestedUri.path;
    if (!path.startsWith('/api/')) return false;
    return !publicPaths.contains(path);
  }

  Middleware call() {
    return (inner) => (request) async {
      if (!_needsAuth(request)) {
        return inner(
          request.change(
            context: {...request.context, 'web_client_ip': clientIpOf(request)},
          ),
        );
      }
      final token = bearerOf(request);
      final session = await auth.authenticate(
        token,
        clientIp: clientIpOf(request),
      );
      if (session == null) {
        return Response(
          401,
          body: jsonEncode({'error': 'unauthorized'}),
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'www-authenticate': 'Bearer',
            'cache-control': 'no-store',
          },
        );
      }
      return inner(
        request.change(
          context: {
            ...request.context,
            'web_session': session,
            'web_token': token,
            'web_client_ip': clientIpOf(request),
          },
        ),
      );
    };
  }
}
