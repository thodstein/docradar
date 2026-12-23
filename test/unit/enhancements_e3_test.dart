import 'dart:convert';
import 'dart:typed_data';

import 'package:docradar/core/documents/cover_letter_generator.dart';
import 'package:docradar/core/documents/requisites_formatter.dart';
import 'package:docradar/core/import/eml_parser.dart';
import 'package:flutter_test/flutter_test.dart';

String _b64Wrapped(List<int> bytes, {int width = 76}) {
  final encoded = base64Encode(bytes);
  final out = StringBuffer();
  for (var i = 0; i < encoded.length; i += width) {
    if (i > 0) out.write('\r\n');
    final end = i + width > encoded.length ? encoded.length : i + width;
    out.write(encoded.substring(i, end));
  }
  return out.toString();
}

String _b64Text(String text) => base64Encode(utf8.encode(text));

String _percentEncodeUtf8(String text) => utf8
    .encode(text)
    .map((b) => '%${b.toRadixString(16).padLeft(2, '0').toUpperCase()}')
    .join();

String _qpEncoded(String text, {bool softBreak = false}) {
  final tokens = <String>[];
  for (final b in utf8.encode(text)) {
    final isAlphaNum =
        (b >= 0x30 && b <= 0x39) ||
        (b >= 0x41 && b <= 0x5A) ||
        (b >= 0x61 && b <= 0x7A);
    if (isAlphaNum) {
      tokens.add(String.fromCharCode(b));
    } else {
      tokens.add('=${b.toRadixString(16).padLeft(2, '0').toUpperCase()}');
    }
  }
  if (softBreak && tokens.length > 8) {
    final mid = tokens.length ~/ 2;
    return '${tokens.sublist(0, mid).join()}=\r\n${tokens.sublist(mid).join()}';
  }
  return tokens.join();
}

int _cp1251Code(int code) {
  if (code < 0x80) return code;
  if (code >= 0x0410 && code <= 0x042F) return 0xC0 + code - 0x0410;
  if (code >= 0x0430 && code <= 0x044F) return 0xE0 + code - 0x0430;
  if (code == 0x0401) return 0xA8;
  if (code == 0x0451) return 0xB8;
  if (code == 0x2116) return 0xB9;
  return 0x3F;
}

