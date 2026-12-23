import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:docradar/core/archive/on_demand/wake_on_lan.dart';
import 'package:docradar/core/security/telegram_notifier.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter({this.handler});

  final Future<ResponseBody> Function(RequestOptions options)? handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final callback = handler;
    if (callback != null) return callback(options);
    return ResponseBody.fromString(
      '{"ok":true}',
      200,
      headers: <String, List<String>>{
        'content-type': <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _SentPacket {
  _SentPacket(this.bytes, this.address, this.port);
  final Uint8List bytes;
  final InternetAddress address;
  final int port;
}

class _FakeDatagramSocket implements RawDatagramSocket {
  bool _broadcastEnabled = false;
  bool closed = false;
  bool throwOnSend = false;
  final List<_SentPacket> sent = [];

  @override
  bool get broadcastEnabled => _broadcastEnabled;

  @override
  set broadcastEnabled(bool value) => _broadcastEnabled = value;

  @override
  int send(List<int> buffer, InternetAddress address, int port) {
    if (throwOnSend) {
      throw const SocketException('send failed');
    }
    final bytes = Uint8List.fromList(buffer);
    sent.add(_SentPacket(bytes, address, port));
    return bytes.length;
  }

  @override
  void close() {
    closed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('TelegramNotifier (E5.1)', () {
    final fixedNow = DateTime(2026, 12, 24);
    final sampleItems = <TelegramAlertItem>[
      const TelegramAlertItem(
        title: 'OCR_SECRET_TOKEN_123/2026',
        category: 'Договор',
        daysLeft: 5,
      ),
      const TelegramAlertItem(
        title: 'Предписание № 45/2026',
        category: 'Предписание',
        daysLeft: -2,
      ),
      const TelegramAlertItem(
        title: 'Акт проверки',
        category: 'Акт',
        daysLeft: 0,
      ),
      const TelegramAlertItem(
        title: 'Без категории',
        category: '',
        daysLeft: null,
      ),
      const TelegramAlertItem(
        title: 'Ещё один',
        category: 'Соглашение',
        daysLeft: 7,
      ),
    ];

    test('sanitizeText strips control chars and caps length', () {
      expect(
        TelegramNotifier.sanitizeText('  Договор\n\t №  5 \u0000 '),
        'Договор № 5',
      );
      final long = TelegramNotifier.sanitizeText('а' * 300);
      expect(long.length, lessThanOrEqualTo(TelegramNotifier.maxTextLength));
      expect(long.endsWith('…'), isTrue);
    });

    test('buildDigestItems exposes only title/category/daysLeft', () {
      final digest = TelegramNotifier.buildDigestItems(sampleItems);
      expect(digest, hasLength(sampleItems.length));
      for (final item in digest) {
        expect(item.keys.toSet(), <String>{'title', 'category', 'daysLeft'});
        expect(item.containsKey('doc_number'), isFalse);
        expect(item.containsKey('ocr_text'), isFalse);
      }
      final encoded = jsonEncode(digest);
      expect(encoded.contains('doc_number'), isFalse);
      expect(encoded.contains('ocr_text'), isFalse);
      expect(digest.last['daysLeft'], 7);
    });

    test('buildMessage is short, depersonalized and counts statuses', () {
      final message = TelegramNotifier.buildMessage(
        digest: true,
        items: sampleItems,
        now: fixedNow,
      );
      expect(
        message,
        contains(
          'DocRadar: сводка на 24.12.2026 · всего 5 · просрочено 1 · скоро 3',
        ),
      );
      expect(message, contains('• Договор · осталось 5 дн.'));
      expect(message, contains('• Предписание · просрочено на 2 дн.'));
      expect(message, contains('• Акт · срок сегодня'));
      expect(message, contains('• Без категории · срок не указан'));
      expect(message, contains('• Соглашение · осталось 7 дн.'));
      // Title is not rendered when category is available.
      expect(message.contains('OCR_SECRET_TOKEN_123/2026'), isFalse);
      expect(message.contains('doc_number'), isFalse);
      expect(message.contains('ocr_text'), isFalse);

      final critical = TelegramNotifier.buildMessage(
        digest: false,
        items: sampleItems.take(1),
        now: fixedNow,
      );
      expect(critical, contains('DocRadar: срочно на 24.12.2026'));
    });

    test('disabled option or empty credentials perform no requests', () async {
      final adapter = _FakeAdapter();
      final notifier = TelegramNotifier(
        dio: Dio()..httpClientAdapter = adapter,
        baseUrl: 'https://telegram.invalid/',
      );
      expect(
        await notifier.sendDigest(
          enabled: false,
          token: 'SECRET_TOKEN',
          chatId: '100',
          items: sampleItems,
          now: fixedNow,
        ),
        isFalse,
      );
      expect(
        await notifier.sendList(
          enabled: false,
          token: 'SECRET_TOKEN',
          chatId: '100',
          items: sampleItems,
        ),
        isFalse,
      );
      expect(
        await notifier.maybeShowCritical(
          enabled: false,
          token: 'SECRET_TOKEN',
          chatId: '100',
          items: sampleItems,
        ),
        isFalse,
      );
      expect(
        await notifier.sendTest(
          enabled: false,
          token: 'SECRET_TOKEN',
          chatId: '100',
        ),
        isFalse,
      );
      expect(
        await notifier.sendTest(enabled: true, token: '', chatId: '100'),
        isFalse,
      );
      expect(
        await notifier.sendTest(enabled: true, token: 'TOKEN', chatId: '  '),
        isFalse,
      );
      expect(adapter.requests, isEmpty);
    });

    test('sendDigest posts sanitized payload to sendMessage', () async {
      final adapter = _FakeAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final notifier = TelegramNotifier(
        dio: dio,
        baseUrl: 'https://telegram.invalid/',
      );
      final ok = await notifier.sendDigest(
        enabled: true,
        token: 'BOT_SECRET_TOKEN',
        chatId: '777',
        items: sampleItems,
        now: fixedNow,
      );
      expect(ok, isTrue);
      expect(adapter.requests, hasLength(1));
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(
        request.uri.toString(),
        'https://telegram.invalid/botBOT_SECRET_TOKEN/sendMessage',
      );
      final data = request.data as Map<String, dynamic>;
      expect(data['chat_id'], '777');
      expect(data['disable_web_page_preview'], isTrue);
      final text = data['text'] as String;
      expect(text, contains('сводка'));
      expect(text, contains('всего 5'));
      expect(text, contains('осталось 5 дн.'));
      expect(text.contains('OCR_SECRET_TOKEN_123/2026'), isFalse);
      final encoded = jsonEncode(data);
      expect(encoded.contains('doc_number'), isFalse);
      expect(encoded.contains('ocr_text'), isFalse);
    });

    test('maybeShowCritical sends only when critical items exist', () async {
      final adapter = _FakeAdapter();
      final notifier = TelegramNotifier(
        dio: Dio()..httpClientAdapter = adapter,
        baseUrl: 'https://telegram.invalid',
      );
      final farItems = <TelegramAlertItem>[
        const TelegramAlertItem(
          title: 'Далёкий срок',
          category: 'Договор',
          daysLeft: 10,
        ),
      ];
      expect(
        await notifier.maybeShowCritical(
          enabled: true,
          token: 'TOKEN',
          chatId: '42',
          items: farItems,
          now: fixedNow,
        ),
        isFalse,
      );
      expect(adapter.requests, isEmpty);

      final ok = await notifier.maybeShowCritical(
        enabled: true,
        token: 'TOKEN',
        chatId: '42',
        items: sampleItems,
        now: fixedNow,
      );
      expect(ok, isTrue);
      expect(adapter.requests, hasLength(1));
      final data = adapter.requests.single.data as Map<String, dynamic>;
      final text = data['text'] as String;
      expect(text, contains('всего 2'));
      expect(text.contains('OCR_SECRET_TOKEN_123/2026'), isFalse);
    });

    test('sendTest sends fixed message and errors return false', () async {
      final adapter = _FakeAdapter();
      final notifier = TelegramNotifier(
        dio: Dio()..httpClientAdapter = adapter,
        baseUrl: 'https://telegram.invalid',
      );
      final ok = await notifier.sendTest(
        enabled: true,
        token: 'TEST_TOKEN',
        chatId: '55',
      );
      expect(ok, isTrue);
      expect(adapter.requests, hasLength(1));
      final data = adapter.requests.single.data as Map<String, dynamic>;
      expect(data['text'], contains('тестовое уведомление'));
      expect(data.containsKey('doc_number'), isFalse);
      expect(data.containsKey('ocr_text'), isFalse);

      final failingAdapter = _FakeAdapter(
        handler: (options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          );
        },
      );
      final failingNotifier = TelegramNotifier(
        dio: Dio()..httpClientAdapter = failingAdapter,
        baseUrl: 'https://telegram.invalid',
      );
      expect(
        await failingNotifier.sendTest(
          enabled: true,
          token: 'SECRET_TOKEN',
          chatId: '55',
        ),
        isFalse,
      );

      final errorStatusAdapter = _FakeAdapter(
        handler: (options) async => ResponseBody.fromString(
          '{"ok":false}',
          500,
          headers: <String, List<String>>{
            'content-type': <String>['application/json'],
          },
        ),
      );
      final errorStatusNotifier = TelegramNotifier(
        dio: Dio()..httpClientAdapter = errorStatusAdapter,
        baseUrl: 'https://telegram.invalid',
      );
      expect(
        await errorStatusNotifier.sendList(
          enabled: true,
          token: 'SECRET_TOKEN',
          chatId: '55',
          items: sampleItems,
        ),
        isFalse,
      );
    });
  });

  group('WakeOnLanService (E5.2)', () {
    test('normalizeMac accepts separators and raw hex', () {
      expect(
        WakeOnLanService.normalizeMac('aa:bb:cc:dd:ee:ff'),
        'AA:BB:CC:DD:EE:FF',
      );
      expect(
        WakeOnLanService.normalizeMac('aa-bb-cc-dd-ee-ff'),
        'AA:BB:CC:DD:EE:FF',
      );
      expect(
        WakeOnLanService.normalizeMac('aabb.ccdd.eeff'),
        'AA:BB:CC:DD:EE:FF',
      );
      expect(
        WakeOnLanService.normalizeMac('AABBCCDDEEFF'),
        'AA:BB:CC:DD:EE:FF',
      );
      expect(() => WakeOnLanService.normalizeMac(''), throwsFormatException);
      expect(
        () => WakeOnLanService.normalizeMac('GG:BB:CC:DD:EE:FF'),
        throwsFormatException,
      );
      expect(
        () => WakeOnLanService.normalizeMac('AA:BB:CC:DD:EE'),
        throwsFormatException,
      );
      expect(
        () => WakeOnLanService.normalizeMac('AA:BB:CC:DD:EE:FF:00'),
        throwsFormatException,
      );
    });

    test('buildMagicPacket produces exact 102-byte structure', () {
      final packet = WakeOnLanService.buildMagicPacket('01:23:45:67:89:AB');
      expect(packet.length, 102);
      for (var i = 0; i < 6; i++) {
        expect(packet[i], 0xFF);
      }
      final macBytes = <int>[0x01, 0x23, 0x45, 0x67, 0x89, 0xAB];
      for (var repeat = 0; repeat < 16; repeat++) {
        final offset = 6 + repeat * 6;
        expect(packet.sublist(offset, offset + 6), macBytes);
      }
      expect(
        () => WakeOnLanService.buildMagicPacket('not-a-mac'),
        throwsFormatException,
      );
    });

    test('send transmits magic packet and closes socket', () async {
      final fake = _FakeDatagramSocket();
      final service = WakeOnLanService();
      var factoryCalls = 0;
      final ok = await service.send(
        'AA-BB-CC-DD-EE-FF',
        broadcastAddress: '192.168.1.255',
        port: 9,
        socketFactory: () async {
          factoryCalls++;
          return fake;
        },
      );
      expect(ok, isTrue);
      expect(factoryCalls, 1);
      expect(fake.broadcastEnabled, isTrue);
      expect(fake.closed, isTrue);
      expect(fake.sent, hasLength(1));
      final sent = fake.sent.single;
      expect(
        sent.bytes,
        WakeOnLanService.buildMagicPacket('AA:BB:CC:DD:EE:FF'),
      );
      expect(sent.address.address, '192.168.1.255');
      expect(sent.port, 9);
    });

    test('send returns false and closes socket on failure', () async {
      final service = WakeOnLanService();
      expect(
        await service.send(
          'AA:BB:CC:DD:EE:FF',
          socketFactory: () async => throw const SocketException('bind fail'),
        ),
        isFalse,
      );

      final fake = _FakeDatagramSocket()..throwOnSend = true;
      expect(
        await service.send(
          'AA:BB:CC:DD:EE:FF',
          socketFactory: () async => fake,
        ),
        isFalse,
      );
      expect(fake.closed, isTrue);

      await expectLater(
        service.send('invalid-mac', socketFactory: () async => fake),
        throwsFormatException,
      );
    });
  });
}
