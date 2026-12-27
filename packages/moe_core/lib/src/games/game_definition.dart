import 'character_matcher.dart';
import '../mods/mod_folder_name.dart';
import 'game_character.dart';
import 'master_folders.dart';
import '../theme/theme_choice.dart';

/// A 3DMigoto-based game the manager supports.
///
/// Game support is data, not code: adding a game means adding a definition,
/// never a new code path. There is no hash database, by design:
/// game updates change hashes, so a shipped list would go stale.
final class GameDefinition {
  const GameDefinition({
    required this.id,
    required this.name,
    required this.importer,
    required this.executables,
    required this.categories,
    this.characters = const [],
    this.accent,
    String? short,
  }) : short = short ?? importer;

  /// Stable short id used in storage and on the wire, e.g. `zzz`.
  final String id;

  /// Display name.
  final String name;

  /// A few letters for small places, e.g. `ZZZ`.
  final String short;

  /// XXMI importer folder name, e.g. `ZZMI`. The default Mods folder is
  /// `<XXMI root>/<importer>/Mods`.
  final String importer;

  /// Process names used to detect that the game is running.
  final List<String> executables;

  /// Category ids mods can be sorted into. `other` is always last.
  final List<String> categories;

  /// Characters mods are sorted under.
  final List<GameCharacter> characters;

  /// The game's own accent color, `0xRRGGBB`. The user can pick another
  /// ([ThemeChoice.accents]).
  final int? accent;

  GameCharacter? characterById(String id) {
    for (final c in characters) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Name to show for a character id. An id not in the list (e.g. one the
  /// user has since removed) is turned into words.
  String characterName(String id) =>
      characterById(id)?.name ??
      [
        for (final w in id.split('_'))
          if (w.isNotEmpty) w[0].toUpperCase() + w.substring(1),
      ].join(' ');

  /// The character that goes by [name] (or an alias), ignoring case, spaces
  /// and punctuation.
  GameCharacter? characterNamed(String name) {
    final key = CharacterMatcher.normalize(name);
    if (key.isEmpty) return null;
    for (final c in characters) {
      if (c.allNames.any((n) => CharacterMatcher.normalize(n) == key)) return c;
    }
    return null;
  }

  /// Why [name] cannot be a new character of this game, or null if it can.
  String? newCharacterProblem(String name) {
    if (CharacterMatcher.normalize(name).length < 2) {
      // Mods are sorted by these, so a name needs some.
      return 'Use at least two letters or numbers.';
    }
    if (name.contains(RegExp(r'[/\\]')) ||
        MasterFolders.cleanPath(MasterFolders.characterFolder(name)) == null) {
      return 'This is also a folder name: use letters, numbers and spaces.';
    }
    if (ModFolderName.isDisabled(name)) {
      return 'Names starting with DISABLED turn the mods inside off.';
    }
    final known =
        characterNamed(name) ?? characterById(GameCharacter.named(name).id);
    return known == null ? null : 'Already in the list: ${known.name}.';
  }

  GameDefinition copyWith({
    List<GameCharacter>? characters,
    int? accent,
    String? short,
  }) => GameDefinition(
    id: id,
    name: name,
    short: short ?? this.short,
    importer: importer,
    executables: executables,
    categories: categories,
    characters: characters ?? this.characters,
    accent: accent ?? this.accent,
  );

  /// This game with the user's own characters. One with the id of a shipped
  /// character replaces it; one that a shipped character already covers by
  /// name is left out, so a later shipped list takes over.
  GameDefinition withCharacters(List<GameCharacter> own) {
    if (own.isEmpty) return this;
    final ownIds = {for (final c in own) c.id};
    return copyWith(
      characters: [
        for (final c in characters)
          if (!ownIds.contains(c.id)) c,
        for (final c in own)
          if (characterById(c.id) != null || characterNamed(c.name) == null) c,
      ],
    );
  }
}
