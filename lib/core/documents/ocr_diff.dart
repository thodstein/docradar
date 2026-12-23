/// Line/word-level diff for comparing OCR texts of two document versions.
///
/// Pure Dart, no external dependencies. Text is normalised (`\r\n` -> `\n`),
/// split into lines and diffed with a linear-space LCS (Hirschberg). Changed
/// line blocks are refined with a word/whitespace diff, falling back to a
/// coarse block diff when the token count exceeds [_maxTokens] so the UI
/// never freezes on very large OCR texts.
library;

enum OcrDiffKind { unchanged, added, removed }

class OcrDiffSegment {
  const OcrDiffSegment({required this.kind, required this.text});

  final OcrDiffKind kind;
  final String text;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OcrDiffSegment && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);

  @override
  String toString() => 'OcrDiffSegment(${kind.name}, ${text.length} chars)';
}

class _TokenOp {
  const _TokenOp(this.kind, this.token);

  final OcrDiffKind kind;
  final String token;
}

class OcrDiff {
  const OcrDiff._();

  /// Maximum number of tokens processed by the LCS step for one block.
  static const int _maxTokens = 4000;

  /// Character-cell budget for the character-level similarity LCS.
  static const int _maxSimilarityCells = 4 * 1024 * 1024;

  static final RegExp _wordTokenPattern = RegExp(r'\s+|[^\s]+');

  /// Builds a readable diff between [oldText] and [newText].
  ///
  /// Unchanged fragments have kind [OcrDiffKind.unchanged], text only present
  /// in [oldText] is [OcrDiffKind.removed] and text only present in [newText]
  /// is [OcrDiffKind.added]. Concatenating unchanged + removed reproduces the
  /// normalised [oldText]; unchanged + added reproduces the normalised
  /// [newText].
  static List<OcrDiffSegment> diff(String oldText, String newText) {
    final oldNorm = _normalize(oldText);
    final newNorm = _normalize(newText);
    if (oldNorm == newNorm) {
      return oldNorm.isEmpty
          ? const []
          : [OcrDiffSegment(kind: OcrDiffKind.unchanged, text: oldNorm)];
    }
    if (oldNorm.isEmpty) {
      return [OcrDiffSegment(kind: OcrDiffKind.added, text: newNorm)];
    }
    if (newNorm.isEmpty) {
      return [OcrDiffSegment(kind: OcrDiffKind.removed, text: oldNorm)];
    }

    final oldLines = _splitLinesKeepingNewlines(oldNorm);
    final newLines = _splitLinesKeepingNewlines(newNorm);
    final lineOps = _diffTokens(oldLines, newLines, maxTokens: _maxTokens);
    final segments = <OcrDiffSegment>[];

    var i = 0;
    while (i < lineOps.length) {
      if (lineOps[i].kind == OcrDiffKind.unchanged) {
        final buf = StringBuffer();
        while (i < lineOps.length && lineOps[i].kind == OcrDiffKind.unchanged) {
          buf.write(lineOps[i].token);
          i++;
        }
        _emit(segments, OcrDiffKind.unchanged, buf.toString());
        continue;
      }

      final removedLines = <String>[];
      final addedLines = <String>[];
      while (i < lineOps.length && lineOps[i].kind != OcrDiffKind.unchanged) {
        if (lineOps[i].kind == OcrDiffKind.removed) {
          removedLines.add(lineOps[i].token);
        } else {
          addedLines.add(lineOps[i].token);
        }
        i++;
      }

      if (removedLines.isEmpty) {
        _emit(segments, OcrDiffKind.added, addedLines.join());
      } else if (addedLines.isEmpty) {
        _emit(segments, OcrDiffKind.removed, removedLines.join());
      } else {
        _emitWordDiff(segments, removedLines.join(), addedLines.join());
      }
    }
    return segments;
  }

  /// Similarity ratio in `[0, 1]` between [oldText] and [newText].
  ///
  /// Identical texts (and two empty texts) give `1.0`; one empty text gives
  /// `0.0`. For moderate sizes a character-level LCS ratio is used, larger
  /// texts fall back to the unchanged-character ratio from [diff].
  static double similarity(String oldText, String newText) {
    final a = _normalize(oldText);
    final b = _normalize(newText);
    if (a.isEmpty && b.isEmpty) return 1.0;
    if (a.isEmpty || b.isEmpty) return 0.0;
    if (a == b) return 1.0;

    if (a.length * b.length <= _maxSimilarityCells) {
      final lcs = _charLcsLength(a, b);
      return (2 * lcs) / (a.length + b.length);
    }

    final segments = diff(a, b);
    var unchanged = 0;
    for (final segment in segments) {
      if (segment.kind == OcrDiffKind.unchanged) {
        unchanged += segment.text.length;
      }
    }
    final ratio = (2 * unchanged) / (a.length + b.length);
    return ratio.clamp(0.0, 1.0);
  }

