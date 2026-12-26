/// Single source of truth for the visible app version.
///
/// Keep this in sync with `version: X.Y.Z+N` in `pubspec.yaml`
/// (`test/unit/update_service_test.dart` enforces the match). The GitHub
/// Actions build workflow reads the pubspec version to generate
/// `docradar_update.json` for offline auto-updates.
const String appVersionName = '1.5.2';
const int appVersionCode = 18;

/// Compares dotted numeric versions (`1.2.0` vs `1.10.0`). Returns a negative
/// number when [a] < [b], zero when equal, positive when [a] > [b]. Pre-release
/// suffixes after `-` are ignored for ordering (numeric parts win).
int compareVersionNames(String a, String b) {
  List<int> parts(String s) {
    final core = s.trim().split('+').first.split('-').first;
    return core.split('.').map((e) => int.tryParse(e) ?? 0).toList();
  }

  final pa = parts(a);
  final pb = parts(b);
  final len = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < len; i++) {
    final va = i < pa.length ? pa[i] : 0;
    final vb = i < pb.length ? pb[i] : 0;
    if (va != vb) return va.compareTo(vb);
  }
  return 0;
}

/// Whether [candidateVersion]/[candidateBuild] is newer than the current app.
bool isNewerAppVersion({
  required String candidateVersion,
  required int candidateBuild,
  String currentVersion = appVersionName,
  int currentBuild = appVersionCode,
}) {
  final cmp = compareVersionNames(candidateVersion, currentVersion);
  if (cmp != 0) return cmp > 0;
  return candidateBuild > currentBuild;
}
