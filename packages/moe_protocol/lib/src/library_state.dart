import 'package:moe_core/moe_core.dart';

import 'downloads.dart';

/// Two active mods that replace the same parts.
typedef ConflictPair = (String a, String b);

/// Mods that are copies (`exact`) or versions (`version`) of each other.
typedef DuplicateSet = ({String kind, List<String> modIds});

/// A saved set of mod states, as the phone sees it (the switches stay on
/// the PC).
final class ProfileSummary {
  const ProfileSummary({
    required this.id,
    required this.name,
    required this.modCount,
    this.auto = false,
  });

  final String id;
  final String name;

  /// Mods it sets.
  final int modCount;

  /// Saved by the app (before "turn all off"), not by the user.
  final bool auto;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'modCount': modCount,
    if (auto) 'auto': true,
  };

  factory ProfileSummary.fromJson(Map<String, Object?> json) => ProfileSummary(
    id: json['id']! as String,
    name: json['name']! as String,
    modCount: json['modCount']! as int,
    auto: (json['auto'] as bool?) ?? false,
  );
}

enum RemoteInstallState {
  /// The PC is downloading the file.
  downloading,

  /// Unpacking and checking.
  installing,

  /// Waiting for the user at the PC (setting, or something to decide).
  waiting,

  /// Installed.
  done,

  failed,
}

/// An install the phone asked for ([InstallFromSource]), as the PC runs it.
final class RemoteInstall {
  const RemoteInstall({
    required this.id,
    required this.sourceId,
    required this.itemId,
    required this.title,
    required this.state,
    this.progress,
    this.message,
    this.detail,
    this.modIds = const [],
  });

  /// The command's id.
  final String id;
  final String sourceId;
  final String itemId;
  final String title;
  final RemoteInstallState state;

  /// Download progress, 0 to 100, while downloading.
  final int? progress;

  /// Why it waits or failed, or what was installed.
  final String? message;

  /// The PC's full error report (`ErrorReport.toJson`) when it failed,
  /// for "Copy detail" on the phone.
  final Map<String, Object?>? detail;

  /// The mods it installed, once done (empty for older PCs, or when
  /// nothing new went in).
  final List<String> modIds;

  Map<String, Object?> toJson() => {
    'id': id,
    'sourceId': sourceId,
    'itemId': itemId,
    'title': title,
    'state': state.name,
    'progress': ?progress,
    'message': ?message,
    'detail': ?detail,
    if (modIds.isNotEmpty) 'modIds': modIds,
  };

  factory RemoteInstall.fromJson(Map<String, Object?> json) => RemoteInstall(
    id: json['id']! as String,
    sourceId: json['sourceId']! as String,
    itemId: json['itemId']! as String,
    title: json['title']! as String,
    state:
        RemoteInstallState.values.asNameMap()[json['state']] ??
        RemoteInstallState.failed,
    progress: json['progress'] as int?,
    message: json['message'] as String?,
    detail: (json['detail'] as Map?)?.cast<String, Object?>(),
    modIds: [
      for (final id in json['modIds'] as List? ?? const [])
        if (id is String) id,
    ],
  );
}

/// One game's library as the phone mirrors it.
final class GameState {
  const GameState({
    required this.gameId,
    this.mods = const [],
    this.conflicts = const [],
    this.duplicates = const [],
    this.profiles = const [],
    this.installs = const [],
    this.characters = const [],
    this.running = false,
    this.downloads = const [],
  });

  final String gameId;
  final List<ModSummary> mods;
  final List<ConflictPair> conflicts;
  final List<DuplicateSet> duplicates;
  final List<ProfileSummary> profiles;

  /// Installs the phone asked for, recent first.
  final List<RemoteInstall> installs;

  /// The PC's character list, the user's own included. Empty from a PC
  /// that does not send it.
  final List<GameCharacter> characters;

  /// The game is running on the PC.
  final bool running;

  /// The PC's downloads for this game, from either side: the queue, then
  /// the history, newest first. Empty from an older PC.
  final List<DownloadInfo> downloads;

