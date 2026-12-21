/// Hybrid Logical Clock (HLC) producing lexicographically sortable stamps:
/// `<UTC ISO ms>-<4-hex counter>-<device short id>`.
///
/// Tolerates system clock skew between devices: when a remote stamp is ahead
/// of the local wall clock, subsequent local stamps still sort after it.
class HlcClock {
  HlcClock({required String deviceId, DateTime Function()? now})
      : deviceShort = _shortDevice(deviceId),
        _now = now ?? DateTime.now;

  final String deviceShort;
  final DateTime Function() _now;

  int _lastWallMs = 0;
  int _counter = 0;
  String _last = '0000-00-00T00:00:00.000Z-0000-system';

  String get last => _last;

  static String _shortDevice(String deviceId) {
    final clean = deviceId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (clean.isEmpty) return 'dev';
    return clean.length <= 8 ? clean : clean.substring(clean.length - 8);
  }

  static String format(int wallMs, int counter, String deviceShort) {
    final dt = DateTime.fromMillisecondsSinceEpoch(wallMs, isUtc: true);
    String p(int v, int w) => v.toString().padLeft(w, '0');
    final iso = '${p(dt.year, 4)}-${p(dt.month, 2)}-${p(dt.day, 2)}T${p(dt.hour, 2)}:${p(dt.minute, 2)}:${p(dt.second, 2)}.${p(dt.millisecond, 3)}Z';
    final c = (counter & 0xFFFF).toRadixString(16).padLeft(4, '0');
    return '$iso-$c-$deviceShort';
  }

  static ({int wallMs, int counter})? parse(String hlc) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})\.(\d{3})Z-([0-9a-fA-F]+)-').firstMatch(hlc);
    if (m == null) return null;
    final wallMs = DateTime.utc(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
      int.parse(m.group(4)!),
      int.parse(m.group(5)!),
      int.parse(m.group(6)!),
      int.parse(m.group(7)!),
    ).millisecondsSinceEpoch;
    return (wallMs: wallMs, counter: int.parse(m.group(8)!, radix: 16));
  }

  static int compare(String a, String b) => a.compareTo(b);

  /// Issues a strictly increasing local stamp.
  String tick() {
    final physical = _now().toUtc().millisecondsSinceEpoch;
    if (physical > _lastWallMs) {
      _lastWallMs = physical;
      _counter = 0;
    } else {
      _counter++;
      if (_counter > 0xFFFF) {
        _lastWallMs++;
        _counter = 0;
      }
    }
    _last = format(_lastWallMs, _counter, deviceShort);
    return _last;
  }

  /// Incorporates a remote stamp so future local stamps are greater than it.
  void observe(String remoteHlc) {
    final parsed = parse(remoteHlc);
    if (parsed == null) return;
    if (parsed.wallMs > _lastWallMs) {
      _lastWallMs = parsed.wallMs;
      _counter = parsed.counter;
    } else if (parsed.wallMs == _lastWallMs && parsed.counter > _counter) {
      _counter = parsed.counter;
    }
    if (remoteHlc.compareTo(_last) > 0) {
      _last = remoteHlc;
    }
  }
}
