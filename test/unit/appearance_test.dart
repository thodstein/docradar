import 'dart:io';
import 'dart:math' as math;

import 'package:docradar/app/settings.dart';
import 'package:docradar/app/theme.dart';
import 'package:docradar/core/calendar/traffic_light_evaluator.dart';
import 'package:docradar/core/utils/app_help.dart';
import 'package:docradar/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

double _channel(double c) =>
    c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

double _luminance(Color color) =>
    0.2126 * _channel(color.r) +
    0.7152 * _channel(color.g) +
    0.0722 * _channel(color.b);

double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  test('appearance settings default safely and persist a round-trip', () async {
    final old = AppSettings.fromJson({'theme_mode': 'dark'});
    expect(old.themeAccent, 'petrol');
    expect(old.themeDensity, 'standard');
    expect(old.highContrast, isFalse);

    final dir = Directory.systemTemp.createTempSync('docradar_appearance_');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final file = File(p.join(dir.path, 'settings.json'));
    final s = AppSettings()
      ..themeMode = 'dark'
      ..themeAccent = 'emerald'
      ..themeDensity = 'comfortable'
      ..highContrast = true
      ..hideNotificationTitles = true;
    await s.save(file);
    final loaded = AppSettings.load(file);
    expect(loaded.themeMode, 'dark');
    expect(loaded.themeAccent, 'emerald');
    expect(loaded.themeDensity, 'comfortable');
    expect(loaded.highContrast, isTrue);
    expect(loaded.hideNotificationTitles, isTrue);
  });

  test('unknown accent and density ids fall back to defaults', () {
    expect(DocRadarTheme.accentById('unknown').id, 'petrol');
    expect(DocRadarTheme.accentById(null).id, 'petrol');
    expect(DocRadarTheme.densityById('unknown').id, 'standard');
    expect(DocRadarTheme.densityById(null).id, 'standard');
    expect(DocRadarTheme.accents.length, greaterThanOrEqualTo(4));
    expect(DocRadarTheme.densities.length, 3);
  });

  test(
    'every accent theme keeps primary/onPrimary and surface text accessibility',
    () {
      for (final accent in DocRadarTheme.accents) {
        for (final brightness in Brightness.values) {
          final theme = brightness == Brightness.light
              ? DocRadarTheme.light(accentId: accent.id)
              : DocRadarTheme.dark(accentId: accent.id);
          final scheme = theme.colorScheme;
          expect(scheme.brightness, brightness);
          expect(scheme.primary, accent.primaryFor(brightness));
          expect(scheme.onPrimary, accent.onPrimaryFor(brightness));
          expect(
            _contrast(scheme.primary, scheme.onPrimary),
            greaterThanOrEqualTo(4.5),
            reason: '${accent.id} $brightness primary/onPrimary',
          );
          expect(
            _contrast(scheme.surface, scheme.onSurface),
            greaterThanOrEqualTo(7.0),
            reason: '${accent.id} $brightness surface/onSurface',
          );
        }
      }
    },
  );

  test('density and high contrast options change ThemeData tokens', () {
    final standard = DocRadarTheme.light();
    final compact = DocRadarTheme.light(densityId: 'compact');
    final comfortable = DocRadarTheme.light(densityId: 'comfortable');
    expect(standard.visualDensity, VisualDensity.standard);
    expect(
      compact.visualDensity,
      const VisualDensity(horizontal: -2, vertical: -2),
    );
    expect(
      comfortable.visualDensity,
      const VisualDensity(horizontal: 2, vertical: 2),
    );

    final hcLight = DocRadarTheme.light(highContrast: true);
    final hcDark = DocRadarTheme.dark(highContrast: true);
    expect(hcLight.colorScheme.outline, isNot(standard.colorScheme.outline));
    expect(
      hcDark.colorScheme.outline,
      isNot(DocRadarTheme.dark().colorScheme.outline),
    );
    expect(
      _contrast(hcLight.colorScheme.outline, hcLight.colorScheme.surface),
      greaterThanOrEqualTo(3.0),
    );
    expect(
      _contrast(
        hcLight.colorScheme.onSurfaceVariant,
        hcLight.colorScheme.surface,
      ),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrast(
        hcDark.colorScheme.onSurfaceVariant,
        hcDark.colorScheme.surface,
      ),
      greaterThanOrEqualTo(4.5),
    );
  });

  test(
    'traffic palette is unified and StatusPill foregrounds reach WCAG AA',
    () {
      expect(TrafficStatus.ok.color, DocRadarColors.trafficOk);
      expect(TrafficStatus.inProgress.color, DocRadarColors.trafficInProgress);
      expect(TrafficStatus.warning.color, DocRadarColors.trafficWarning);
      expect(TrafficStatus.critical.color, DocRadarColors.trafficCritical);
      expect(TrafficStatus.overdue.color, DocRadarColors.trafficOverdue);
      expect(TrafficStatus.done.color, DocRadarColors.trafficNeutral);
      expect(TrafficStatus.archived.color, DocRadarColors.trafficNeutral);

      for (final brightness in Brightness.values) {
        final theme = brightness == Brightness.light
            ? DocRadarTheme.light()
            : DocRadarTheme.dark();
        for (final status in TrafficStatus.values) {
          final fg = trafficForegroundColor(status.color, brightness);
          final bg = Color.alphaBlend(
            fg.withValues(alpha: brightness == Brightness.dark ? 0.16 : 0.11),
            theme.colorScheme.surfaceContainerLowest,
          );
          expect(
            _contrast(fg, bg),
            greaterThanOrEqualTo(4.5),
            reason: '${status.name} $brightness pill contrast',
          );
        }
      }
    },
  );

  test('missing-deadline badge text does not expose the sentinel value', () {
    final result = const TrafficLightEvaluator().evaluate(
      dueDate: null,
      today: DateTime(2026, 12, 22),
    );
    expect(result.status, TrafficStatus.ok);
    expect(result.badgeText, 'Срок не указан');
  });

  test(
    'help reference lists the new desktop shortcuts and urgent deep link',
    () {
      final keys = AppHelp.shortcuts.map((e) => e.key).toList();
      expect(
        keys,
        containsAll([
          'Ctrl + K',
          'Ctrl + N',
          'Ctrl + L',
          'Ctrl + ,',
          'F1',
          'Ctrl + Shift + L',
        ]),
      );
      final link = AppHelp.shortcuts.firstWhere((e) => e.key == 'docradar://');
      expect(link.description, contains('registry?filter=urgent'));
    },
  );

  test(
    'tag colour palette keeps WCAG AA contrast in light and dark themes',
    () {
      const palette = [
        Color(0xFF0E5B63),
        Color(0xFF2B6CB0),
        Color(0xFF2E7D4F),
        Color(0xFFB26A00),
        Color(0xFFB42318),
        Color(0xFF6D28D9),
        Color(0xFF0F766E),
        Color(0xFF6B7280),
      ];
      for (final brightness in Brightness.values) {
        final theme = brightness == Brightness.light
            ? DocRadarTheme.light()
            : DocRadarTheme.dark();
        for (final base in palette) {
          final fg = trafficForegroundColor(base, brightness);
          final bg = Color.alphaBlend(
            fg.withValues(alpha: brightness == Brightness.dark ? 0.16 : 0.11),
            theme.colorScheme.surfaceContainerLowest,
          );
          expect(
            _contrast(fg, bg),
            greaterThanOrEqualTo(4.5),
            reason: 'tag colour $base $brightness contrast',
          );
        }
      }
    },
  );
}