  Map<String, Object?> toJson() => {
    'gameId': gameId,
    if (running) 'running': true,
    'mods': [for (final m in mods) m.toJson()],
    'conflicts': _conflictsJson(conflicts),
    'duplicates': _duplicatesJson(duplicates),
    'profiles': _profilesJson(profiles),
    'installs': _installsJson(installs),
    'characters': _charactersJson(characters),
    if (downloads.isNotEmpty) 'downloads': _downloadsJson(downloads),
  };

  factory GameState.fromJson(Map<String, Object?> json) => GameState(
    gameId: json['gameId']! as String,
    mods: [
      for (final m in json['mods']! as List)
        ModSummary.fromJson(m as Map<String, Object?>),
    ],
    conflicts: _conflictsFrom(json['conflicts']),
    duplicates: _duplicatesFrom(json['duplicates']),
    profiles: _profilesFrom(json['profiles']),
    installs: _installsFrom(json['installs']),
    characters: _charactersFrom(json['characters']),
    running: (json['running'] as bool?) ?? false,
    downloads: _downloadsFrom(json['downloads']),
  );

  /// What changed from [old] to this. Mods are compared by their JSON, so
  /// any visible change is sent.
  GamePatch diffFrom(GameState? old) {
    final before = {
      for (final m in old?.mods ?? const <ModSummary>[]) m.id: m.toJson(),
    };
    final now = {for (final m in mods) m.id};
    final upsert = [
      for (final m in mods)
        if (!_sameJson(before[m.id], m.toJson())) m,
    ];
    final remove = [
      for (final id in before.keys)
        if (!now.contains(id)) id,
    ];
    final oldOrder = old?.mods.map((m) => m.id).toList() ?? const [];
    final order = mods.map((m) => m.id).toList();
    return GamePatch(
      gameId: gameId,
      upsert: upsert,
      remove: remove,
      order: _sameJson(oldOrder, order) ? null : order,
      conflicts:
          _sameJson(
            _conflictsJson(old?.conflicts ?? const []),
            _conflictsJson(conflicts),
          )
          ? null
          : conflicts,
      duplicates:
          _sameJson(
            _duplicatesJson(old?.duplicates ?? const []),
            _duplicatesJson(duplicates),
          )
          ? null
          : duplicates,
      profiles:
          _sameJson(
            _profilesJson(old?.profiles ?? const []),
            _profilesJson(profiles),
          )
          ? null
          : profiles,
      installs:
          _sameJson(
            _installsJson(old?.installs ?? const []),
            _installsJson(installs),
          )
          ? null
          : installs,
      characters:
          _sameJson(
            _charactersJson(old?.characters ?? const []),
            _charactersJson(characters),
          )
          ? null
          : characters,
      running: running == (old?.running ?? false) ? null : running,
      downloads:
          _sameJson(
            _downloadsJson(old?.downloads ?? const []),
            _downloadsJson(downloads),
          )
          ? null
          : downloads,
    );
  }

  GameState apply(GamePatch patch) {
    final byId = {for (final m in mods) m.id: m};
    for (final id in patch.remove) {
      byId.remove(id);
    }
    for (final m in patch.upsert) {
      byId[m.id] = m;
    }
    final order = patch.order ?? [for (final m in mods) m.id];
    final seen = <String>{};
    final list = [
      for (final id in order)
        if (byId[id] case final m? when seen.add(id)) m,
      // Anything new not in the order goes last.
      for (final m in byId.values)
        if (!seen.contains(m.id)) m,
    ];
    return GameState(
      gameId: gameId,
      mods: list,
      conflicts: patch.conflicts ?? conflicts,
      duplicates: patch.duplicates ?? duplicates,
      profiles: patch.profiles ?? profiles,
      installs: patch.installs ?? installs,
      characters: patch.characters ?? characters,
      running: patch.running ?? running,
      downloads: patch.downloads ?? downloads,
    );
  }
}

/// Changes to one game. Null lists mean "unchanged".
final class GamePatch {
  const GamePatch({
    required this.gameId,
    this.upsert = const [],
    this.remove = const [],
    this.order,
    this.conflicts,
    this.duplicates,
    this.profiles,
    this.installs,
    this.characters,
    this.running,
    this.downloads,
  });

