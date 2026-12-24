import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:path/path.dart' as p;
import 'package:pointycastle/export.dart' show ECPrivateKey, ECPublicKey;

/// Self-signed TLS identity used by the LAN sync server (spec 9.1, 9.5).
///
/// The certificate is an ECDSA P-256 certificate valid for 10 years. Clients
/// pin it strictly by the SHA-256 fingerprint of its DER encoding, which is
/// transmitted inside the pairing QR payload as `cert_sha256` and stored in
/// `paired_devices.cert_fingerprint_sha256`.
class SyncTlsIdentity {
  const SyncTlsIdentity({
    required this.certPem,
    required this.privateKeyPem,
    required this.fingerprintSha256,
  });

  final String certPem;
  final String privateKeyPem;

  /// Lowercase hex SHA-256 of the certificate DER.
  final String fingerprintSha256;

  SecurityContext serverContext() => SecurityContext()
    ..useCertificateChainBytes(utf8.encode(certPem))
    ..usePrivateKeyBytes(utf8.encode(privateKeyPem));

  static String fingerprintOfPem(String certPem) =>
      sha256.convert(_pemToDer(certPem)).toString();

  static List<int> _pemToDer(String pem) {
    final body = pem
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('-----'))
        .join();
    return base64.decode(body);
  }
}

/// Creates and persists the device TLS identity in the vault directory
/// (`<vault>/lan_tls/cert.pem` and `key.pem`) so paired devices keep trusting
/// the same certificate across restarts.
class SyncTlsStore {
  const SyncTlsStore._();

  static SyncTlsIdentity ensure(
    Directory dir, {
    String commonName = 'DocRadar',
  }) {
    final certFile = File(p.join(dir.path, 'cert.pem'));
    final keyFile = File(p.join(dir.path, 'key.pem'));
    if (certFile.existsSync() && keyFile.existsSync()) {
      try {
        final certPem = certFile.readAsStringSync();
        final keyPem = keyFile.readAsStringSync();
        if (certPem.contains('BEGIN CERTIFICATE') &&
            keyPem.contains('PRIVATE KEY')) {
          return SyncTlsIdentity(
            certPem: certPem,
            privateKeyPem: keyPem,
            fingerprintSha256: SyncTlsIdentity.fingerprintOfPem(certPem),
          );
        }
      } catch (_) {
        // Fall through and regenerate a fresh identity.
      }
    }
    final identity = generate(commonName: commonName);
    dir.createSync(recursive: true);
    certFile.writeAsStringSync(identity.certPem, flush: true);
    keyFile.writeAsStringSync(identity.privateKeyPem, flush: true);
    return identity;
  }

  static SyncTlsIdentity generate({String commonName = 'DocRadar'}) {
    final pair = CryptoUtils.generateEcKeyPair(curve: 'prime256v1');
    final privateKey = pair.privateKey as ECPrivateKey;
    final publicKey = pair.publicKey as ECPublicKey;
    final csr = X509Utils.generateEccCsrPem(
      {'commonName': commonName},
      privateKey,
      publicKey,
      signingAlgorithm: 'SHA-256',
    );
    final rng = Random.secure();
    final serialBytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final serial = BigInt.parse(
      serialBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
      radix: 16,
    );
    final certPem = X509Utils.generateSelfSignedCertificate(
      privateKey,
      csr,
      3650,
      sans: const ['docradar.local'],
      // Note: basic_utils 5.8.2 writes an invalid trailing bit into the
      // keyUsage BIT STRING (0x01 padding bit set), which BoringSSL rejects as
      // CANNOT_PARSE_LEAF_CERT. Leaving keyUsage absent is valid X.509 and
      // allows digitalSignature for TLS authentication.
      extKeyUsage: const [ExtendedKeyUsage.SERVER_AUTH],
      cA: false,
      serialNumber: serial.toString(),
      notBefore: DateTime.now().toUtc().subtract(const Duration(days: 1)),
    );
    final keyPem = CryptoUtils.encodePrivateEcdsaKeyToPkcs8(privateKey);
    return SyncTlsIdentity(
      certPem: certPem,
      privateKeyPem: keyPem,
      fingerprintSha256: SyncTlsIdentity.fingerprintOfPem(certPem),
    );
  }
}

/// True when [error] (usually a DioException) was caused by a rejected TLS
/// certificate. Dart's HttpClient reports pin mismatches through
/// `HandshakeException` inside `DioExceptionType.unknown`, while Android and
/// other adapters may surface `DioExceptionType.badCertificate`.
bool isCertificateRejection(Object? error) {
  var current = error;
  for (var depth = 0; depth < 4 && current != null; depth++) {
    if (current is HandshakeException || current is TlsException) return true;
    if (current is DioException) {
      if (current.type == DioExceptionType.badCertificate) return true;
      current = current.error;
      continue;
    }
    final text = current.toString();
    return text.contains('CERTIFICATE_VERIFY_FAILED') ||
        text.contains('HandshakeException') ||
        text.contains('badCertificate');
  }
  return false;
}

/// Constant-form fingerprint check for a DER-encoded peer certificate.
bool certificateMatchesPin(List<int> der, String pinnedSha256Hex) {
  final pin = pinnedSha256Hex.trim().toLowerCase();
  if (pin.isEmpty) return false;
  return sha256.convert(der).toString().toLowerCase() == pin;
}

/// HTTP client that accepts exactly the pinned self-signed certificate.
///
/// When [allowUnpinned] is true (legacy pairing QR without `cert_sha256`), any
/// certificate is accepted; the pairing key exchange itself is still protected
/// by the X25519 secret encoded in the QR.
HttpClient createPinnedHttpClient({
  required String pinnedSha256Hex,
  bool allowUnpinned = false,
  Duration connectTimeout = const Duration(seconds: 12),
  void Function(List<int> der)? onPeerCertificate,
}) {
  final pin = pinnedSha256Hex.trim().toLowerCase();
  final client = HttpClient()..connectionTimeout = connectTimeout;
  client.badCertificateCallback = (cert, host, port) {
    onPeerCertificate?.call(cert.der);
    if (pin.isEmpty) return allowUnpinned;
    return certificateMatchesPin(cert.der, pin);
  };
  return client;
}

/// Builds a Dio instance for talking to the LAN sync server over HTTPS with
/// strict certificate pinning.
Dio createPinnedDio({
  required String host,
  required int port,
  required String pinnedSha256Hex,
  bool allowUnpinned = false,
  Duration connectTimeout = const Duration(seconds: 12),
  Duration receiveTimeout = const Duration(seconds: 90),
  Duration sendTimeout = const Duration(seconds: 90),
  void Function(List<int> der)? onPeerCertificate,
}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: 'https://$host:$port',
      connectTimeout: connectTimeout,
      receiveTimeout: receiveTimeout,
      sendTimeout: sendTimeout,
      validateStatus: (_) => true,
    ),
  );
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () => createPinnedHttpClient(
      pinnedSha256Hex: pinnedSha256Hex,
      allowUnpinned: allowUnpinned,
      connectTimeout: connectTimeout,
      onPeerCertificate: onPeerCertificate,
    ),
  );
  return dio;
}
