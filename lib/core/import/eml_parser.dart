import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A single attachment extracted from an RFC 5322 / MIME message.
class EmlAttachment {
  const EmlAttachment({
    required this.filename,
    required this.mimeType,
    required this.bytes,
    required this.isSignature,
  });

  final String filename;
  final String mimeType;
  final Uint8List bytes;
  final bool isSignature;
}

/// A parsed e-mail message ready for local archive import.
class EmlMessage {
  const EmlMessage({
    required this.subject,
    required this.from,
    required this.to,
    required this.date,
    required this.textBody,
    required this.htmlBody,
    required this.attachments,
    required this.headers,
  });

  final String subject;
  final String from;
  final String? to;
  final DateTime? date;
  final String textBody;
  final String htmlBody;
  final List<EmlAttachment> attachments;
  final Map<String, String> headers;
}

/// Lightweight RFC 5322 / MIME parser implemented in pure Dart.
///
/// Supports folded headers, RFC 2047 encoded-words (UTF-8 and Windows-1251),
/// base64 / quoted-printable transfer encodings, recursive multipart entities
/// and RFC 2231 filenames. It never throws on malformed MIME input.
class EmlParser {
  EmlParser._();

  static EmlMessage parse(Uint8List raw) {
    final result = _EntityResult();
    final rootHeaders = <String, String>{};
    _parseEntity(raw, 0, result, rootHeaders);

    final rawTo = rootHeaders['to']?.trim();
    return EmlMessage(
      subject: (rootHeaders['subject'] ?? '').trim(),
      from: (rootHeaders['from'] ?? '').trim(),
      to: rawTo == null || rawTo.isEmpty ? null : rawTo,
      date: _parseRfc5322Date(rootHeaders['date'] ?? ''),
      textBody: _joinBodyParts(result.textParts),
      htmlBody: _joinBodyParts(result.htmlParts),
      attachments: List<EmlAttachment>.unmodifiable(result.attachments),
      headers: Map<String, String>.unmodifiable(rootHeaders),
    );
  }

  static EmlMessage parseString(String source) =>
      parse(Uint8List.fromList(utf8.encode(source)));

  static Future<EmlMessage> parseFile(File file) async =>
      parse(await file.readAsBytes());

  /// Maps a parsed message to the document card fields used by the archive.
  static Map<String, dynamic> toDocumentFields(EmlMessage msg) {
    final subject = msg.subject.trim();
    final body = msg.textBody.trim().isNotEmpty
        ? msg.textBody
        : _htmlToText(msg.htmlBody);
    return <String, dynamic>{
      'title': subject.isEmpty ? 'Письмо без темы' : subject,
      'issuer': msg.from.trim(),
      'issueDate': msg.date,
      'notes': body,
    };
  }

