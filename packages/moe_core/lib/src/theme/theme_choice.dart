/// Dark, light, or whatever the device uses.
enum ThemeShade { dark, light, system }

/// Tint of the background surfaces.
enum BackgroundTint { ink, graphite, plum, forest, cocoa }

/// What the user chose for the apps' colors. Both apps draw their theme
/// from it (`moe_ui`), and the PC sends its own to the phone.
///
/// Colors are `0xRRGGBB` here and `#RRGGBB` in JSON.
final class ThemeChoice {
  const ThemeChoice({
    this.shade = ThemeShade.dark,
    this.tint = BackgroundTint.ink,
    this.accents = const {},
  });

  /// Accent of a game that names none.
  static const defaultAccent = 0xEC4899;

  final ThemeShade shade;
  final BackgroundTint tint;

  /// Accent per game id, only for games the user changed.
  final Map<String, int> accents;

  /// The accent of game [gameId], whose own default is [gameAccent].
  int accentFor(String? gameId, int? gameAccent) =>
      accents[gameId] ?? gameAccent ?? defaultAccent;

  ThemeChoice copyWith({
    ThemeShade? shade,
    BackgroundTint? tint,
    Map<String, int>? accents,
  }) => ThemeChoice(
    shade: shade ?? this.shade,
    tint: tint ?? this.tint,
    accents: accents ?? this.accents,
  );

  ThemeChoice withAccent(String gameId, int rgb) =>
      copyWith(accents: {...accents, gameId: rgb & 0xFFFFFF});

  Map<String, Object?> toJson() => {
    'shade': shade.name,
    'tint': tint.name,
    if (accents.isNotEmpty)
      'accents': {
        for (final MapEntry(:key, :value) in accents.entries)
          key: formatRgb(value),
      },
  };

  /// Anything missing or unknown (a newer version's choice, a hand-edited
  /// file) falls back to the default, so a theme never fails to load.
  factory ThemeChoice.fromJson(Object? json) {
    if (json is! Map) return const ThemeChoice();
    final accents = json['accents'];
    return ThemeChoice(
      shade:
          ThemeShade.values.asNameMap()[json['shade']] ??
          const ThemeChoice().shade,
      tint:
          BackgroundTint.values.asNameMap()[json['tint']] ??
          const ThemeChoice().tint,
      accents: {
        if (accents is Map)
          for (final MapEntry(:key, :value) in accents.entries)
            if (key is String) key: ?parseRgb(value),
      },
    );
  }

  /// `#RRGGBB` (the `#` is optional), or null if [text] is not that.
  static int? parseRgb(Object? text) {
    if (text is! String) return null;
    final hex = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(text.trim())?[1];
    return hex == null ? null : int.parse(hex, radix: 16);
  }

  static String formatRgb(int rgb) =>
      '#${(rgb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  @override
  bool operator ==(Object other) =>
      other is ThemeChoice &&
      other.shade == shade &&
      other.tint == tint &&
      other.accents.length == accents.length &&
      accents.entries.every((e) => other.accents[e.key] == e.value);

  @override
  int get hashCode => Object.hash(
    shade,
    tint,
    Object.hashAllUnordered([
      for (final MapEntry(:key, :value) in accents.entries)
        Object.hash(key, value),
    ]),
  );
}
