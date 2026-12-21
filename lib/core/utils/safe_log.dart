import 'dart:developer' as developer;

/// Log entry kept in a small in-memory ring buffer for the diagnostics screen.
class LogEntry {
  LogEntry({required this.time, required this.level, required this.message});
  final DateTime time;
  final String level;
  final String message;
}

/// Sanitizing logger. Production code must never call `print()`: use this
/// class instead. Secrets are redacted before they reach the developer log.
class SafeLog {
  SafeLog._();

  static final List<LogEntry> _entries = [];
  static const int _maxEntries = 300;

  static List<LogEntry> get entries => List.unmodifiable(_entries);

  static final RegExp _wordsPattern = RegExp(r'\b(?:[a-z]{3,}\s+){23}[a-z]{3,}\b', caseSensitive: false);
  static final RegExp _kvPattern = RegExp(
    r'(password|passwd|master[_-]?password|dek|kek|recovery[_-]?key|token|secret|authorization)\s*[:=]\s*[^\s,;]+',
    caseSensitive: false,
  );
  static final RegExp _longB64 = RegExp(r'[A-Za-z0-9+/_\-]{40,}={0,2}');
  static final RegExp _filePath = RegExp(r'''(?:[A-Za-z]:\\|/)[^\s"']+''');

  /// Removes recovery phrases, key material, tokens and absolute file paths.
  static String sanitize(String input) {
    var out = input.replaceAll(_wordsPattern, '[REDACTED_RECOVERY_KEY]');
    out = out.replaceAllMapped(_kvPattern, (m) => '${m.group(1)}=[REDACTED]');
    out = out.replaceAll(_longB64, '[REDACTED_BLOB]');
    out = out.replaceAll(_filePath, '[PATH]');
    if (out.length > 600) out = '${out.substring(0, 600)}…';
    return out;
  }

  static void info(String message, {String name = 'docradar'}) => _write('INFO', message, name);

  static void warn(String message, {String name = 'docradar'}) => _write('WARN', message, name);

  static void error(String message, {Object? error, StackTrace? stackTrace, String name = 'docradar'}) {
    final detail = error == null ? '' : ' (${error.runtimeType})';
    _write('ERROR', '$message$detail', name, stackTrace: stackTrace);
  }

  static void _write(String level, String message, String name, {StackTrace? stackTrace}) {
    final safe = sanitize(message);
    final entry = LogEntry(time: DateTime.now(), level: level, message: safe);
    _entries.add(entry);
    if (_entries.length > _maxEntries) _entries.removeAt(0);
    developer.log(safe, name: 'docradar.$name', level: level == 'ERROR' ? 1000 : (level == 'WARN' ? 900 : 800), stackTrace: stackTrace);
  }

  static void clear() => _entries.clear();
}