  final String gameId;
  final List<ModSummary> upsert;
  final List<String> remove;

  /// Mod ids in display order, when it changed.
  final List<String>? order;
  final List<ConflictPair>? conflicts;
  final List<DuplicateSet>? duplicates;
  final List<ProfileSummary>? profiles;
  final List<RemoteInstall>? installs;
  final List<GameCharacter>? characters;

  /// Whether the game runs, when it changed.
  final bool? running;
  final List<DownloadInfo>? downloads;

  bool get isEmpty =>
      upsert.isEmpty &&
      remove.isEmpty &&
      order == null &&
      conflicts == null &&
      duplicates == null &&
      profiles == null &&
      installs == null &&
      characters == null &&
      running == null &&
      downloads == null;

  Map<String, Object?> toJson() => {
    'gameId': gameId,
    if (upsert.isNotEmpty) 'upsert': [for (final m in upsert) m.toJson()],
    if (remove.isNotEmpty) 'remove': remove,
    'order': ?order,
    if (conflicts != null) 'conflicts': _conflictsJson(conflicts!),
    if (duplicates != null) 'duplicates': _duplicatesJson(duplicates!),
    if (profiles != null) 'profiles': _profilesJson(profiles!),
    if (installs != null) 'installs': _installsJson(installs!),
    if (characters != null) 'characters': _charactersJson(characters!),
    'running': ?running,
    if (downloads != null) 'downloads': _downloadsJson(downloads!),
  };

  factory GamePatch.fromJson(Map<String, Object?> json) => GamePatch(
    gameId: json['gameId']! as String,
    upsert: [
      for (final m in (json['upsert'] as List?) ?? const [])
        ModSummary.fromJson(m as Map<String, Object?>),
    ],
    remove: [...((json['remove'] as List?) ?? const []).cast<String>()],
    order: (json['order'] as List?)?.cast<String>(),
    conflicts: json.containsKey('conflicts')
        ? _conflictsFrom(json['conflicts'])
        : null,
    duplicates: json.containsKey('duplicates')
        ? _duplicatesFrom(json['duplicates'])
        : null,
    profiles: json.containsKey('profiles')
        ? _profilesFrom(json['profiles'])
        : null,
    installs: json.containsKey('installs')
        ? _installsFrom(json['installs'])
        : null,
    characters: json.containsKey('characters')
        ? _charactersFrom(json['characters'])
        : null,
    running: json['running'] as bool?,
    downloads: json.containsKey('downloads')
        ? _downloadsFrom(json['downloads'])
        : null,
  );
}

/// Everything the phone mirrors, at desktop revision [rev].
final class LibrarySnapshot {
  const LibrarySnapshot({required this.rev, required this.games, this.theme});

  final int rev;
  final Map<String, GameState> games;

  /// The PC's colors, for a phone that matches them. Null from an older
  /// PC.
  final ThemeChoice? theme;

  Map<String, Object?> toJson() => {
    'rev': rev,
    'games': [for (final g in games.values) g.toJson()],
    if (theme != null) 'theme': theme!.toJson(),
  };

  factory LibrarySnapshot.fromJson(Map<String, Object?> json) =>
      LibrarySnapshot(
        rev: json['rev']! as int,
        games: {
          for (final g in json['games']! as List)
            (g as Map<String, Object?>)['gameId']! as String:
                GameState.fromJson(g),
        },
        theme: _themeFrom(json['theme']),
      );

  /// Changes from [old] to this, or null if nothing changed.
  LibraryPatch? diffFrom(LibrarySnapshot old) {
    final patches = <GamePatch>[
      for (final g in games.values)
        if (g.diffFrom(old.games[g.gameId]) case final p when !p.isEmpty) p,
    ];
    final removed = [
      for (final id in old.games.keys)
        if (!games.containsKey(id)) id,
    ];
    final newTheme = theme == old.theme ? null : theme;
    if (patches.isEmpty && removed.isEmpty && newTheme == null) return null;
    return LibraryPatch(
      fromRev: old.rev,
      toRev: rev,
      games: patches,
      removedGames: removed,
      theme: newTheme,
    );
  }

