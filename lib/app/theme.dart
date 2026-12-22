import 'package:flutter/material.dart';

/// DocRadar visual language: a calm "instrument panel" — warm paper surfaces,
/// deep petrol primary, and unambiguous traffic-light accents for deadlines.
class DocRadarColors {
  static const petrol = Color(0xFF0E5B63);
  static const petrolBright = Color(0xFF6FD4D8);
  static const trafficOk = Color(0xFF2E7D4F);
  static const trafficInProgress = Color(0xFF2B6CB0);
  static const trafficWarning = Color(0xFFB26A00);
  static const trafficCritical = Color(0xFFC2410C);
  static const trafficOverdue = Color(0xFFB42318);
  static const trafficNeutral = Color(0xFF6B7280);
  static const paper = Color(0xFFF5F3EE);
  static const ink = Color(0xFF11181C);
}

/// One selectable accent palette. Both primary colours are chosen so that the
/// paired `onPrimary` text keeps WCAG AA contrast in light and dark themes.
class DocRadarAccent {
  const DocRadarAccent({
    required this.id,
    required this.label,
    required this.description,
    required this.seed,
    required this.lightPrimary,
    required this.lightOnPrimary,
    required this.darkPrimary,
    required this.darkOnPrimary,
    required this.swatch,
  });

  final String id;
  final String label;
  final String description;

  /// Seed used for Material tonal palettes (surfaces, containers, variants).
  final Color seed;
  final Color lightPrimary;
  final Color lightOnPrimary;
  final Color darkPrimary;
  final Color darkOnPrimary;

  /// Representative colour shown in the Settings palette picker.
  final Color swatch;

  Color primaryFor(Brightness brightness) =>
      brightness == Brightness.dark ? darkPrimary : lightPrimary;
  Color onPrimaryFor(Brightness brightness) =>
      brightness == Brightness.dark ? darkOnPrimary : lightOnPrimary;
}

/// Selectable UI density options mapped to Flutter's [VisualDensity].
class DocRadarDensity {
  const DocRadarDensity({
    required this.id,
    required this.label,
    required this.density,
  });

  final String id;
  final String label;
  final VisualDensity density;
}

class DocRadarTheme {
  DocRadarTheme._();

  /// Accent palettes supported by the application. The first entry is the
  /// default petrol instrument-panel look.
  static const accents = <DocRadarAccent>[
    DocRadarAccent(
      id: 'petrol',
      label: 'Бирюза',
      description: 'Спокойная глубокая бирюза — фирменный стиль DocRadar',
      seed: DocRadarColors.petrol,
      lightPrimary: DocRadarColors.petrol,
      lightOnPrimary: Colors.white,
      darkPrimary: DocRadarColors.petrolBright,
      darkOnPrimary: Color(0xFF06282B),
      swatch: Color(0xFF0E5B63),
    ),
    DocRadarAccent(
      id: 'indigo',
      label: 'Индиго',
      description: 'Сдержанный сине-сапфировый акцент для деловых документов',
      seed: Color(0xFF334E9E),
      lightPrimary: Color(0xFF334E9E),
      lightOnPrimary: Colors.white,
      darkPrimary: Color(0xFFA9B9FF),
      darkOnPrimary: Color(0xFF0F1C52),
      swatch: Color(0xFF334E9E),
    ),
    DocRadarAccent(
      id: 'emerald',
      label: 'Изумруд',
      description: 'Спокойный зелёный акцент — мягче, но так же контрастен',
      seed: Color(0xFF1F6B4A),
      lightPrimary: Color(0xFF1F6B4A),
      lightOnPrimary: Colors.white,
      darkPrimary: Color(0xFF84D9B0),
      darkOnPrimary: Color(0xFF062B1C),
      swatch: Color(0xFF1F6B4A),
    ),
    DocRadarAccent(
      id: 'amber',
      label: 'Янтарь',
      description: 'Тёплый графитово-янтарный акцент в духе архивных ламп',
      seed: Color(0xFF8A4B08),
      lightPrimary: Color(0xFF8A4B08),
      lightOnPrimary: Colors.white,
      darkPrimary: Color(0xFFF3B866),
      darkOnPrimary: Color(0xFF3A2102),
      swatch: Color(0xFF8A4B08),
    ),
  ];

  static const densities = <DocRadarDensity>[
    DocRadarDensity(
      id: 'compact',
      label: 'Компактная',
      density: VisualDensity(horizontal: -2, vertical: -2),
    ),
    DocRadarDensity(
      id: 'standard',
      label: 'Стандартная',
      density: VisualDensity.standard,
    ),
    DocRadarDensity(
      id: 'comfortable',
      label: 'Просторная',
      density: VisualDensity(horizontal: 2, vertical: 2),
    ),
  ];

  static DocRadarAccent accentById(String? id) {
    for (final a in accents) {
      if (a.id == id) return a;
    }
    return accents.first;
  }

  static DocRadarDensity densityById(String? id) {
    for (final d in densities) {
      if (d.id == id) return d;
    }
    return densities[1];
  }

