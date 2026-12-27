import 'dart:convert';

import '../theme/theme_choice.dart';
import 'character_list.dart';
import 'game_definition.dart';

/// Games supported out of the box. Their characters and accent color come
/// from JSON files ([load]); until those are loaded they have none.
abstract final class BuiltinGames {
  static const _genshin = GameDefinition(
    id: 'genshin',
    name: 'Genshin Impact',
    importer: 'GIMI',
    executables: ['GenshinImpact.exe', 'YuanShen.exe'],
    categories: ['character', 'weapon', 'npc', 'enemy', 'ui', 'other'],
  );

  static const _zzz = GameDefinition(
    id: 'zzz',
    name: 'Zenless Zone Zero',
    importer: 'ZZMI',
    executables: ['ZenlessZoneZero.exe'],
    categories: ['agent', 'bangboo', 'npc', 'enemy', 'ui', 'other'],
  );

  static List<GameDefinition> _all = const [_genshin, _zzz];

  static List<GameDefinition> get all => _all;

  /// Reads every game's files (`characters.json`, `game.json`) through
  /// [read], which gets a path inside this package, e.g.
  /// `games/zzz/characters.json`. Call once at
  /// start, before anything uses [all]. Throws [FormatException] on a bad
  /// file.
  static Future<void> load(Future<String> Function(String path) read) async {
    final games = <GameDefinition>[];
    for (final g in const [_genshin, _zzz]) {
      final own = _gameFile(await read('games/${g.id}/game.json'), g.id);
      games.add(
        g.copyWith(
          characters: CharacterList.parse(
            await read('games/${g.id}/characters.json'),
            gameId: g.id,
          ),
          accent: own.accent,
          short: own.short,
        ),
      );
    }
    _all = List.unmodifiable(games);
  }

  /// A `game.json`: `{"format": 1, "game": "zzz", "short": "ZZZ",
  /// "accent": "#EC4899"}`.
  static ({int accent, String? short}) _gameFile(String text, String gameId) {
    final json = jsonDecode(text);
    if (json is! Map || json['format'] != 1 || json['game'] != gameId) {
      throw FormatException('Not the game file of $gameId.');
    }
    return (
      accent:
          ThemeChoice.parseRgb(json['accent']) ??
          (throw FormatException('No accent color for $gameId.')),
      short: json['short'] as String?,
    );
  }

  /// Adds [game] after the built-in ones, or replaces the one with its id.
  /// For games made at run time: the phone's demo has a made-up one.
  static void add(GameDefinition game) {
    _all = List.unmodifiable([
      for (final g in _all)
        if (g.id != game.id) g,
      game,
    ]);
  }

  static GameDefinition? byId(String id) {
    for (final game in all) {
      if (game.id == id) return game;
    }
    return null;
  }
}
