import 'ids.dart';
import 'library_mod.dart';

/// A saved set of mod states for one game.
final class Profile {
  const Profile({
    required this.id,
    required this.name,
    required this.mods,
    required this.savedAt,
    this.auto = false,
  });

  /// Id of the profile saved before "Turn all off" (one, replaced each
  /// time).
  static const autoId = 'auto-before-all-off';

  /// The current states of [mods].
  factory Profile.capture(
    List<LibraryMod> mods, {
    required String name,
    String? id,
    bool auto = false,
  }) => Profile(
    id: id ?? newUuid(),
    name: name,
    mods: {for (final m in mods) m.id: m.enabled},
    savedAt: DateTime.now(),
    auto: auto,
  );

  final String id;
  final String name;

  /// Mod id to enabled.
  final Map<String, bool> mods;
  final DateTime savedAt;

  /// Saved by the app, not the user.
  final bool auto;

  /// What applying this to [library] changes. Mods it does not know (newer
  /// than the profile) and mods gone from the library are left alone.
  List<({LibraryMod mod, bool enabled})> changesFor(List<LibraryMod> library) =>
      [
        for (final m in library)
          if (mods[m.id] case final want? when want != m.enabled)
            (mod: m, enabled: want),
      ];

  Profile renamed(String name) =>
      Profile(id: id, name: name, mods: mods, savedAt: savedAt, auto: auto);

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'mods': mods,
    'savedAt': savedAt.toUtc().toIso8601String(),
    if (auto) 'auto': true,
  };

  factory Profile.fromJson(Map<String, Object?> json) => Profile(
    id: json['id']! as String,
    name: json['name']! as String,
    mods: {
      for (final MapEntry(:key, :value)
          in (json['mods']! as Map<String, Object?>).entries)
        if (value is bool) key: value,
    },
    savedAt: DateTime.parse(json['savedAt']! as String),
    auto: (json['auto'] as bool?) ?? false,
  );
}
