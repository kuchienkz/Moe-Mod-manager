import 'dart:convert';

import 'game_character.dart';

/// Reads and writes `characters.json`, a game's character list:
///
///     {"format": 1, "game": "zzz", "characters": [
///       {"id": "ellen", "name": "Ellen", "aliases": ["Ellen Joe"]}
///     ]}
///
/// The shipped lists (`games/<id>/characters.json` in this package) and the
/// user's own (`characters-<id>.json` in the app data folder) share the
/// format.
abstract final class CharacterList {
  /// A file with a newer format is refused.
  static const format = 1;

  /// Throws [FormatException] if [text] is not a list for [gameId].
  static List<GameCharacter> parse(String text, {required String gameId}) {
    final json = jsonDecode(text);
    if (json is! Map) throw const FormatException('Not a character list.');
    final f = json['format'];
    if (f is! int || f > format) {
      throw FormatException('Unknown character list format: $f.');
    }
    if (json['game'] != gameId) {
      throw FormatException(
        'Character list is for ${json['game']}, not $gameId.',
      );
    }
    final list = json['characters'];
    if (list is! List) throw const FormatException('No characters.');
    final ids = <String>{};
    final characters = [for (final e in list) GameCharacter.fromJson(e)];
    for (final c in characters) {
      if (!ids.add(c.id)) throw FormatException('Repeated character: ${c.id}.');
    }
    return characters;
  }

  /// One character per line, easy to read and to edit by hand.
  static String encode(
    Iterable<GameCharacter> characters, {
    required String gameId,
  }) {
    final lines = [for (final c in characters) '    ${jsonEncode(c)}'];
    return '{\n'
        '  "format": $format,\n'
        '  "game": ${jsonEncode(gameId)},\n'
        '  "characters": [\n${lines.join(',\n')}\n  ]\n'
        '}\n';
  }
}