  /// Applies [patch]. Throws [StateError] if it does not start at [rev].
  LibrarySnapshot apply(LibraryPatch patch) {
    if (patch.fromRev != rev) {
      throw StateError('Patch from ${patch.fromRev}, mirror at $rev');
    }
    final next = {...games}
      ..removeWhere((k, _) => patch.removedGames.contains(k));
    for (final p in patch.games) {
      next[p.gameId] = (next[p.gameId] ?? GameState(gameId: p.gameId)).apply(p);
    }
    return LibrarySnapshot(
      rev: patch.toRev,
      games: next,
      theme: patch.theme ?? theme,
    );
  }
}

final class LibraryPatch {
  const LibraryPatch({
    required this.fromRev,
    required this.toRev,
    this.games = const [],
    this.removedGames = const [],
    this.theme,
  });

  final int fromRev;
  final int toRev;
  final List<GamePatch> games;
  final List<String> removedGames;

  /// The PC's colors, when they changed.
  final ThemeChoice? theme;

  Map<String, Object?> toJson() => {
    'fromRev': fromRev,
    'toRev': toRev,
    'games': [for (final g in games) g.toJson()],
    if (removedGames.isNotEmpty) 'removedGames': removedGames,
    if (theme != null) 'theme': theme!.toJson(),
  };

  factory LibraryPatch.fromJson(Map<String, Object?> json) => LibraryPatch(
    fromRev: json['fromRev']! as int,
    toRev: json['toRev']! as int,
    games: [
      for (final g in (json['games'] as List?) ?? const [])
        GamePatch.fromJson(g as Map<String, Object?>),
    ],
    removedGames: [
      ...((json['removedGames'] as List?) ?? const []).cast<String>(),
    ],
    theme: _themeFrom(json['theme']),
  );
}

ThemeChoice? _themeFrom(Object? json) =>
    json == null ? null : ThemeChoice.fromJson(json);

List<Object?> _conflictsJson(List<ConflictPair> c) => [
  for (final (a, b) in c) [a, b],
];

List<ConflictPair> _conflictsFrom(Object? json) => [
  for (final pair in (json as List?) ?? const [])
    ((pair as List)[0] as String, pair[1] as String),
];

List<Object?> _duplicatesJson(List<DuplicateSet> d) => [
  for (final s in d) {'kind': s.kind, 'ids': s.modIds},
];

List<DuplicateSet> _duplicatesFrom(Object? json) => [
  for (final s in (json as List?) ?? const [])
    (
      kind: (s as Map)['kind'] as String,
      modIds: [...(s['ids'] as List).cast<String>()],
    ),
];

List<Object?> _profilesJson(List<ProfileSummary> p) => [
  for (final x in p) x.toJson(),
];

List<ProfileSummary> _profilesFrom(Object? json) => [
  for (final x in (json as List?) ?? const [])
    ProfileSummary.fromJson((x as Map).cast<String, Object?>()),
];

List<Object?> _installsJson(List<RemoteInstall> i) => [
  for (final x in i) x.toJson(),
];

List<RemoteInstall> _installsFrom(Object? json) => [
  for (final x in (json as List?) ?? const [])
    RemoteInstall.fromJson((x as Map).cast<String, Object?>()),
];

List<Object?> _charactersJson(List<GameCharacter> c) => [
  for (final x in c) x.toJson(),
];

List<GameCharacter> _charactersFrom(Object? json) => [
  for (final x in (json as List?) ?? const []) GameCharacter.fromJson(x),
];

List<Object?> _downloadsJson(List<DownloadInfo> d) => [
  for (final x in d) x.toJson(),
];

List<DownloadInfo> _downloadsFrom(Object? json) => [
  for (final x in (json as List?) ?? const [])
    DownloadInfo.fromJson((x as Map).cast<String, Object?>()),
];

bool _sameJson(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !_sameJson(a[k], b[k])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
