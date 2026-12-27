import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';

import 'moe_colors.dart';

/// What both apps give to `MaterialApp`.
extension ThemeChoiceUi on ThemeChoice {
  ThemeMode get themeMode => switch (shade) {
    ThemeShade.dark => ThemeMode.dark,
    ThemeShade.light => ThemeMode.light,
    ThemeShade.system => ThemeMode.system,
  };

  /// The accent the user chose for [game], before it is fitted to the
  /// background.
  Color accentOf(GameDefinition? game) =>
      Color(0xFF000000 | accentFor(game?.id, game?.accent));

  MoeColors colors(Brightness brightness, GameDefinition? game) =>
      MoeColors.from(
        brightness: brightness,
        tint: tint,
        accent: accentOf(game),
      );

  ThemeData theme(Brightness brightness, GameDefinition? game) =>
      moeTheme(colors(brightness, game));
}

/// The look both apps share, drawn with [c].
ThemeData moeTheme(MoeColors c) {
  final scheme = ColorScheme(
    brightness: c.brightness,
    primary: c.accent,
    onPrimary: c.onAccent,
    primaryContainer: c.soft(c.accent),
    onPrimaryContainer: c.text,
    // Tonal buttons and selected chips: quiet, not a second accent.
    secondary: c.sub,
    onSecondary: c.bg,
    secondaryContainer: c.raised,
    onSecondaryContainer: c.text,
    // News: updates, waiting changes.
    tertiary: c.info,
    onTertiary: c.bg,
    tertiaryContainer: c.soft(c.info),
    onTertiaryContainer: c.text,
    error: c.error,
    onError: c.bg,
    errorContainer: c.soft(c.error),
    onErrorContainer: c.text,
    surface: c.bg,
    onSurface: c.text,
    onSurfaceVariant: c.sub,
    surfaceDim: c.rail,
    surfaceBright: c.raised,
    surfaceContainerLowest: c.rail,
    surfaceContainerLow: c.card,
    surfaceContainer: c.card,
    surfaceContainerHigh: c.card,
    surfaceContainerHighest: c.raised,
    // Field borders and quiet icons.
    outline: MoeColors.fit(c.track, c.card, 3),
    outlineVariant: c.line,
    inverseSurface: c.toast,
    onInverseSurface: c.onToast,
    inversePrimary: c.toastLink,
    surfaceTint: Colors.transparent,
  );
  RoundedRectangleBorder rounded(double r, [BorderSide side = .none]) =>
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(r),
        side: side,
      );
  final button = rounded(12);

  return ThemeData(
    colorScheme: scheme,
    extensions: [c],
    // Bundled, so both apps and the browser show the same letters.
    fontFamily: 'Inter',
    package: 'moe_ui',
    scaffoldBackgroundColor: c.bg,
    appBarTheme: AppBarThemeData(
      backgroundColor: c.bg,
      foregroundColor: c.text,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'packages/moe_ui/Inter',
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: c.text,
      ),
    ),
    badgeTheme: BadgeThemeData(
      backgroundColor: c.accent,
      textColor: c.onAccent,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.rail,
      indicatorColor: c.raised,
      indicatorShape: button,
      selectedIconTheme: IconThemeData(color: c.text),
      unselectedIconTheme: IconThemeData(color: c.sub),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: c.text,
      unselectedLabelColor: c.sub,
      dividerColor: c.line,
    ),
    cardTheme: CardThemeData(color: c.card, elevation: 0, shape: rounded(16)),
    dialogTheme: DialogThemeData(
      backgroundColor: c.card,
      shape: rounded(20, BorderSide(color: c.line)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.card,
      modalBackgroundColor: c.card,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.card,
      shape: rounded(12, BorderSide(color: c.line)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: button),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: button,
        foregroundColor: c.text,
        side: BorderSide(color: scheme.outline),
      ),
    ),
    // The accent is only fit for shapes (3:1), not for small text.
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: button, foregroundColor: c.text),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: button,
        foregroundColor: c.sub,
        selectedForegroundColor: c.text,
        selectedBackgroundColor: c.raised,
        side: BorderSide(color: scheme.outline),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: rounded(10, BorderSide(color: c.line)),
      checkmarkColor: c.text,
      iconTheme: IconThemeData(color: c.sub, size: 18),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      hintStyle: TextStyle(color: c.sub),
      floatingLabelStyle: TextStyle(color: c.sub),
    ),
    switchTheme: SwitchThemeData(
      trackColor: .resolveWith(
        (s) => s.contains(WidgetState.disabled)
            ? null
            : s.contains(WidgetState.selected)
            ? c.accent
            : c.track,
      ),
      thumbColor: .resolveWith(
        (s) => s.contains(WidgetState.disabled)
            ? null
            : s.contains(WidgetState.selected)
            ? c.onAccent
            : c.knob,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    dividerTheme: DividerThemeData(color: c.line),
  );
}
