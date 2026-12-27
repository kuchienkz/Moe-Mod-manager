/// Stands for a character id where the user says: no character.
const unassignedOverride = '-';

/// A playable character (or other skin target) mods can be sorted under.
final class GameCharacter {
  const GameCharacter(this.id, this.name, [this.aliases = const []]);

  /// A character the user adds by [name], with an id made from it
  /// (`Zhu Yuan` -> `zhu_yuan`).
  factory GameCharacter.named(String name) => GameCharacter(
    name
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), '_')
        .replaceAll(RegExp(r'^_+|_+$'), ''),
    name,
  );

  /// Throws [FormatException] without an id and a name.
  factory GameCharacter.fromJson(Object? json) {
    if (json case {'id': final String id, 'name': final String name}
        when id.trim().isNotEmpty && name.trim().isNotEmpty) {
      return GameCharacter(id.trim(), name.trim(), [
        if (json['aliases'] case final List<Object?> aliases)
          for (final a in aliases)
            if (a is String) a,
      ]);
    }
    throw FormatException('Bad character: $json.');
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    if (aliases.isNotEmpty) 'aliases': aliases,
  };

  /// Stable snake_case id, e.g. `zhu_yuan`.
  final String id;

  /// Display name.
  final String name;

  /// Other spellings seen in mod and folder names: given names, in-game
  /// names in other languages, joined forms (`JuFufu`).
  final List<String> aliases;

  Iterable<String> get allNames => [name, ...aliases];
}