  /// Minimal HTML-to-text fallback for HTML-only messages.
  static String _htmlToText(String html) {
    if (html.trim().isEmpty) return '';
    var text = html
        .replaceAll(
          RegExp(
            r'<(script|style)[^>]*>.*?</\1>',
            caseSensitive: false,
            dotAll: true,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(
          RegExp(r'</(p|div|li|tr|h[1-6])>', caseSensitive: false),
          '\n',
        )
        .replaceAll(RegExp(r'<[^>]+>'), ' ');
    const entities = {
      '&nbsp;': ' ',
      '&amp;': '&',
      '&lt;': '<',
      '&gt;': '>',
      '&quot;': '"',
      '&#39;': "'",
      '&apos;': "'",
    };
    entities.forEach((k, v) => text = text.replaceAll(k, v));
    text = text.replaceAllMapped(RegExp(r'&#(x?[0-9a-fA-F]+);'), (m) {
      final raw = m.group(1)!;
      final code = raw.toLowerCase().startsWith('x')
          ? int.tryParse(raw.substring(1), radix: 16)
          : int.tryParse(raw);
      return code == null ? '' : String.fromCharCode(code);
    });
    return text
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
        .where((line) => line.isNotEmpty)
        .join('\n')
        .trim();
  }

  // ---------------------------------------------------------------------------
  // MIME tree
  // ---------------------------------------------------------------------------

  static void _parseEntity(
    Uint8List bytes,
    int depth,
    _EntityResult out,
    Map<String, String>? rootHeaders,
  ) {
    if (depth > 32 || bytes.isEmpty) return;
    final split = _splitHeaderBody(bytes);
    final rawHeaders = _parseRawHeaders(split.headers);
    if (rootHeaders != null) {
      for (final entry in rawHeaders.entries) {
        rootHeaders[entry.key] = _decodeHeaderBytes(entry.value);
      }
    }

    final ctPresent =
        rawHeaders.containsKey('content-type') &&
        rawHeaders['content-type']!.isNotEmpty;
    final ctRaw = rawHeaders['content-type'] == null
        ? null
        : latin1.decode(rawHeaders['content-type']!);
    final contentType = _parseContentType(ctRaw);
    final body = split.body;

    if (contentType.primary.startsWith('multipart/')) {
      final boundary = _getPlainParam(contentType.params, 'boundary');
      if (boundary != null && boundary.isNotEmpty) {
        final parts = _splitMultipart(body, boundary);
        if (parts.isNotEmpty) {
          for (final part in parts) {
            if (part.isEmpty) continue;
            _parseEntity(part, depth + 1, out, null);
          }
          return;
        }
      }
      // Malformed multipart without a usable boundary: keep the text readable.
      if (body.isNotEmpty) {
        final decoded = _decodeTransferEncoding(
          body,
          _contentTransferEncoding(rawHeaders),
        );
        final charset = _getCharset(contentType.params);
        final text = _normalizeText(_decodeBytes(decoded, charset));
        if (text.isNotEmpty) out.textParts.add(text);
      }
      return;
    }

    final dispositionRaw = rawHeaders['content-disposition'] == null
        ? null
        : latin1.decode(rawHeaders['content-disposition']!);
    final disposition = _parseHeaderValue(dispositionRaw);
    final dispositionType = disposition.primary.trim().toLowerCase();

    String? filename = _decodeParam(disposition.params, 'filename');
    if (filename == null || filename.trim().isEmpty) {
      filename = _decodeParam(contentType.params, 'name');
    }
    filename = filename?.trim();

    final mediaType = contentType.primary;
    final isPlain = mediaType == 'text/plain';
    final isHtml = mediaType == 'text/html';
    final hasFilename = filename != null && filename.isNotEmpty;
    final isAttachment =
        dispositionType == 'attachment' || hasFilename || !(isPlain || isHtml);

    final decodedBytes = _decodeTransferEncoding(
      body,
      _contentTransferEncoding(rawHeaders),
    );

    if (isAttachment) {
      var effectiveMime = mediaType;
      if (!ctPresent) effectiveMime = 'application/octet-stream';
      var effectiveName = filename ?? '';
      if (effectiveName.isEmpty) {
        effectiveName = _fallbackFilename(
          effectiveMime,
          out.attachments.length,
        );
      }
      effectiveName = _sanitizeFilename(effectiveName);
      final lowerName = effectiveName.toLowerCase();
      final lowerMime = effectiveMime.toLowerCase();
      final isSignature =
          lowerName.endsWith('.sig') ||
          lowerName.endsWith('.p7s') ||
          lowerMime == 'application/pkcs7-signature' ||
          lowerMime == 'application/x-pkcs7-signature' ||
          lowerMime == 'application/pgp-signature' ||
          lowerMime == 'application/x-pgp-signature';
      out.attachments.add(
        EmlAttachment(
          filename: effectiveName,
          mimeType: effectiveMime,
          bytes: decodedBytes,
          isSignature: isSignature,
        ),
      );
      return;
    }

    final charset = _getCharset(contentType.params);
    final text = _normalizeText(_decodeBytes(decodedBytes, charset));
    if (isHtml) {
      out.htmlParts.add(text);
    } else if (isPlain) {
      out.textParts.add(text);
    }
  }

  static String _joinBodyParts(List<String> parts) {
    final nonEmpty = parts.where((p) => p.isNotEmpty).toList();
    if (nonEmpty.isEmpty) return '';
    return _normalizeText(nonEmpty.join('\n'));
  }

  static String _normalizeText(String value) =>
      value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  static List<Uint8List> _splitMultipart(Uint8List body, String boundary) {
    final boundaryBytes = Uint8List.fromList(
      boundary.codeUnits.map((c) => c & 0xFF).toList(growable: false),
    );
    final parts = <Uint8List>[];
    int? partStart;
    var pos = 0;
    while (pos < body.length) {
      final lineStart = pos;
      var i = pos;
      while (i < body.length && body[i] != 0x0A && body[i] != 0x0D) {
        i++;
      }
      final lineEnd = i;
      var next = i;
      if (i < body.length) {
        if (body[i] == 0x0D && i + 1 < body.length && body[i + 1] == 0x0A) {
          next = i + 2;
        } else {
          next = i + 1;
        }
      }

      final kind = _matchBoundaryLine(body, lineStart, lineEnd, boundaryBytes);
      if (kind >= 0) {
        if (partStart != null) {
          var partEnd = lineStart;
          if (partEnd > partStart) {
            if (partEnd >= 2 &&
                body[partEnd - 2] == 0x0D &&
                body[partEnd - 1] == 0x0A) {
              partEnd -= 2;
            } else if (body[partEnd - 1] == 0x0A || body[partEnd - 1] == 0x0D) {
              partEnd -= 1;
            }
          }
          if (partEnd > partStart) {
            parts.add(Uint8List.fromList(body.sublist(partStart, partEnd)));
          }
        }
        if (kind == 1) {
          partStart = null;
          break;
        }
        partStart = next;
      }
      pos = next;
    }
    // Tolerate a missing closing boundary.
    if (partStart != null && partStart < body.length) {
      parts.add(Uint8List.fromList(body.sublist(partStart)));
    }
    return parts;
  }

  /// Returns 1 for a closing boundary, 0 for a separator and -1 otherwise.
  static int _matchBoundaryLine(
    Uint8List data,
    int start,
    int end,
    Uint8List boundary,
  ) {
    final prefixLength = 2 + boundary.length;
    if (end - start < prefixLength) return -1;
    if (data[start] != 0x2D || data[start + 1] != 0x2D) return -1;
    for (var i = 0; i < boundary.length; i++) {
      if (data[start + 2 + i] != boundary[i]) return -1;
    }
    var p = start + prefixLength;
    var closing = false;
    if (p + 1 < end && data[p] == 0x2D && data[p + 1] == 0x2D) {
      closing = true;
      p += 2;
    }
    while (p < end) {
      if (data[p] != 0x20 && data[p] != 0x09) return -1;
      p++;
    }
    return closing ? 1 : 0;
  }

  // ---------------------------------------------------------------------------
  // Header parsing
  // ---------------------------------------------------------------------------

  static _HeaderBodySplit _splitHeaderBody(Uint8List data) {
    var pos = 0;
    while (pos < data.length) {
      var i = pos;
      while (i < data.length && data[i] != 0x0A && data[i] != 0x0D) {
        i++;
      }
      final contentEnd = i;
      var next = i;
      if (i < data.length) {
        if (data[i] == 0x0D && i + 1 < data.length && data[i + 1] == 0x0A) {
          next = i + 2;
        } else {
          next = i + 1;
        }
      }
      if (_isBlankLine(data, pos, contentEnd)) {
        return _HeaderBodySplit(
          headers: Uint8List.fromList(data.sublist(0, pos)),
          body: Uint8List.fromList(data.sublist(next)),
        );
      }
      if (i == data.length) break;
      pos = next;
    }
    if (_looksLikeHeaderBlock(data)) {
      return _HeaderBodySplit(
        headers: Uint8List.fromList(data),
        body: Uint8List(0),
      );
    }
    return _HeaderBodySplit(
      headers: Uint8List(0),
      body: Uint8List.fromList(data),
    );
  }

  static bool _isBlankLine(Uint8List data, int start, int end) {
    for (var i = start; i < end; i++) {
      if (data[i] != 0x20 && data[i] != 0x09) return false;
    }
    return true;
  }

  static bool _looksLikeHeaderBlock(Uint8List data) {
    for (var i = 0; i < data.length; i++) {
      final b = data[i];
      if (b == 0x0A || b == 0x0D) return false;
      if (b == 0x3A) return i > 0;
      if (b < 33 || b > 126) return false;
    }
    return false;
  }

  static List<Uint8List> _splitPhysicalLines(Uint8List data) {
    final lines = <Uint8List>[];
    if (data.isEmpty) return lines;
    var start = 0;
    var i = 0;
    while (i < data.length) {
      final b = data[i];
      if (b == 0x0A) {
        var end = i;
        if (end > start && data[end - 1] == 0x0D) end--;
        lines.add(Uint8List.fromList(data.sublist(start, end)));
        i++;
        start = i;
      } else if (b == 0x0D) {
        if (i + 1 < data.length && data[i + 1] == 0x0A) {
          lines.add(Uint8List.fromList(data.sublist(start, i)));
          i += 2;
          start = i;
        } else {
          lines.add(Uint8List.fromList(data.sublist(start, i)));
          i++;
          start = i;
        }
      } else {
        i++;
      }
    }
    if (start < data.length) {
      lines.add(Uint8List.fromList(data.sublist(start)));
    }
    return lines;
  }

  static Map<String, Uint8List> _parseRawHeaders(Uint8List block) {
    final result = <String, Uint8List>{};
    if (block.isEmpty) return result;
    final physical = _splitPhysicalLines(block);
    var current = <int>[];
    var hasCurrent = false;

    void flush() {
      if (!hasCurrent) return;
      final bytes = Uint8List.fromList(current);
      current = <int>[];
      hasCurrent = false;
      final colon = bytes.indexOf(0x3A);
      if (colon <= 0) return;
      final rawName = latin1
          .decode(bytes.sublist(0, colon))
          .trim()
          .toLowerCase();
      if (rawName.isEmpty) return;
      var start = colon + 1;
      var end = bytes.length;
      while (start < end && _isHeaderWhitespace(bytes[start])) {
        start++;
      }
      while (end > start && _isHeaderWhitespace(bytes[end - 1])) {
        end--;
      }
      final value = Uint8List.fromList(bytes.sublist(start, end));
      if (!result.containsKey(rawName)) {
        result[rawName] = value;
      }
    }

    for (final line in physical) {
      final continuation =
          line.isNotEmpty && (line[0] == 0x20 || line[0] == 0x09);
      if (continuation && hasCurrent) {
        current.addAll(line);
      } else {
        flush();
        current = line.toList();
        hasCurrent = true;
      }
    }
    flush();
    return result;
  }

  static bool _isHeaderWhitespace(int b) =>
      b == 0x20 || b == 0x09 || b == 0x0D || b == 0x0A;

  static String _contentTransferEncoding(Map<String, Uint8List> headers) {
    final raw = headers['content-transfer-encoding'];
    if (raw == null || raw.isEmpty) return '';
    final value = _stripRfcComments(latin1.decode(raw)).trim().toLowerCase();
    if (value.isEmpty) return '';
    return value.split(RegExp(r'[;\s]')).first.trim();
  }

  static _HeaderValue _parseContentType(String? raw) {
    final parsed = _parseHeaderValue(raw);
    var primary = parsed.primary.trim().toLowerCase();
    primary = primary.replaceAll(RegExp(r'\s+'), '');
    if (primary.isEmpty || !primary.contains('/')) {
      primary = 'text/plain';
    }
    return _HeaderValue(primary, parsed.params);
  }

  static _HeaderValue _parseHeaderValue(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const _HeaderValue('', <String, String>{});
    }
    final cleaned = _stripRfcComments(raw);
    final segments = <String>[];
    final buffer = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < cleaned.length; i++) {
      final c = cleaned.codeUnitAt(i);
      if (inQuotes && c == 0x5C && i + 1 < cleaned.length) {
        buffer
          ..writeCharCode(c)
          ..writeCharCode(cleaned.codeUnitAt(i + 1));
        i++;
        continue;
      }
      if (c == 0x22) {
        inQuotes = !inQuotes;
        buffer.writeCharCode(c);
        continue;
      }
      if (c == 0x3B && !inQuotes) {
        segments.add(buffer.toString());
        buffer.clear();
        continue;
      }
      buffer.writeCharCode(c);
    }
    segments.add(buffer.toString());

    final primary = segments.isEmpty ? '' : segments.first.trim().toLowerCase();
    final params = <String, String>{};
    for (var s = 1; s < segments.length; s++) {
      final segment = segments[s].trim();
      if (segment.isEmpty) continue;
      final eq = segment.indexOf('=');
      if (eq <= 0) continue;
      final key = segment.substring(0, eq).trim().toLowerCase();
      if (key.isEmpty) continue;
      var value = segment.substring(eq + 1).trim();
      if (value.startsWith('"')) {
        value = _unquote(value);
      }
      params[key] = value;
    }
    return _HeaderValue(primary, params);
  }

