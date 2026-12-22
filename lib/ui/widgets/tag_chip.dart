import 'package:flutter/material.dart';

import 'common.dart';

/// Parses a `#RRGGBB` colour string into an opaque [Color], falling back to
/// [fallback] when the value is empty or malformed.
Color tagDisplayColor(String? colorHex, Color fallback) {
  final raw = (colorHex ?? '').trim();
  if (raw.isEmpty) return fallback;
  final hex = raw.startsWith('#') ? raw.substring(1) : raw;
  if (hex.length != 6) return fallback;
  final value = int.tryParse(hex, radix: 16);
  if (value == null) return fallback;
  return Color(0xFF000000 | value);
}

/// Coloured pill for a document tag (`#name`), styled like [StatusPill] with a
/// contrast-safe foreground derived from the tag colour.
class TagChip extends StatelessWidget {
  const TagChip({
    super.key,
    required this.name,
    this.colorHex,
    this.onTap,
    this.compact = false,
    this.selected = false,
  });

  final String name;
  final String? colorHex;
  final VoidCallback? onTap;
  final bool compact;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final base = tagDisplayColor(colorHex, theme.colorScheme.primary);
    final fg = trafficForegroundColor(base, theme.brightness);
    final radius = BorderRadius.circular(compact ? 8 : 10);

    final chip = Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 8,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: fg.withValues(
          alpha: selected ? (dark ? 0.28 : 0.22) : (dark ? 0.16 : 0.11),
        ),
        borderRadius: radius,
        border: Border.all(
          color: fg.withValues(alpha: selected ? 0.85 : 0.35),
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Text(
        '#$name',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: compact ? 11.5 : 12,
          fontWeight: FontWeight.w700,
          color: fg,
          letterSpacing: 0.1,
        ),
      ),
    );

    if (onTap == null) return chip;
    return Semantics(
      button: true,
      label: 'Тег #$name',
      child: Material(
        color: Colors.transparent,
        child: InkWell(onTap: onTap, borderRadius: radius, child: chip),
      ),
    );
  }
}
