import 'package:dio/dio.dart';

/// A single, already depersonalized alert item.
///
/// Only [title], [category] and [daysLeft] are ever carried to Telegram.
/// Document numbers, OCR text and file contents are intentionally not fields
/// of this type.
class TelegramAlertItem {
  const TelegramAlertItem({this.title = '', this.category = '', this.daysLeft});

  final String title;
  final String category;
  final int? daysLeft;
}

/// Optional, disabled-by-default Telegram fallback notifier.
///
/// The notifier sends only a short depersonalized message. It never sends
/// document numbers, OCR text, file contents or credentials in logs.
class TelegramNotifier {
  TelegramNotifier({Dio? dio, String baseUrl = 'https://api.telegram.org'})
    : _dio = dio ?? Dio(),
      _baseUrl = baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');

  final Dio _dio;
  final String _baseUrl;

  static const int soonWindowDays = 7;
  static const int criticalWindowDays = 3;
  static const int maxMessageItems = 10;
  static const int maxTextLength = 120;

  /// Removes control characters, collapses whitespace and caps length so a
  /// title/category can never smuggle multi-line OCR text into a message.
  static String sanitizeText(String s) {
    final cleaned = s
        .replaceAll(RegExp(r'[\u0000-\u001F\u007F]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.length <= maxTextLength) return cleaned;
    return '${cleaned.substring(0, maxTextLength - 1)}…';
  }

  /// Whitelisted digest representation: only these three fields exist.
  static List<Map<String, dynamic>> buildDigestItems(
    Iterable<TelegramAlertItem> items,
  ) {
    return List<Map<String, dynamic>>.unmodifiable(
      items.map(
        (item) => <String, dynamic>{
          'title': sanitizeText(item.title),
          'category': sanitizeText(item.category),
          'daysLeft': item.daysLeft,
        },
      ),
    );
  }

  /// Builds a short depersonalized digest/critical message.
  ///
  /// The visible lines intentionally use only the category (falling back to a
  /// sanitized title when category is empty) and the number of remaining days.
  static String buildMessage({
    required bool digest,
    required Iterable<TelegramAlertItem> items,
    DateTime? now,
  }) {
    final list = items.toList(growable: false);
    final total = list.length;
    final overdue = list
        .where((item) => item.daysLeft != null && item.daysLeft! < 0)
        .length;
    final soon = list
        .where(
          (item) =>
              item.daysLeft != null &&
              item.daysLeft! >= 0 &&
              item.daysLeft! <= soonWindowDays,
        )
        .length;
    final date = _formatDate(now ?? DateTime.now());
    final buffer = StringBuffer();
    final header = digest ? 'сводка' : 'срочно';
    buffer.write(
      'DocRadar: $header на $date · всего $total · просрочено $overdue · скоро $soon',
    );

    final visible = list.take(maxMessageItems);
    for (final item in visible) {
      final rawLabel = item.category.isNotEmpty ? item.category : item.title;
      final label = sanitizeText(rawLabel);
      final safeLabel = label.isEmpty ? 'Документ' : label;
      final days = item.daysLeft;
      final String suffix;
      if (days == null) {
        suffix = 'срок не указан';
      } else if (days < 0) {
        suffix = 'просрочено на ${-days} дн.';
      } else if (days == 0) {
        suffix = 'срок сегодня';
      } else {
        suffix = 'осталось $days дн.';
      }
      buffer.write('\n• $safeLabel · $suffix');
    }
    if (total > maxMessageItems) {
      buffer.write('\n… ещё ${total - maxMessageItems}');
    }
    return buffer.toString();
  }

  Future<bool> sendDigest({
    required bool enabled,
    String? token,
    String? chatId,
    required Iterable<TelegramAlertItem> items,
    DateTime? now,
  }) {
    return _sendMessage(
      enabled: enabled,
      token: token,
      chatId: chatId,
      text: buildMessage(digest: true, items: items, now: now),
    );
  }

  Future<bool> sendList({
    required bool enabled,
    String? token,
    String? chatId,
    required Iterable<TelegramAlertItem> items,
    DateTime? now,
  }) {
    return _sendMessage(
      enabled: enabled,
      token: token,
      chatId: chatId,
      text: buildMessage(digest: false, items: items, now: now),
    );
  }

  /// Sends a critical-buffer alert only when at least one item is overdue or
  /// due within [criticalWindowDays].
  Future<bool> maybeShowCritical({
    required bool enabled,
    String? token,
    String? chatId,
    required Iterable<TelegramAlertItem> items,
    DateTime? now,
  }) {
    final normalizedToken = token?.trim() ?? '';
    final normalizedChatId = chatId?.trim() ?? '';
    if (!enabled || normalizedToken.isEmpty || normalizedChatId.isEmpty) {
      return Future<bool>.value(false);
    }
    final critical = items
        .where(
          (item) =>
              item.daysLeft != null && item.daysLeft! <= criticalWindowDays,
        )
        .toList(growable: false);
    if (critical.isEmpty) return Future<bool>.value(false);
    return _sendMessage(
      enabled: enabled,
      token: normalizedToken,
      chatId: normalizedChatId,
      text: buildMessage(digest: false, items: critical, now: now),
    );
  }

  /// Sends a short fixed test message without any document data.
  Future<bool> sendTest({
    required bool enabled,
    String? token,
    String? chatId,
  }) {
    return _sendMessage(
      enabled: enabled,
      token: token,
      chatId: chatId,
      text: 'DocRadar: тестовое уведомление. Связь с Telegram настроена.',
    );
  }

  Future<bool> _sendMessage({
    required bool enabled,
    required String? token,
    required String? chatId,
    required String text,
  }) async {
    final normalizedToken = token?.trim() ?? '';
    final normalizedChatId = chatId?.trim() ?? '';
    if (!enabled || normalizedToken.isEmpty || normalizedChatId.isEmpty) {
      return false;
    }
    try {
      final response = await _dio.post<dynamic>(
        '$_baseUrl/bot$normalizedToken/sendMessage',
        data: <String, dynamic>{
          'chat_id': normalizedChatId,
          'text': text,
          'disable_web_page_preview': true,
        },
        options: Options(
          contentType: Headers.jsonContentType,
          responseType: ResponseType.plain,
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );
      final status = response.statusCode;
      return status != null && status >= 200 && status < 300;
    } on DioException {
      return false;
    } catch (_) {
      return false;
    }
  }

  static String _formatDate(DateTime date) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(date.day)}.${two(date.month)}.${date.year.toString().padLeft(4, '0')}';
  }
}
