/// User-defined folder taxonomy for Sorting 2.0.
///
/// Stored encrypted inside `saved_presets` with `preset_type = 'folder_set'`,
/// so custom folder sets sync automatically across Windows and Android without
/// requiring a database schema migration.
class FolderSetEntry {
  const FolderSetEntry({
    required this.path,
    this.description = '',
    this.keywords = const [],
    this.icon,
    this.colorHex,
    this.actions = const {},
  });

  final String path;
  final String description;
  final List<String> keywords;
  final String? icon;
  final String? colorHex;
  final Map<String, dynamic> actions;

  List<String> get segments => path
      .split(RegExp(r'\s*[/\\]+\s*'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  String get normalizedPath => segments.join(' / ');

  Map<String, dynamic> toJson() => {
    'path': normalizedPath,
    if (description.trim().isNotEmpty) 'description': description.trim(),
    if (keywords.isNotEmpty) 'keywords': keywords,
    if (icon != null && icon!.trim().isNotEmpty) 'icon': icon!.trim(),
    if (colorHex != null && colorHex!.trim().isNotEmpty)
      'color_hex': colorHex!.trim(),
    if (actions.isNotEmpty) 'actions': actions,
  };

  factory FolderSetEntry.fromJson(Map<String, dynamic> json) {
    final rawPath = (json['path'] ?? '').toString().trim();
    final rawKw = json['keywords'];
    final kw = <String>[
      if (rawKw is List)
        for (final item in rawKw)
          if (item.toString().trim().isNotEmpty) item.toString().trim(),
    ];
    return FolderSetEntry(
      path: rawPath,
      description: (json['description'] ?? '').toString().trim(),
      keywords: kw,
      icon: json['icon']?.toString(),
      colorHex: json['color_hex']?.toString(),
      actions:
          (json['actions'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }
}

class FolderSet {
  const FolderSet({
    required this.id,
    required this.name,
    this.description = '',
    required this.entries,
    this.updatedAt = 0,
  });

  final String id;
  final String name;
  final String description;
  final List<FolderSetEntry> entries;
  final int updatedAt;

  /// Parses multiline text where each line is:
  /// - `Категория / Подпапка`
  /// - `Категория / Подпапка | слово1, слово2`
  /// - `Категория / Подпапка | слово1, слово2 | описание что сюда класть`
  static List<FolderSetEntry> parseLines(String raw) {
    final out = <FolderSetEntry>[];
    final seen = <String>{};
    for (final line in raw.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final parts = trimmed.split('|').map((p) => p.trim()).toList();
      final rawPath = parts.first;
      final segs = rawPath
          .split(RegExp(r'\s*[/\\]+\s*'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      if (segs.isEmpty) continue;
      final normPath = segs.join(' / ');
      final key = normPath.toLowerCase();
      if (!seen.add(key)) continue;
      final keywords = parts.length >= 2 && parts[1].isNotEmpty
          ? parts[1]
                .split(RegExp(r'[,;]+'))
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toList()
          : const <String>[];
      final desc = parts.length >= 3 ? parts.sublist(2).join(' | ').trim() : '';
      out.add(
        FolderSetEntry(
          path: normPath,
          keywords: keywords,
          description: desc,
        ),
      );
    }
    return out;
  }

  /// Renders entries back into the editable multiline line format.
  String toLines() {
    final buf = StringBuffer();
    for (final e in entries) {
      final parts = <String>[e.normalizedPath];
      if (e.keywords.isNotEmpty || e.description.trim().isNotEmpty) {
        parts.add(e.keywords.join(', '));
      }
      if (e.description.trim().isNotEmpty) {
        parts.add(e.description.trim());
      }
      buf.writeln(parts.join(' | '));
    }
    return buf.toString().trimRight();
  }

  Map<String, dynamic> toJson() => {
    'description': description.trim(),
    'entries': [for (final e in entries) e.toJson()],
  };

  factory FolderSet.fromPreset({
    required String id,
    required String name,
    required Map<String, dynamic> config,
    int updatedAt = 0,
  }) {
    final rawEntries = config['entries'];
    final entries = <FolderSetEntry>[
      if (rawEntries is List)
        for (final item in rawEntries)
          if (item is Map)
            FolderSetEntry.fromJson(item.cast<String, dynamic>()),
    ];
    return FolderSet(
      id: id,
      name: name,
      description: (config['description'] ?? '').toString().trim(),
      entries: entries.where((e) => e.segments.isNotEmpty).toList(),
      updatedAt: updatedAt,
    );
  }
}