  static String _unquote(String quoted) {
    final out = StringBuffer();
    var i = 1;
    while (i < quoted.length) {
      final c = quoted.codeUnitAt(i);
      if (c == 0x5C && i + 1 < quoted.length) {
        out.writeCharCode(quoted.codeUnitAt(i + 1));
        i += 2;
        continue;
      }
      if (c == 0x22) break;
      out.writeCharCode(c);
      i++;
    }
    return out.toString();
  }

  static String _stripRfcComments(String input) {
    final out = StringBuffer();
    var commentDepth = 0;
    var inQuotes = false;
    var i = 0;
    while (i < input.length) {
      final c = input.codeUnitAt(i);
      if (commentDepth > 0) {
        if (c == 0x5C && i + 1 < input.length) {
          i += 2;
          continue;
        }
        if (c == 0x28) {
          commentDepth++;
        } else if (c == 0x29) {
          commentDepth--;
        }
        i++;
        continue;
      }
      if (c == 0x22) {
        inQuotes = !inQuotes;
        out.writeCharCode(c);
        i++;
        continue;
      }
      if (!inQuotes && c == 0x28) {
        commentDepth = 1;
        i++;
        continue;
      }
      if (!inQuotes && c == 0x5C && i + 1 < input.length) {
        out
          ..writeCharCode(c)
          ..writeCharCode(input.codeUnitAt(i + 1));
        i += 2;
        continue;
      }
      out.writeCharCode(c);
      i++;
    }
    return out.toString();
  }

