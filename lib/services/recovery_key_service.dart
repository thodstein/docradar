import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/crypto/crypto_service.dart';
import '../core/crypto/recovery_key.dart';
import '../core/crypto/vault_manager.dart';
import '../core/pdf/pdf_bundle_builder.dart';
import '../core/utils/dr_date.dart';
import 'font_service.dart';

/// High-level Recovery Key lifecycle (E1): generation of the 24 BIP-39 words,
/// binding to the vault DEK, password reset without data loss and the
/// printable «Лист экстренного доступа в сейф» with a QR code.
class RecoveryKeyService {
  RecoveryKeyService({required this.vault, CryptoService? crypto})
    : crypto = crypto ?? vault.crypto;

  final VaultManager vault;
  final CryptoService crypto;

  static const int wordCount = 24;
  static const String sheetTitle = 'Лист экстренного доступа в сейф';

  /// Generates a fresh 24-word BIP-39 phrase (256-bit entropy).
  static String generatePhrase() => generateRecoveryWords(randomBytes(32));

  static String fingerprint(String phrase) => recoveryKeyFingerprint(phrase);

  static String formatForPrint(String phrase) =>
      formatRecoveryKeyForPrint(phrase);

  /// QR payload printed on the recovery sheet. The lock screen accepts both
  /// this URI and a plain 24-word phrase.
  static String qrPayload(String phrase) {
    final normalized = phrase
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .join(' ');
    return Uri(
      scheme: 'docradar',
      host: 'recovery',
      queryParameters: {'words': normalized},
    ).toString();
  }

  /// Extracts a recovery phrase from a scanned QR payload (URI or raw phrase).
  static String? phraseFromQr(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final uri = Uri.tryParse(text);
    if (uri != null && uri.scheme == 'docradar' && uri.host == 'recovery') {
      final words = uri.queryParameters['words'];
      if (words != null && words.trim().isNotEmpty) {
        return words.trim().toLowerCase().split(RegExp(r'\s+')).join(' ');
      }
    }
    final candidate = text.toLowerCase().split(RegExp(r'\s+')).join(' ');
    return candidate.split(' ').length == wordCount ? candidate : null;
  }

  /// Validates a recovery phrase against the vault without changing it.
  Future<bool> verifyPhrase(String phrase) async {
    final meta = vault.meta;
    if (meta == null) return false;
    try {
      final dek = await crypto.unwrapDekWithRecoveryKey(
        meta.recoveryWrappedDek,
        phrase,
      );
      final ok = crypto.computeKcv(dek) == meta.vaultKcv;
      for (var i = 0; i < dek.length; i++) {
        dek[i] = 0;
      }
      return ok;
    } on RecoveryKeyFormatException {
      rethrow;
    } catch (_) {
      return false;
    }
  }

  /// Generates and stores a new recovery-wrapped DEK for an unlocked vault.
  Future<String> rotate() => vault.regenerateRecoveryKey();

  /// Sets a new master password using the recovery phrase, keeping the same
  /// DEK (and therefore the database and encrypted blobs intact).
  Future<void> resetMasterPassword(String phrase, String newPassword) =>
      vault.resetMasterPasswordWithRecoveryKey(phrase, newPassword);

  /// Unlocks the vault with the recovery phrase (used after verification).
  Future<void> unlockWithPhrase(String phrase) =>
      vault.unlockWithRecoveryKey(phrase);

