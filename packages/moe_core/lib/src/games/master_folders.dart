import 'game_definition.dart';

/// One folder of a [MasterFolders] list.
final class MasterFolder {
  const MasterFolder(this.id, this.path, {this.characterId});

  /// Stable id: the list may rename a folder (same id, new [path]) or drop
  /// it, and the app follows on disk. Character folders use the character
  /// id.
  final String id;

  /// Relative to the Mods folder, `/`-separated, e.g. `Characters/Ellen`.
  final String path;

  /// The character whose mods go here, if any.
  final String? characterId;

  Map<String, Object?> toJson() => {
    'id': id,
    'path': path,
    if (characterId != null) 'character': characterId,
  };
}

/// The shared, read-only list of folders mods are sorted into for one game
/// (`Characters/<Name>` per character). The app ships a copy built from
/// the character list ([bundled]) and fetches the latest from the project
/// repository (`data/folders/<game>.json`), so new characters get a
/// folder without an app update. The folders are only created when a mod
/// is installed into one. A fetched list replaces the bundled one; when
/// a later list renames or drops a folder (by id), the app renames or
/// removes it on disk ([changesSince]).
final class MasterFolders {
  const MasterFolders({
    required this.gameId,
    this.folders = const [],
    this.updated,
  });

  /// Format of the JSON file; a newer one is ignored.
  static const format = 1;

  /// Parent folder of the character folders.
  static const charactersFolder = 'Characters';

  /// Folder for the mods of the character called [name].
  static String characterFolder(String name) => '$charactersFolder/$name';

  final String gameId;
  final List<MasterFolder> folders;

  /// When the list was last edited, as written in the file.
  final String? updated;

  /// One folder per character of [game].
  factory MasterFolders.bundled(GameDefinition game) => MasterFolders(
    gameId: game.id,
    folders: [
      for (final c in game.characters)
        MasterFolder(c.id, characterFolder(c.name), characterId: c.id),
    ],
  );

  /// Reads a list file. Throws [FormatException] if it is not one for
  /// [gameId], or if a path is unsafe (absolute, `..`, odd characters).
  factory MasterFolders.fromJson(Object? json, {required String gameId}) {
    if (json is! Map) throw const FormatException('Not a folder list.');
    final f = json['format'];
    if (f is! int || f > format) {
      throw FormatException('Unknown folder list format: $f.');
    }
    if (json['game'] != gameId) {
      throw FormatException('Folder list is for ${json['game']}, not $gameId.');
    }
    final list = json['folders'];
    if (list is! List) throw const FormatException('No folders.');
    final folders = <MasterFolder>[];
    final ids = <String>{};
    final paths = <String>{};
    for (final e in list) {
      if (e is! Map) continue;
      final id = e['id'];
      if (id is! String || id.trim().isEmpty || !ids.add(id.trim())) {
        throw FormatException('Missing or repeated folder id: $id.');
      }
      final path = cleanPath(e['path']);
      if (path == null || !paths.add(path.toLowerCase())) {
        throw FormatException('Bad or repeated folder path: ${e['path']}.');
      }
      final c = e['character'];
      folders.add(
        MasterFolder(id.trim(), path, characterId: c is String ? c : null),
      );
    }
    final updated = json['updated'];
    return MasterFolders(
      gameId: gameId,
      folders: folders,
      updated: updated is String ? updated : null,
    );
  }

  Map<String, Object?> toJson() => {
    'format': format,
    'game': gameId,
    'updated': ?updated,
    'folders': [for (final f in folders) f.toJson()],
  };

  /// This list with [other]'s folders added; on the same id [other]'s
  /// entry wins. Sorted by path.
  MasterFolders merge(MasterFolders other) {
    final byId = <String, MasterFolder>{
      for (final f in folders) f.id: f,
      for (final f in other.folders) f.id: f,
    };
    final list = byId.values.toList()
      ..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    return MasterFolders(
      gameId: gameId,
      folders: list,
      updated: other.updated ?? updated,
    );
  }

  /// Character id to its folder.
  Map<String, String> get homes => {
    for (final f in folders) ?f.characterId: f.path,
  };

  List<String> get paths => [for (final f in folders) f.path];

  /// Folder id to path.
  Map<String, String> get byId => {for (final f in folders) f.id: f.path};

  /// What changed since the list [applied] (id to path, as last carried
  /// out on disk): folders whose path changed, and folders dropped.
  FolderChanges changesSince(Map<String, String> applied) {
    final now = byId;
    return FolderChanges(
      renames: [
        for (final e in applied.entries)
          if (now[e.key] case final to? when to != e.value)
            (id: e.key, from: e.value, to: to),
      ],
      removed: [
        for (final e in applied.entries)
          if (!now.containsKey(e.key)) (id: e.key, path: e.value),
      ],
    );
  }

  /// [raw] as a safe relative folder path, or null.
  static String? cleanPath(Object? raw) {
    if (raw is! String) return null;
    final parts = raw
        .replaceAll(r'\', '/')
        .split('/')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.isEmpty || parts.length > 4) return null;
    final bad = RegExp(r'[<>:"|?*\x00-\x1f]');
    for (final s in parts) {
      if (s == '.' || s == '..' || s.endsWith('.') || bad.hasMatch(s)) {
        return null;
      }
      if (s.length > 80) return null;
    }
    return parts.join('/');
  }
}

/// See [MasterFolders.changesSince].
final class FolderChanges {
  const FolderChanges({this.renames = const [], this.removed = const []});

  final List<({String id, String from, String to})> renames;
  final List<({String id, String path})> removed;

  bool get isEmpty => renames.isEmpty && removed.isEmpty;
}