List<int> _cp1251Bytes(String text) =>
    text.codeUnits.map(_cp1251Code).toList(growable: false);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('E3', () {
    group('EmlParser', () {
      test('parses UTF-8 encoded-word headers, QP body and two PDF attachments', () {
        final pdf1 = Uint8List.fromList(<int>[
          ...utf8.encode('%PDF-1.4\n'),
          ...List<int>.generate(190, (i) => (i * 37 + 11) & 0xFF),
        ]);
        final pdf2 = Uint8List.fromList(<int>[
          ...utf8.encode('%PDF-1.7\n'),
          ...List<int>.generate(240, (i) => (i * 13 + 5) & 0xFF),
        ]);
        final bodyText = 'Здравствуйте! Прилагаю документы.';
        final subjectText = 'Предписание № 45/2026 — проверка';
        final fromText = 'Иван Петров <ivan@example.ru>';
        final toText = 'Мария Смирнова <maria@example.ru>';
        final name1 = 'Акт проверки.pdf';
        final name2 = 'Приложение 2.pdf';

        final eml = <String>[
          'From: =?UTF-8?B?${_b64Text(fromText)}?=',
          'To: =?UTF-8?B?${_b64Text(toText)}?=',
          'Subject: =?UTF-8?B?${_b64Text(subjectText)}?=',
          'Date: Tue, 12 Mar 2026 10:30:00 +0300',
          'Message-ID: <msg-1@example.ru>',
          'MIME-Version: 1.0',
          'Content-Type: multipart/mixed; boundary="MIXED-BOUNDARY"',
          '',
          '--MIXED-BOUNDARY',
          'Content-Type: text/plain; charset=UTF-8',
          'Content-Transfer-Encoding: quoted-printable',
          '',
          _qpEncoded(bodyText, softBreak: true),
          '--MIXED-BOUNDARY',
          'Content-Type: application/pdf; name="=?UTF-8?B?${_b64Text(name1)}?="',
          'Content-Disposition: attachment; filename="=?UTF-8?B?${_b64Text(name1)}?="',
          'Content-Transfer-Encoding: base64',
          '',
          _b64Wrapped(pdf1),
          '--MIXED-BOUNDARY',
          'Content-Type: application/pdf; name*=UTF-8\'\'${_percentEncodeUtf8(name2)}',
          'Content-Disposition: attachment; filename*=UTF-8\'\'${_percentEncodeUtf8(name2)}',
          'Content-Transfer-Encoding: base64',
          '',
          _b64Wrapped(pdf2),
          '--MIXED-BOUNDARY--',
          '',
        ].join('\r\n');

        final msg = EmlParser.parse(Uint8List.fromList(utf8.encode(eml)));

        expect(msg.subject, subjectText);
        expect(msg.from, fromText);
        expect(msg.to, toText);
        expect(msg.date?.toUtc(), DateTime.utc(2026, 3, 12, 7, 30));
        expect(msg.textBody, bodyText);
        expect(msg.htmlBody, isEmpty);
        expect(msg.headers['message-id'], '<msg-1@example.ru>');
        expect(msg.headers.containsKey('content-type'), isTrue);
        expect(msg.headers.keys.every((k) => k == k.toLowerCase()), isTrue);

        expect(msg.attachments, hasLength(2));
        expect(msg.attachments[0].filename, name1);
        expect(msg.attachments[1].filename, name2);
        for (final attachment in msg.attachments) {
          expect(attachment.mimeType, 'application/pdf');
          expect(attachment.isSignature, isFalse);
        }
        expect(msg.attachments[0].bytes, pdf1);
        expect(msg.attachments[1].bytes, pdf2);

        final fields = EmlParser.toDocumentFields(msg);
        expect(fields['title'], subjectText);
        expect(fields['issuer'], fromText);
        expect(fields['issueDate'], msg.date);
        expect(fields['notes'], bodyText);
      });

      test('decodes Windows-1251 encoded-word header and base64 body', () {
        const subject = 'Тема письма по-русски';
        const from = 'Иван Петров <ivan@example.ru>';
        const to = 'Мария Смирнова <maria@example.ru>';
        const body = 'Тело письма в кодировке Windows-1251.';
        final subjectWord =
            '=?windows-1251?B?${base64Encode(_cp1251Bytes(subject))}?=';
        final raw = <int>[
          ...latin1.encode('From: '),
          ..._cp1251Bytes(from),
          ...latin1.encode('\r\n'),
          ...latin1.encode('To: '),
          ..._cp1251Bytes(to),
          ...latin1.encode('\r\n'),
          ...latin1.encode('Subject: $subjectWord\r\n'),
          ...latin1.encode('Date: 12 Mar 2026 08:00:00 GMT\r\n'),
          ...latin1.encode(
            'Content-Type: text/plain; charset=windows-1251\r\n',
          ),
          ...latin1.encode('Content-Transfer-Encoding: base64\r\n\r\n'),
          ...latin1.encode(_b64Wrapped(_cp1251Bytes(body))),
          ...latin1.encode('\r\n'),
        ];

        final msg = EmlParser.parse(Uint8List.fromList(raw));

        expect(msg.subject, subject);
        expect(msg.from, from);
        expect(msg.to, to);
        expect(msg.date?.toUtc(), DateTime.utc(2026, 3, 12, 8, 0));
        expect(msg.textBody, body);
        expect(msg.attachments, isEmpty);
      });

      test('decodes Windows-1251 8bit header and body', () {
        const subject = 'Письмо из Windows-1251';
        const body = 'Восьмибитное тело письма.';
        final raw = <int>[
          ...latin1.encode('From: '),
          ..._cp1251Bytes('Отдел кадров <hr@example.ru>'),
          ...latin1.encode('\r\nSubject: '),
          ..._cp1251Bytes(subject),
          ...latin1.encode(
            '\r\nContent-Type: text/plain; charset=windows-1251\r\n',
          ),
          ...latin1.encode('Content-Transfer-Encoding: 8bit\r\n\r\n'),
          ..._cp1251Bytes(body),
        ];

        final msg = EmlParser.parse(Uint8List.fromList(raw));

        expect(msg.subject, subject);
        expect(msg.from, 'Отдел кадров <hr@example.ru>');
        expect(msg.textBody, body);
      });

      test(
        'parses multipart/alternative text+html and marks .sig attachment',
        () {
          final sigBytes = Uint8List.fromList(<int>[
            ...utf8.encode('PKCS7-SIGNATURE:'),
            ...List<int>.generate(64, (i) => (i * 19 + 3) & 0xFF),
          ]);
          final textBody = 'Текстовая версия письма';
          final htmlBody = '<html><body><p>HTML версия</p></body></html>';
          final eml = <String>[
            'From: sender@example.ru',
            'To: receiver@example.ru',
            'Subject: =?UTF-8?B?${_b64Text('Письмо с подписью')}?=',
            'Date: 12 Mar 2026 10:30:00 +0300',
            'Content-Type: multipart/mixed; boundary="MIX"',
            '',
            '--MIX',
            'Content-Type: multipart/alternative; boundary="ALT"',
            '',
            '--ALT',
            'Content-Type: text/plain; charset=UTF-8',
            'Content-Transfer-Encoding: base64',
            '',
            _b64Wrapped(utf8.encode(textBody)),
            '--ALT',
            'Content-Type: text/html; charset=UTF-8',
            'Content-Transfer-Encoding: quoted-printable',
            '',
            _qpEncoded(htmlBody),
            '--ALT--',
            '--MIX',
            'Content-Type: application/pkcs7-signature; name="signature.sig"',
            'Content-Disposition: attachment; filename="signature.sig"',
            'Content-Transfer-Encoding: base64',
            '',
            _b64Wrapped(sigBytes),
            '--MIX--',
            '',
          ].join('\r\n');

          final msg = EmlParser.parseString(eml);

          expect(msg.textBody, textBody);
          expect(msg.htmlBody, htmlBody);
          expect(msg.attachments, hasLength(1));
          expect(msg.attachments.single.filename, 'signature.sig');
          expect(
            msg.attachments.single.mimeType,
            'application/pkcs7-signature',
          );
          expect(msg.attachments.single.isSignature, isTrue);
          expect(msg.attachments.single.bytes, sigBytes);
        },
      );

      test('detects signatures by extension and PGP MIME type', () {
        final eml = <String>[
          'From: sender@example.ru',
          'Subject: signatures',
          'Content-Type: multipart/mixed; boundary="B"',
          '',
          '--B',
          'Content-Type: application/octet-stream; name="scan.pdf.sig"',
          'Content-Disposition: attachment; filename="scan.pdf.sig"',
          'Content-Transfer-Encoding: base64',
          '',
          base64Encode(utf8.encode('SIGDATA')),
          '--B',
          'Content-Type: application/pgp-signature',
          'Content-Transfer-Encoding: base64',
          '',
          base64Encode(utf8.encode('PGPSIG')),
          '--B--',
          '',
        ].join('\r\n');

        final msg = EmlParser.parseString(eml);

        expect(msg.attachments, hasLength(2));
        expect(msg.attachments[0].filename, 'scan.pdf.sig');
        expect(msg.attachments[0].isSignature, isTrue);
        expect(msg.attachments[0].bytes, utf8.encode('SIGDATA'));
        expect(msg.attachments[1].mimeType, 'application/pgp-signature');
        expect(msg.attachments[1].filename, isNotEmpty);
        expect(msg.attachments[1].isSignature, isTrue);
        expect(msg.attachments[1].bytes, utf8.encode('PGPSIG'));
      });

      test('parses RFC 5322 dates with offsets, GMT and without weekday', () {
        DateTime? parseDate(String header) =>
            EmlParser.parseString('From: a@b.c\r\nDate: $header\r\n\r\nBody')
                .date;

        expect(
          parseDate('Tue, 12 Mar 2026 10:30:00 +0300')?.toUtc(),
          DateTime.utc(2026, 3, 12, 7, 30),
        );
        expect(
          parseDate('12 Mar 2026 10:30:00 GMT')?.toUtc(),
          DateTime.utc(2026, 3, 12, 10, 30),
        );
        expect(
          parseDate('Thu, 12 Mar 2026 10:30:00 -0500')?.toUtc(),
          DateTime.utc(2026, 3, 12, 15, 30),
        );
        expect(parseDate('not a date'), isNull);
      });

      test('is resilient to malformed MIME and missing closing boundary', () {
        const eml =
            'From: a@b.c\r\n'
            'Subject: Broken\r\n'
            'Content-Type: multipart/mixed; boundary="X"\r\n'
            '\r\n'
            '--X\r\n'
            'Content-Type: text/plain; charset=utf-8\r\n'
            '\r\n'
            'Hello from broken MIME\r\n'
            '--X\r\n'
            'Content-Type: application/pdf; name="a.pdf"\r\n'
            'Content-Transfer-Encoding: base64\r\n'
            '\r\n'
            'JVBERi0xLjQ=';
        final msg = EmlParser.parseString(eml);

        expect(msg.subject, 'Broken');
        expect(msg.textBody, contains('Hello from broken MIME'));
        expect(msg.attachments, hasLength(1));
        expect(msg.attachments.single.filename, 'a.pdf');
        expect(
          latin1.decode(msg.attachments.single.bytes),
          startsWith('%PDF-1.4'),
        );
      });

      test('toDocumentFields falls back to default title without subject', () {
        final msg = EmlParser.parseString('From: a@b.c\r\n\r\nBody');
        final fields = EmlParser.toDocumentFields(msg);
        expect(fields['title'], 'Письмо без темы');
        expect(fields['issuer'], 'a@b.c');
        expect(fields['issueDate'], isNull);
        expect(fields['notes'], 'Body');
      });
    });

    group('RequisitesFormatter', () {
      test('formats prescription requisites exactly as expected', () {
        final text = RequisitesFormatter.format(
          docType: 'prescription',
          title: 'Предписание об устранении нарушений',
          docNumber: '45/2026',
          issueDate: DateTime(2026, 3, 12),
          issuer: 'МЧС России',
          dueDate: DateTime(2026, 6, 12),
        );
        expect(
          text,
          'Предписание № 45/2026 от 12.03.2026, выд. МЧС России, '
          'срок до 12.06.2026',
        );
      });

      test('formats contract and skips empty parts', () {
        expect(
          RequisitesFormatter.format(
            docType: 'contract',
            title: 'Договор аренды',
            docNumber: '12-А',
            issueDate: DateTime(2026, 2, 1),
          ),
          'Договор № 12-А от 01.02.2026',
        );
        expect(
          RequisitesFormatter.format(docType: 'prescription'),
          'Предписание',
        );
        expect(
          RequisitesFormatter.format(
            docType: 'standard',
            title: 'Загранпаспорт',
          ),
          'Загранпаспорт',
        );
        expect(
          RequisitesFormatter.format(
            docType: 'prescription',
            docNumber: '7',
            issuer: 'ГИТ',
          ),
          'Предписание № 7, выд. ГИТ',
        );
        expect(
          RequisitesFormatter.format(
            docType: 'contract',
            issueDate: DateTime(2026, 12, 31),
          ),
          'Договор от 31.12.2026',
        );
        expect(RequisitesFormatter.format(docType: '', title: ''), isNotEmpty);
      });
    });

    group('CoverLetterGenerator', () {
      test('substitutes every placeholder and numbers both lists', () {
        const keys = [
          'number',
          'date',
          'issuer',
          'title',
          'owner',
          'due_date',
          'today',
          'executed_items',
          'attachments',
          'addressee',
        ];
        for (final key in keys) {
          expect(
            CoverLetterGenerator.defaultTemplate,
            contains('{$key}'),
            reason: 'default template must contain {$key}',
          );
        }

        final ctx = CoverLetterContext(
          docTitle: 'Предписание № 45/2026',
          docType: 'prescription',
          docNumber: '45/2026',
          issueDate: DateTime(2026, 3, 12),
          issuer: 'МЧС России',
          ownerName: 'ООО «Ромашка»',
          dueDate: DateTime(2026, 6, 12),
          executedItems: const ['Провести инструктаж', 'Устранить замечания'],
          attachments: const ['Акт проверки.pdf', 'Фотофиксация.jpg'],
          today: DateTime(2026, 4, 1),
          addressee: 'Главному государственному инспектору',
        );

        final text = CoverLetterGenerator.render(
          CoverLetterGenerator.defaultTemplate,
          ctx,
        );

        expect(text, isNot(contains('{')));
        expect(text, isNot(contains('}')));
        expect(text, contains('45/2026'));
        expect(text, contains('12.03.2026'));
        expect(text, contains('МЧС России'));
        expect(text, contains('Предписание № 45/2026'));
        expect(text, contains('ООО «Ромашка»'));
        expect(text, contains('12.06.2026'));
        expect(text, contains('01.04.2026'));
        expect(text, contains('Главному государственному инспектору'));
        expect(text, contains('1. Провести инструктаж'));
        expect(text, contains('2. Устранить замечания'));
        expect(text, contains('1. Акт проверки.pdf'));
        expect(text, contains('2. Фотофиксация.jpg'));
      });

      test('renders empty lists as dashes and leaves no placeholders', () {
        const ctx = CoverLetterContext(
          docTitle: 'Входящее письмо',
          docType: 'correspondence',
        );
        final text = CoverLetterGenerator.render(
          'Пункты: {executed_items}\nПриложения: {attachments}\n'
          '№ {number}; {date}; {due_date}; {addressee}',
          ctx,
        );
        expect(text, contains('Пункты: —'));
        expect(text, contains('Приложения: —'));
        expect(text, isNot(contains('{')));
        expect(text, isNot(contains('}')));
      });

      test('builds a non-empty Cyrillic PDF starting with %PDF', () async {
        final ctx = CoverLetterContext(
          docTitle: 'Предписание № 45/2026',
          docNumber: '45/2026',
          issueDate: DateTime(2026, 3, 12),
          issuer: 'МЧС России',
          ownerName: 'ООО «Ромашка»',
          dueDate: DateTime(2026, 6, 12),
          executedItems: const ['Провести инструктаж'],
          attachments: const ['Акт проверки.pdf'],
          today: DateTime(2026, 4, 1),
          addressee: 'Инспектору',
        );
        final text = CoverLetterGenerator.render(
          CoverLetterGenerator.defaultTemplate,
          ctx,
        );
        final bytes = await CoverLetterGenerator.buildPdf(text);

        expect(bytes, isNotEmpty);
        expect(bytes.length, greaterThan(800));
        expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
      });
    });
  });
}