  /// Builds the printable A4 «Лист экстренного доступа в сейф» PDF with the
  /// 24 words, vault fingerprint and a QR code.
  Future<Uint8List> buildRecoverySheetPdf(
    String phrase, {
    BundleFonts? fonts,
    DateTime? generatedAt,
  }) async {
    final normalized = phrase.trim().toLowerCase();
    if (normalized.split(RegExp(r'\s+')).length != wordCount) {
      throw const RecoveryKeyFormatException(
        'Ключ восстановления должен состоять из 24 слов.',
      );
    }
    // Validates the BIP-39 checksum before printing.
    recoveryWordsToEntropy(normalized);
    final loaded = fonts ?? await FontService.load();
    final regular = pw.Font.ttf(loaded.regular.buffer.asByteData());
    final bold = pw.Font.ttf(loaded.bold.buffer.asByteData());
    final now = generatedAt ?? DateTime.now();
    final fp = fingerprint(normalized);
    final words = normalized.split(RegExp(r'\s+'));
    final pdf = pw.Document(
      title: sheetTitle,
      author: 'DocRadar',
      creator: 'DocRadar',
    );
    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(34, 34, 34, 30),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'DOCRADAR',
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 10,
                    letterSpacing: 2.2,
                    color: PdfColors.teal700,
                  ),
                ),
                pw.Text(
                  formatDateLongRu(now),
                  style: pw.TextStyle(
                    font: regular,
                    fontSize: 8.5,
                    color: PdfColors.blueGrey600,
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 12),
            pw.Text(
              sheetTitle,
              style: pw.TextStyle(
                font: bold,
                fontSize: 22,
                color: PdfColors.blueGrey900,
              ),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'Ключ восстановления доступа к хранилищу DocRadar (24 слова BIP-39, 256 бит). '
              'Храните лист отдельно от устройства: тот, кто получит ключ, сможет задать новый мастер-пароль.',
              style: pw.TextStyle(
                font: regular,
                fontSize: 9.5,
                color: PdfColors.blueGrey700,
                lineSpacing: 2,
              ),
            ),
            pw.SizedBox(height: 14),
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.blueGrey300, width: 1),
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'КЛЮЧ ВОССТАНОВЛЕНИЯ',
                          style: pw.TextStyle(
                            font: bold,
                            fontSize: 8,
                            letterSpacing: 1.2,
                            color: PdfColors.blueGrey500,
                          ),
                        ),
                        pw.SizedBox(height: 8),
                        for (var row = 0; row < 4; row++)
                          pw.Padding(
                            padding: const pw.EdgeInsets.only(bottom: 7),
                            child: pw.Text(
                              '${(row * 6 + 1).toString().padLeft(2, '0')}  '
                              '${words.sublist(row * 6, row * 6 + 6).map((w) => w.padRight(10)).join(' ')}',
                              style: pw.TextStyle(
                                font: bold,
                                fontSize: 13,
                                color: PdfColors.blueGrey900,
                              ),
                            ),
                          ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          'Отпечаток: $fp · ID хранилища: ${vault.vaultId}',
                          style: pw.TextStyle(
                            font: regular,
                            fontSize: 8,
                            color: PdfColors.blueGrey600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 14),
                  pw.Column(
                    children: [
                      pw.BarcodeWidget(
                        barcode: pw.Barcode.qrCode(),
                        data: qrPayload(normalized),
                        width: 118,
                        height: 118,
                        drawText: false,
                        color: PdfColors.blueGrey900,
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'QR для сканирования',
                        style: pw.TextStyle(
                          font: regular,
                          fontSize: 7,
                          color: PdfColors.blueGrey600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 14),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: PdfColors.amber50,
                borderRadius: pw.BorderRadius.circular(4),
                border: pw.Border.all(color: PdfColors.amber200),
              ),
              child: pw.Text(
                'Как восстановить доступ: на экране входа нажмите «Забыли пароль? Восстановить по ключу», '
                'введите 24 слова или отсканируйте QR, задайте новый мастер-пароль. '
                'База данных и зашифрованные сканы останутся на месте. '
                'После смены пароля этот ключ можно перевыпустить в разделе «Настройки → Безопасность».',
                style: pw.TextStyle(
                  font: regular,
                  fontSize: 8.8,
                  color: PdfColors.blueGrey800,
                  lineSpacing: 2,
                ),
              ),
            ),
            pw.Spacer(),
            pw.Text(
              'Сформировано локально DocRadar. Мастер-пароль и ключ шифрования не сохраняются в открытом виде.',
              style: pw.TextStyle(
                font: regular,
                fontSize: 7,
                color: PdfColors.blueGrey500,
              ),
            ),
          ],
        ),
      ),
    );
    return Uint8List.fromList(await pdf.save());
  }

  /// UTF-8 text version for saving next to the PDF.
  static String buildTextSheet(String phrase) {
    final normalized = phrase.trim().toLowerCase();
    return 'DocRadar — $sheetTitle\n\n'
        '${formatRecoveryKeyForPrint(normalized)}\n\n'
        'Отпечаток: ${fingerprint(normalized)}\n'
        'Введите эти 24 слова на экране входа: «Забыли пароль? Восстановить по ключу».\n';
  }

  static List<int> encodeText(String phrase) =>
      utf8.encode(buildTextSheet(phrase));
}