  static String? _getPlainParam(Map<String, String> params, String name) {
    final value = params[name];
    if (value == null) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String? _getCharset(Map<String, String> params) {
    final raw = _getPlainParam(params, 'charset');
    if (raw == null) return null;
    return raw.split(RegExp(r'\s+')).first.trim();
  }

  static String? _decodeParam(Map<String, String> params, String base) {
    // RFC 2231 continuations: filename*0*=..., filename*1*=...
    final continuations = <int, _ParamContinuation>{};
    final prefix = '$base*';
    final continuationRe = RegExp(r'^(\d+)(\*)?$');
    for (final entry in params.entries) {
      if (entry.key == prefix) {
        final decoded = _decodeRfc2231Value(entry.value);
        if (decoded != null) return decoded;
      } else if (entry.key.startsWith(prefix)) {
        final rest = entry.key.substring(prefix.length);
        final match = continuationRe.firstMatch(rest);
        if (match != null) {
          continuations[int.parse(match.group(1)!)] = _ParamContinuation(
            entry.value,
            match.group(2) != null,
          );
        }
      }
    }
    if (continuations.isNotEmpty) {
      final indexes = continuations.keys.toList()..sort();
      final builder = BytesBuilder(copy: false);
      String? charset;
      for (final index in indexes) {
        final part = continuations[index]!;
        var value = part.value;
        if (part.encoded) {
          if (index == indexes.first) {
            final firstQuote = value.indexOf("'");
            if (firstQuote >= 0) {
              final secondQuote = value.indexOf("'", firstQuote + 1);
              if (secondQuote >= 0) {
                charset = value.substring(0, firstQuote).trim();
                value = value.substring(secondQuote + 1);
              }
            }
          }
          builder.add(_percentDecode(value));
        } else {
          builder.add(value.codeUnits.map((c) => c & 0xFF).toList());
        }
      }
      return _decodeBytes(builder.toBytes(), charset);
    }

    final plain = params[base];
    if (plain != null) {
      return _decodeHeaderBytes(_latin1Bytes(plain));
    }
    return null;
  }

  static String? _decodeRfc2231Value(String value) {
    final firstQuote = value.indexOf("'");
    if (firstQuote < 0) {
      return _decodeHeaderBytes(_latin1Bytes(value));
    }
    final secondQuote = value.indexOf("'", firstQuote + 1);
    if (secondQuote < 0) {
      return _decodeHeaderBytes(_latin1Bytes(value));
    }
    final charset = value.substring(0, firstQuote).trim();
    final encoded = value.substring(secondQuote + 1);
    return _decodeBytes(_percentDecode(encoded), charset);
  }

  static Uint8List _percentDecode(String value) {
    final out = BytesBuilder(copy: false);
    var i = 0;
    while (i < value.length) {
      final c = value.codeUnitAt(i);
      if (c == 0x25 && i + 2 < value.length) {
        final h1 = _hexValue(value.codeUnitAt(i + 1));
        final h2 = _hexValue(value.codeUnitAt(i + 2));
        if (h1 >= 0 && h2 >= 0) {
          out.addByte((h1 << 4) | h2);
          i += 3;
          continue;
        }
      }
      out.addByte(c & 0xFF);
      i++;
    }
    return out.toBytes();
  }

  static String _sanitizeFilename(String name) {
    var cleaned = name.replaceAll('\\', '/').split('/').last.trim();
    cleaned = cleaned.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
    if (cleaned.isEmpty) return 'attachment.bin';
    return cleaned;
  }

  static String _fallbackFilename(String mimeType, int index) {
    final ext = switch (mimeType.toLowerCase()) {
      'application/pdf' => '.pdf',
      'image/jpeg' || 'image/jpg' => '.jpg',
      'image/png' => '.png',
      'image/tiff' => '.tif',
      'application/msword' => '.doc',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document' =>
        '.docx',
      'application/pkcs7-signature' ||
      'application/x-pkcs7-signature' => '.p7s',
      'application/pgp-signature' || 'application/x-pgp-signature' => '.sig',
      _ => '.bin',
    };
    return 'attachment_${index + 1}$ext';
  }

  // ---------------------------------------------------------------------------
  // Header encoded-words and charset decoding
  // ---------------------------------------------------------------------------

  static final RegExp _encodedWordRe = RegExp(
    r'=\?([^?\s]+)\?([bBqQ])\?([^?]*)\?=',
  );

  static String _decodeHeaderBytes(Uint8List bytes) {
    if (bytes.isEmpty) return '';
    final source = latin1.decode(bytes);
    final matches = _encodedWordRe.allMatches(source).toList();
    if (matches.isEmpty) return _decodeBytesAuto(bytes);

    final out = StringBuffer();
    var cursor = 0;
    var previousWasWord = false;
    for (final match in matches) {
      final gap = source.substring(cursor, match.start);
      if (gap.isNotEmpty) {
        if (!(previousWasWord && _isAsciiWhitespaceOnly(gap))) {
          out.write(_decodeBytesAuto(_latin1Bytes(gap)));
          previousWasWord = false;
        }
      }
      final token = source.substring(match.start, match.end);
      final decoded = _decodeEncodedWord(
        match.group(1)!,
        match.group(2)!,
        match.group(3)!,
      );
      if (decoded != null) {
        out.write(decoded);
        previousWasWord = true;
      } else {
        out.write(token);
        previousWasWord = false;
      }
      cursor = match.end;
    }
    if (cursor < source.length) {
      out.write(_decodeBytesAuto(_latin1Bytes(source.substring(cursor))));
    }
    return out.toString();
  }

  static bool _isAsciiWhitespaceOnly(String value) {
    for (var i = 0; i < value.length; i++) {
      final c = value.codeUnitAt(i);
      if (c != 0x20 && c != 0x09 && c != 0x0A && c != 0x0D) return false;
    }
    return true;
  }

  static String? _decodeEncodedWord(
    String charsetRaw,
    String encoding,
    String text,
  ) {
    var charset = charsetRaw.trim();
    final star = charset.indexOf('*');
    if (star >= 0) charset = charset.substring(0, star);
    if (charset.isEmpty) charset = 'utf-8';
    final payload = _latin1Bytes(text);
    final bytes = encoding.toUpperCase() == 'B'
        ? _decodeBase64(payload)
        : _decodeQWord(payload);
    if (bytes.isEmpty && text.isNotEmpty && encoding.toUpperCase() == 'B') {
      return null;
    }
    return _decodeBytes(bytes, charset);
  }

  static Uint8List _decodeQWord(Uint8List input) {
    final out = BytesBuilder(copy: false);
    var i = 0;
    while (i < input.length) {
      final b = input[i];
      if (b == 0x5F) {
        out.addByte(0x20);
        i++;
      } else if (b == 0x3D && i + 2 < input.length) {
        final h1 = _hexValue(input[i + 1]);
        final h2 = _hexValue(input[i + 2]);
        if (h1 >= 0 && h2 >= 0) {
          out.addByte((h1 << 4) | h2);
          i += 3;
          continue;
        }
        out.addByte(b);
        i++;
      } else {
        out.addByte(b);
        i++;
      }
    }
    return out.toBytes();
  }

  static Uint8List _latin1Bytes(String value) {
    final bytes = Uint8List(value.length);
    for (var i = 0; i < value.length; i++) {
      bytes[i] = value.codeUnitAt(i) & 0xFF;
    }
    return bytes;
  }

  static Uint8List _decodeTransferEncoding(Uint8List body, String encoding) {
    switch (encoding) {
      case 'base64':
        return _decodeBase64(body);
      case 'quoted-printable':
        return _decodeQuotedPrintable(body);
      default:
        return Uint8List.fromList(body);
    }
  }

  static Uint8List _decodeBase64(Uint8List input) {
    final codes = <int>[];
    var padding = 0;
    for (final b in input) {
      if (b == 0x3D) {
        if (codes.isNotEmpty && codes.length % 4 != 0) {
          codes.add(0x3D);
          padding++;
          if (padding >= 2) break;
        }
        continue;
      }
      if (_isBase64Char(b)) {
        if (padding > 0) break;
        codes.add(b);
      }
    }
    if (codes.isEmpty) return Uint8List(0);
    while (codes.length % 4 != 0) {
      codes.add(0x3D);
    }
    try {
      return Uint8List.fromList(base64.decode(String.fromCharCodes(codes)));
    } on FormatException {
      return Uint8List(0);
    }
  }

  static bool _isBase64Char(int b) =>
      (b >= 0x41 && b <= 0x5A) ||
      (b >= 0x61 && b <= 0x7A) ||
      (b >= 0x30 && b <= 0x39) ||
      b == 0x2B ||
      b == 0x2F;

  static Uint8List _decodeQuotedPrintable(Uint8List input) {
    final out = BytesBuilder(copy: false);
    var i = 0;
    while (i < input.length) {
      final b = input[i];
      if (b == 0x3D) {
        if (i + 1 < input.length) {
          final n1 = input[i + 1];
          if (n1 == 0x0A) {
            i += 2;
            continue;
          }
          if (n1 == 0x0D) {
            if (i + 2 < input.length && input[i + 2] == 0x0A) {
              i += 3;
            } else {
              i += 2;
            }
            continue;
          }
          if (n1 == 0x20 || n1 == 0x09) {
            var j = i + 1;
            while (j < input.length && (input[j] == 0x20 || input[j] == 0x09)) {
              j++;
            }
            if (j < input.length && input[j] == 0x0D) {
              j++;
              if (j < input.length && input[j] == 0x0A) j++;
              i = j;
              continue;
            }
            if (j < input.length && input[j] == 0x0A) {
              i = j + 1;
              continue;
            }
          }
          if (i + 2 < input.length) {
            final h1 = _hexValue(input[i + 1]);
            final h2 = _hexValue(input[i + 2]);
            if (h1 >= 0 && h2 >= 0) {
              out.addByte((h1 << 4) | h2);
              i += 3;
              continue;
            }
          }
        }
        out.addByte(b);
        i++;
      } else {
        out.addByte(b);
        i++;
      }
    }
    return out.toBytes();
  }

  static int _hexValue(int c) {
    if (c >= 0x30 && c <= 0x39) return c - 0x30;
    if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
    if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
    return -1;
  }

  static String _decodeBytesAuto(Uint8List bytes) {
    if (bytes.isEmpty) return '';
    try {
      return _stripBom(utf8.decode(bytes));
    } on FormatException {
      return _decodeCp1251(bytes);
    }
  }

  static String _decodeBytes(Uint8List bytes, String? charset) {
    if (bytes.isEmpty) return '';
    final normalized = _normalizeCharset(charset);
    switch (normalized) {
      case 'utf-8':
        return _stripBom(utf8.decode(bytes, allowMalformed: true));
      case 'cp1251':
        return _decodeCp1251(bytes);
      case 'latin1':
        return latin1.decode(bytes);
      case 'ascii':
        return ascii.decode(bytes, allowInvalid: true);
      default:
        return _decodeBytesAuto(bytes);
    }
  }

  static String _normalizeCharset(String? charset) {
    final cs = (charset ?? '').trim().toLowerCase();
    if (cs.isEmpty) return '';
    if (cs == 'utf-8' ||
        cs == 'utf8' ||
        cs == 'unicode-1-1-utf-8' ||
        cs == 'utf_8') {
      return 'utf-8';
    }
    if (cs == 'windows-1251' ||
        cs == 'cp1251' ||
        cs == 'win-1251' ||
        cs == 'win1251' ||
        cs == 'x-cp1251' ||
        cs == '1251') {
      return 'cp1251';
    }
    if (cs == 'iso-8859-1' ||
        cs == 'iso8859-1' ||
        cs == 'latin1' ||
        cs == 'latin-1' ||
        cs == 'l1' ||
        cs == 'windows-1252' ||
        cs == 'cp1252') {
      return 'latin1';
    }
    if (cs == 'us-ascii' || cs == 'ascii' || cs == 'ansi_x3.4-1968') {
      return 'ascii';
    }
    return cs;
  }

  static String _stripBom(String value) =>
      value.isNotEmpty && value.codeUnitAt(0) == 0xFEFF
      ? value.substring(1)
      : value;

  static const List<int> _cp1251High = <int>[
    0x0402,
    0x0403,
    0x201A,
    0x0453,
    0x201E,
    0x2026,
    0x2020,
    0x2021,
    0x20AC,
    0x2030,
    0x0409,
    0x2039,
    0x040A,
    0x040C,
    0x040B,
    0x040F,
    0x0452,
    0x2018,
    0x2019,
    0x201C,
    0x201D,
    0x2022,
    0x2013,
    0x2014,
    0x0098,
    0x2122,
    0x0459,
    0x203A,
    0x045A,
    0x045C,
    0x045B,
    0x045F,
    0x00A0,
    0x040E,
    0x045E,
    0x0408,
    0x00A4,
    0x0490,
    0x00A6,
    0x00A7,
    0x0401,
    0x00A9,
    0x0404,
    0x00AB,
    0x00AC,
    0x00AD,
    0x00AE,
    0x0407,
    0x00B0,
    0x00B1,
    0x0406,
    0x0456,
    0x0491,
    0x00B5,
    0x00B6,
    0x00B7,
    0x0451,
    0x2116,
    0x0454,
    0x00BB,
    0x0458,
    0x0405,
    0x0455,
    0x00BF,
  ];

  static String _decodeCp1251(Uint8List bytes) {
    final out = StringBuffer();
    for (final b in bytes) {
      if (b < 0x80) {
        out.writeCharCode(b);
      } else if (b < 0xC0) {
        out.writeCharCode(_cp1251High[b - 0x80]);
      } else if (b < 0xE0) {
        out.writeCharCode(0x0410 + (b - 0xC0));
      } else {
        out.writeCharCode(0x0430 + (b - 0xE0));
      }
    }
    return out.toString();
  }

  // ---------------------------------------------------------------------------
  // RFC 5322 Date
  // ---------------------------------------------------------------------------

  static final RegExp _dateRe = RegExp(
    r'(\d{1,2})\s+([A-Za-z]{3,9})\s+(\d{2,4})\s+'
    r'(\d{1,2}):(\d{2})(?::(\d{2}))?'
    r'(?:\s*([+-]\d{2}:?\d{2}|[+-]\d{2}|[A-Za-z]{1,6}))?',
    caseSensitive: false,
  );

  static const Map<String, int> _months = <String, int>{
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  static const Map<String, int> _namedZoneOffsets = <String, int>{
    'gmt': 0,
    'ut': 0,
    'utc': 0,
    'z': 0,
    'wet': 0,
    'west': 60,
    'cet': 60,
    'cest': 120,
    'eet': 120,
    'eest': 180,
    'bst': 60,
    'msk': 180,
    'msd': 240,
    'est': -300,
    'edt': -240,
    'cst': -360,
    'cdt': -300,
    'mst': -420,
    'mdt': -360,
    'pst': -480,
    'pdt': -420,
  };

  static DateTime? _parseRfc5322Date(String raw) {
    if (raw.trim().isEmpty) return null;
    final text = _stripRfcComments(raw).trim();
    final match = _dateRe.firstMatch(text);
    if (match == null) return null;
    final day = int.tryParse(match.group(1)!);
    final monthName = match.group(2)!.toLowerCase();
    final month = _months[monthName.substring(0, 3)];
    var year = int.tryParse(match.group(3)!);
    final hour = int.tryParse(match.group(4)!);
    final minute = int.tryParse(match.group(5)!);
    final secondRaw = match.group(6);
    var second = secondRaw == null ? 0 : int.tryParse(secondRaw) ?? 0;
    if (second == 60) second = 59;
    if (day == null ||
        month == null ||
        year == null ||
        hour == null ||
        minute == null) {
      return null;
    }
    if (year < 100) {
      year += year < 50 ? 2000 : 1900;
    }
    if (hour > 23 || minute > 59 || second > 59) return null;
    final local = DateTime.utc(year, month, day, hour, minute, second);
    if (local.year != year ||
        local.month != month ||
        local.day != day ||
        local.hour != hour ||
        local.minute != minute) {
      return null;
    }

    var offsetMinutes = 0;
    final zone = match.group(7);
    if (zone != null && zone.isNotEmpty) {
      if (zone.startsWith('+') || zone.startsWith('-')) {
        final sign = zone.startsWith('-') ? -1 : 1;
        final digits = zone.substring(1).replaceAll(':', '');
        int? hours;
        int minutes = 0;
        if (digits.length >= 4) {
          hours = int.tryParse(digits.substring(0, 2));
          minutes = int.tryParse(digits.substring(2, 4)) ?? 0;
        } else if (digits.length == 2) {
          hours = int.tryParse(digits);
        }
        if (hours == null) return null;
        offsetMinutes = sign * (hours * 60 + minutes);
      } else {
        offsetMinutes = _namedZoneOffsets[zone.toLowerCase()] ?? 0;
      }
    }
    return local.subtract(Duration(minutes: offsetMinutes));
  }
}

class _EntityResult {
  final List<String> textParts = <String>[];
  final List<String> htmlParts = <String>[];
  final List<EmlAttachment> attachments = <EmlAttachment>[];
}

class _HeaderBodySplit {
  const _HeaderBodySplit({required this.headers, required this.body});
  final Uint8List headers;
  final Uint8List body;
}

class _HeaderValue {
  const _HeaderValue(this.primary, this.params);
  final String primary;
  final Map<String, String> params;
}

class _ParamContinuation {
  const _ParamContinuation(this.value, this.encoded);
  final String value;
  final bool encoded;
}