  static String _normalize(String text) =>
      text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  static List<String> _splitLinesKeepingNewlines(String text) {
    final lines = <String>[];
    var start = 0;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A) {
        lines.add(text.substring(start, i + 1));
        start = i + 1;
      }
    }
    if (start < text.length) lines.add(text.substring(start));
    return lines;
  }

  static void _emit(List<OcrDiffSegment> out, OcrDiffKind kind, String text) {
    if (text.isEmpty) return;
    if (out.isNotEmpty && out.last.kind == kind) {
      out[out.length - 1] = OcrDiffSegment(
        kind: kind,
        text: out.last.text + text,
      );
    } else {
      out.add(OcrDiffSegment(kind: kind, text: text));
    }
  }

  static void _emitWordDiff(
    List<OcrDiffSegment> out,
    String removedText,
    String addedText,
  ) {
    final oldTokens = _tokenizeWords(removedText, limit: _maxTokens);
    final newTokens = oldTokens == null
        ? null
        : _tokenizeWords(addedText, limit: _maxTokens);
    if (oldTokens == null ||
        newTokens == null ||
        oldTokens.length + newTokens.length > _maxTokens) {
      // Too many tokens for a readable/cheap word diff: keep the line block
      // as one removed fragment and one added fragment.
      _emit(out, OcrDiffKind.removed, removedText);
      _emit(out, OcrDiffKind.added, addedText);
      return;
    }

    final ops = _diffTokens(oldTokens, newTokens, maxTokens: _maxTokens);
    var i = 0;
    while (i < ops.length) {
      if (ops[i].kind == OcrDiffKind.unchanged) {
        final buf = StringBuffer();
        while (i < ops.length && ops[i].kind == OcrDiffKind.unchanged) {
          buf.write(ops[i].token);
          i++;
        }
        _emit(out, OcrDiffKind.unchanged, buf.toString());
        continue;
      }

      // Normalise each changed run to "removed before added" for readability.
      final removed = StringBuffer();
      final added = StringBuffer();
      while (i < ops.length && ops[i].kind != OcrDiffKind.unchanged) {
        if (ops[i].kind == OcrDiffKind.removed) {
          removed.write(ops[i].token);
        } else {
          added.write(ops[i].token);
        }
        i++;
      }
      _emit(out, OcrDiffKind.removed, removed.toString());
      _emit(out, OcrDiffKind.added, added.toString());
    }
  }

  /// Tokenises into words and whitespace runs, or returns `null` as soon as
  /// more than [limit] tokens are found.
  static List<String>? _tokenizeWords(String text, {required int limit}) {
    final tokens = <String>[];
    for (final match in _wordTokenPattern.allMatches(text)) {
      tokens.add(match.group(0)!);
      if (tokens.length > limit) return null;
    }
    return tokens;
  }

  /// Diffs two token lists with common prefix/suffix trimming and a Hirschberg
  /// LCS. Middle blocks larger than [maxTokens] are emitted coarsely.
  static List<_TokenOp> _diffTokens(
    List<String> oldTokens,
    List<String> newTokens, {
    required int maxTokens,
  }) {
    final ops = <_TokenOp>[];
    final minLen = oldTokens.length < newTokens.length
        ? oldTokens.length
        : newTokens.length;

    var prefix = 0;
    while (prefix < minLen && oldTokens[prefix] == newTokens[prefix]) {
      ops.add(_TokenOp(OcrDiffKind.unchanged, oldTokens[prefix]));
      prefix++;
    }

    var suffix = 0;
    while (suffix < minLen - prefix &&
        oldTokens[oldTokens.length - 1 - suffix] ==
            newTokens[newTokens.length - 1 - suffix]) {
      suffix++;
    }

    final oldMid = oldTokens.sublist(prefix, oldTokens.length - suffix);
    final newMid = newTokens.sublist(prefix, newTokens.length - suffix);
    if (oldMid.length + newMid.length > maxTokens) {
      for (final token in oldMid) {
        ops.add(_TokenOp(OcrDiffKind.removed, token));
      }
      for (final token in newMid) {
        ops.add(_TokenOp(OcrDiffKind.added, token));
      }
    } else if (oldMid.isNotEmpty && newMid.isNotEmpty) {
      _hirschberg(oldMid, 0, oldMid.length, newMid, 0, newMid.length, ops);
    } else {
      for (final token in oldMid) {
        ops.add(_TokenOp(OcrDiffKind.removed, token));
      }
      for (final token in newMid) {
        ops.add(_TokenOp(OcrDiffKind.added, token));
      }
    }

    for (var i = oldTokens.length - suffix; i < oldTokens.length; i++) {
      ops.add(_TokenOp(OcrDiffKind.unchanged, oldTokens[i]));
    }
    return ops;
  }

  static List<int> _lcsLengthsForward(
    List<String> a,
    int aStart,
    int aEnd,
    List<String> b,
    int bStart,
    int bEnd,
  ) {
    final columns = bEnd - bStart;
    var prev = List<int>.filled(columns + 1, 0);
    var curr = List<int>.filled(columns + 1, 0);
    for (var i = aStart; i < aEnd; i++) {
      final ai = a[i];
      curr[0] = 0;
      for (var j = 1; j <= columns; j++) {
        if (ai == b[bStart + j - 1]) {
          curr[j] = prev[j - 1] + 1;
        } else {
          final up = prev[j];
          final left = curr[j - 1];
          curr[j] = up >= left ? up : left;
        }
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev;
  }

  /// Returns `res` where `res[t] = LCS(a[aStart..aEnd), b[bEnd-t..bEnd))`.
  static List<int> _lcsLengthsBackward(
    List<String> a,
    int aStart,
    int aEnd,
    List<String> b,
    int bStart,
    int bEnd,
  ) {
    final columns = bEnd - bStart;
    var prev = List<int>.filled(columns + 1, 0);
    var curr = List<int>.filled(columns + 1, 0);
    for (var i = aEnd - 1; i >= aStart; i--) {
      final ai = a[i];
      curr[0] = 0;
      for (var t = 1; t <= columns; t++) {
        if (ai == b[bEnd - t]) {
          curr[t] = prev[t - 1] + 1;
        } else {
          final up = prev[t];
          final left = curr[t - 1];
          curr[t] = up >= left ? up : left;
        }
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev;
  }

  static void _hirschberg(
    List<String> a,
    int aStart,
    int aEnd,
    List<String> b,
    int bStart,
    int bEnd,
    List<_TokenOp> out,
  ) {
    final n = aEnd - aStart;
    final m = bEnd - bStart;
    if (n == 0) {
      for (var j = bStart; j < bEnd; j++) {
        out.add(_TokenOp(OcrDiffKind.added, b[j]));
      }
      return;
    }
    if (m == 0) {
      for (var i = aStart; i < aEnd; i++) {
        out.add(_TokenOp(OcrDiffKind.removed, a[i]));
      }
      return;
    }
    if (n == 1) {
      final target = a[aStart];
      var match = -1;
      for (var j = bStart; j < bEnd; j++) {
        if (b[j] == target) {
          match = j;
          break;
        }
      }
      if (match == -1) {
        out.add(_TokenOp(OcrDiffKind.removed, target));
        for (var j = bStart; j < bEnd; j++) {
          out.add(_TokenOp(OcrDiffKind.added, b[j]));
        }
      } else {
        for (var j = bStart; j < match; j++) {
          out.add(_TokenOp(OcrDiffKind.added, b[j]));
        }
        out.add(_TokenOp(OcrDiffKind.unchanged, target));
        for (var j = match + 1; j < bEnd; j++) {
          out.add(_TokenOp(OcrDiffKind.added, b[j]));
        }
      }
      return;
    }
    if (m == 1) {
      final target = b[bStart];
      var match = -1;
      for (var i = aStart; i < aEnd; i++) {
        if (a[i] == target) {
          match = i;
          break;
        }
      }
      if (match == -1) {
        for (var i = aStart; i < aEnd; i++) {
          out.add(_TokenOp(OcrDiffKind.removed, a[i]));
        }
        out.add(_TokenOp(OcrDiffKind.added, target));
      } else {
        for (var i = aStart; i < match; i++) {
          out.add(_TokenOp(OcrDiffKind.removed, a[i]));
        }
        out.add(_TokenOp(OcrDiffKind.unchanged, target));
        for (var i = match + 1; i < aEnd; i++) {
          out.add(_TokenOp(OcrDiffKind.removed, a[i]));
        }
      }
      return;
    }

    final aMid = aStart + n ~/ 2;
    final left = _lcsLengthsForward(a, aStart, aMid, b, bStart, bEnd);
    final right = _lcsLengthsBackward(a, aMid, aEnd, b, bStart, bEnd);
    var bestSplit = 0;
    var best = -1;
    for (var j = 0; j <= m; j++) {
      final total = left[j] + right[m - j];
      if (total > best) {
        best = total;
        bestSplit = j;
      }
    }
    _hirschberg(a, aStart, aMid, b, bStart, bStart + bestSplit, out);
    _hirschberg(a, aMid, aEnd, b, bStart + bestSplit, bEnd, out);
  }

  static int _charLcsLength(String a, String b) {
    final minLen = a.length < b.length ? a.length : b.length;
    var start = 0;
    while (start < minLen && a.codeUnitAt(start) == b.codeUnitAt(start)) {
      start++;
    }
    var endA = a.length;
    var endB = b.length;
    while (endA > start &&
        endB > start &&
        a.codeUnitAt(endA - 1) == b.codeUnitAt(endB - 1)) {
      endA--;
      endB--;
    }
    final common = start + (a.length - endA);
    final rows = endA - start;
    final columns = endB - start;
    if (rows == 0 || columns == 0) return common;

    var prev = List<int>.filled(columns + 1, 0);
    var curr = List<int>.filled(columns + 1, 0);
    for (var i = 0; i < rows; i++) {
      final ca = a.codeUnitAt(start + i);
      curr[0] = 0;
      for (var j = 1; j <= columns; j++) {
        if (ca == b.codeUnitAt(start + j - 1)) {
          curr[j] = prev[j - 1] + 1;
        } else {
          final up = prev[j];
          final left = curr[j - 1];
          curr[j] = up >= left ? up : left;
        }
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return common + prev[columns];
  }
}
