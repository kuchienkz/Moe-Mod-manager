import 'dart:convert';
import 'dart:io';

import 'profiles.dart';

/// What the user decided about one game's mods, keyed by mod id. Lives in
/// the app data folder, not in mod folders.
final class LibraryUserData {
  const LibraryUserData({
    this.characters = const {},
    this.allowedConflicts = const {},
    this.keptDuplicates = const {},
    this.profiles = const [],
  });

  /// Mod id to character id, or `-` for "no character".
  final Map<String, String> characters;

  /// Conflict pairs the user allowed (see `conflictPairKey`).
  final Set<String> allowedConflicts;

  /// Groups of duplicates the user keeps (see `duplicatesKey`).
  final Set<String> keptDuplicates;

  /// Saved profiles, in the order they were made.
  final List<Profile> profiles;

  LibraryUserData _copy({
    Map<String, String>? characters,
    Set<String>? allowedConflicts,
    Set<String>? keptDuplicates,
    List<Profile>? profiles,
  }) => LibraryUserData(
    characters: characters ?? this.characters,
    allowedConflicts: allowedConflicts ?? this.allowedConflicts,
    keptDuplicates: keptDuplicates ?? this.keptDuplicates,
    profiles: profiles ?? this.profiles,
  );

  Profile? profile(String id) => profiles.where((p) => p.id == id).firstOrNull;

  /// Adds [profile], or replaces the one with its id (in place).
  LibraryUserData withProfile(Profile profile) => _copy(
    profiles: profiles.any((p) => p.id == profile.id)
        ? [for (final p in profiles) p.id == profile.id ? profile : p]
        : [...profiles, profile],
  );

  LibraryUserData withoutProfile(String id) => _copy(
    profiles: [
      for (final p in profiles)
        if (p.id != id) p,
    ],
  );

  LibraryUserData withCharacter(String modId, String? characterOrDash) => _copy(
    characters: {...characters}
      ..remove(modId)
      ..addAll({modId: ?characterOrDash}),
  );

  LibraryUserData withAllowed(String pairKey) =>
      _copy(allowedConflicts: {...allowedConflicts, pairKey});

  LibraryUserData withKeptDuplicates(String key) =>
      _copy(keptDuplicates: {...keptDuplicates, key});

  Map<String, Object?> toJson() => {
    'v': 1,
    'characters': characters,
    'allowedConflicts': allowedConflicts.toList()..sort(),
    if (keptDuplicates.isNotEmpty)
      'keptDuplicates': keptDuplicates.toList()..sort(),
    'profiles': [for (final p in profiles) p.toJson()],
  };

  factory LibraryUserData.fromJson(Map<String, Object?> json) =>
      LibraryUserData(
        characters: {
          for (final MapEntry(:key, :value)
              in ((json['characters'] as Map<String, Object?>?) ?? const {})
                  .entries)
            if (value is String) key: value,
        },
        allowedConflicts: {
          for (final v in (json['allowedConflicts'] as List?) ?? const [])
            if (v is String) v,
        },
        keptDuplicates: {
          for (final v in (json['keptDuplicates'] as List?) ?? const [])
            if (v is String) v,
        },
        profiles: [
          for (final p in (json['profiles'] as List?) ?? const [])
            if (p is Map<String, Object?>) ?_tryProfile(p),
        ],
      );

  static Profile? _tryProfile(Map<String, Object?> json) {
    try {
      return Profile.fromJson(json);
    } catch (_) {
      return null; // Broken entry: skip it, keep the rest.
    }
  }

  static Future<LibraryUserData> load(File file) async {
    if (!await file.exists()) return const LibraryUserData();
    try {
      return LibraryUserData.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, Object?>,
      );
    } on FormatException {
      return const LibraryUserData();
    }
  }

  Future<void> save(File file) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(toJson()),
      flush: true,
    );
    await tmp.rename(file.path);
  }
}