  static ThemeData light({
    String accentId = 'petrol',
    String densityId = 'standard',
    bool highContrast = false,
  }) {
    final accent = accentById(accentId);
    var scheme = ColorScheme.fromSeed(
      seedColor: accent.seed,
      brightness: Brightness.light,
      primary: accent.lightPrimary,
      onPrimary: accent.lightOnPrimary,
      surface: DocRadarColors.paper,
      surfaceContainerLowest: const Color(0xFFFBFAF6),
      surfaceContainerLow: const Color(0xFFF8F6F1),
      surfaceContainer: const Color(0xFFEFECE5),
      surfaceContainerHigh: const Color(0xFFE7E3DA),
      surfaceContainerHighest: const Color(0xFFDDD8CC),
      outline: const Color(0xFF8C877C),
      outlineVariant: const Color(0xFFD6D0C3),
      onSurface: const Color(0xFF182024),
    );
    if (highContrast) {
      scheme = scheme.copyWith(
        outline: const Color(0xFF4D4840),
        outlineVariant: const Color(0xFF8F8779),
        onSurfaceVariant: const Color(0xFF39352E),
        surfaceContainerLowest: const Color(0xFFFFFEFA),
      );
    }
    return _build(
      scheme,
      accent: accent,
      density: densityById(densityId),
      highContrast: highContrast,
    );
  }

  static ThemeData dark({
    String accentId = 'petrol',
    String densityId = 'standard',
    bool highContrast = false,
  }) {
    final accent = accentById(accentId);
    var scheme = ColorScheme.fromSeed(
      seedColor: accent.seed,
      brightness: Brightness.dark,
      primary: accent.darkPrimary,
      onPrimary: accent.darkOnPrimary,
      surface: const Color(0xFF0F1518),
      surfaceContainerLowest: const Color(0xFF0B1013),
      surfaceContainerLow: const Color(0xFF131A1E),
      surfaceContainer: const Color(0xFF182126),
      surfaceContainerHigh: const Color(0xFF1E2930),
      surfaceContainerHighest: const Color(0xFF27343C),
      outline: const Color(0xFF7C8A8F),
      outlineVariant: const Color(0xFF2B383F),
      onSurface: const Color(0xFFE7EEF0),
    );
    if (highContrast) {
      scheme = scheme.copyWith(
        outline: const Color(0xFFB8C5CA),
        outlineVariant: const Color(0xFF587078),
        onSurface: const Color(0xFFF6FAFB),
        onSurfaceVariant: const Color(0xFFC8D5D9),
        surfaceContainerLowest: const Color(0xFF070B0D),
      );
    }
    return _build(
      scheme,
      accent: accent,
      density: densityById(densityId),
      highContrast: highContrast,
    );
  }

  static ThemeData _build(
    ColorScheme scheme, {
    required DocRadarAccent accent,
    required DocRadarDensity density,
    required bool highContrast,
  }) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'Roboto',
      visualDensity: density.density,
      scaffoldBackgroundColor: scheme.surface,
      focusColor: scheme.primary.withValues(alpha: 0.16),
      hoverColor: scheme.primary.withValues(alpha: 0.05),
    );
    final text = base.textTheme.apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );
    final borderAlpha = highContrast ? 0.95 : 0.7;
    return base.copyWith(
      textTheme: text.copyWith(
        displaySmall: text.displaySmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.6,
        ),
        headlineMedium: text.headlineMedium?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
        headlineSmall: text.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
        titleLarge: text.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: borderAlpha),
          ),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: borderAlpha),
        space: 1,
        thickness: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.error),
        ),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
        hintStyle: TextStyle(
          color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
        ),
        isDense: true,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          side: BorderSide(
            color: highContrast ? scheme.outline : scheme.outlineVariant,
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(40, 40),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: scheme.surfaceContainerLow,
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: borderAlpha),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        labelStyle: text.labelMedium?.copyWith(fontWeight: FontWeight.w500),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: scheme.surfaceContainerLowest,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: scheme.inverseSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: TextStyle(color: scheme.onInverseSurface, fontSize: 12),
        waitDuration: const Duration(milliseconds: 450),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.onSurfaceVariant,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(
          scheme.outline.withValues(alpha: 0.5),
        ),
        radius: const Radius.circular(8),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.primary.withValues(alpha: 0.12),
        circularTrackColor: scheme.primary.withValues(alpha: 0.12),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(
          color: scheme.onInverseSurface,
          fontSize: 14,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        indicatorColor: accent
            .primaryFor(scheme.brightness)
            .withValues(alpha: 0.14),
        selectedIconTheme: IconThemeData(
          color: accent.primaryFor(scheme.brightness),
        ),
        selectedLabelTextStyle: TextStyle(
          color: accent.primaryFor(scheme.brightness),
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
        unselectedLabelTextStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 12,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        indicatorColor: accent
            .primaryFor(scheme.brightness)
            .withValues(alpha: 0.16),
        elevation: 0,
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: accent.primaryFor(scheme.brightness),
        unselectedLabelColor: scheme.onSurfaceVariant,
        indicatorColor: accent.primaryFor(scheme.brightness),
        dividerColor: scheme.outlineVariant.withValues(alpha: borderAlpha),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? scheme.onPrimary
              : scheme.outline,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.surfaceContainerHighest,
        ),
      ),
    );
  }
}
