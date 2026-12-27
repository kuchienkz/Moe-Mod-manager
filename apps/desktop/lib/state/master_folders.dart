import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:path/path.dart' as p;

import 'game_library.dart';
import 'settings.dart';

/// Where the shared folder lists live: `data/folders/<game>.json` in the
/// project repository.
Uri masterFoldersUrl(String gameId) => Uri.parse(
  'https://raw.githubusercontent.com/kuchienkz/Moe-Mod-manager/main/'
  'data/folders/$gameId.json',
);

/// Shared folder list for one game: the last fetched one (cached in the
/// app data folder), else the bundled copy. Fetched again when the cache
/// is a day old, checked every few hours while the app runs.
final masterFoldersProvider =
    NotifierProvider.family<MasterFoldersController, MasterFolders, String>(
      MasterFoldersController.new,
    );

class MasterFoldersController extends Notifier<MasterFolders> {
  MasterFoldersController(this.gameId);

  final String gameId;

  static const maxAge = Duration(hours: 24);
  static const _checkEvery = Duration(hours: 3);
  static const _maxBytes = 512 << 10;

  /// Tests set this to skip the network.
  @visibleForTesting
  static bool fetchEnabled = true;

  DateTime? _fetchedAt;
  bool _fetching = false;

  MasterFolders get _bundled {
    final game = BuiltinGames.byId(gameId);
    return game == null
        ? MasterFolders(gameId: gameId)
        : MasterFolders.bundled(game);
  }

  @override
  MasterFolders build() {
    final timer = Timer.periodic(_checkEvery, (_) => unawaited(refresh()));
    ref.onDispose(timer.cancel);
    Future.microtask(() async {
      await _loadCache();
      if (ref.mounted) await refresh();
    });
    return _bundled;
  }

  /// Sets the list as if it had been fetched.
  @visibleForTesting
  void debugSet(MasterFolders list) => state = list;

  Future<File> _cacheFile() async {
    final dir = await ref.read(appDataDirProvider.future);
    return File(p.join(dir.path, 'folders-$gameId.json'));
  }

  Future<void> _loadCache() async {
    try {
      final file = await _cacheFile();
      if (!await file.exists()) return;
      final json = jsonDecode(await file.readAsString());
      final list = MasterFolders.fromJson(json, gameId: gameId);
      _fetchedAt = await file.lastModified();
      if (ref.mounted) state = list;
    } on Object catch (e) {
      debugPrint('Folder list cache for $gameId: $e');
    }
  }

  /// Fetches the list if the cached one is older than [maxAge], or always
  /// with [force]. Failures keep the current list.
  Future<void> refresh({bool force = false}) async {
    if (!fetchEnabled || _fetching) return;
    final at = _fetchedAt;
    if (!force && at != null && DateTime.now().difference(at) < maxAge) {
      return;
    }
    _fetching = true;
    final client = HttpClient()
      ..userAgent = 'MoeModManager/0.1 (desktop)'
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(masterFoldersUrl(gameId));
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        await res.drain<void>();
        throw HttpException('HTTP ${res.statusCode}');
      }
      final bytes = <int>[];
      await for (final chunk in res) {
        bytes.addAll(chunk);
        if (bytes.length > _maxBytes) throw const FormatException('Too big.');
      }
      final text = utf8.decode(bytes);
      final list = MasterFolders.fromJson(jsonDecode(text), gameId: gameId);
      final file = await _cacheFile();
      await file.writeAsString(text, flush: true);
      _fetchedAt = DateTime.now();
      if (ref.mounted) state = list;
    } on Object catch (e) {
      // Offline or a bad file: the bundled and cached lists still work.
      debugPrint('Folder list for $gameId: $e');
    } finally {
      client.close(force: true);
      _fetching = false;
    }
  }
}

/// A folder the shared list dropped that still has files: removed only
/// when the user says so.
final class DroppedFolder {
  const DroppedFolder({
    required this.id,
    required this.path,
    required this.mods,
  });

  final String id;
  final String path;

  /// Mods inside it.
  final int mods;
}

final folderSyncProvider =
    NotifierProvider.family<FolderSyncController, List<DroppedFolder>, String>(
      FolderSyncController.new,
    );

/// Carries out changes of the shared folder list in one game's Mods
/// folder. The list as last carried out is kept in the app data folder
/// (`folders-<game>-applied.json`, with the Mods folder it was for). A
/// renamed folder (same id, new path) is renamed on disk as an undoable
/// op; a dropped one is deleted if empty, else it waits here for the
/// user ([remove] or [keep]).
class FolderSyncController extends Notifier<List<DroppedFolder>> {
  FolderSyncController(this.gameId);

  final String gameId;
  bool _busy = false;
  bool _again = false;

  /// The Mods folder the last scan-triggered sync was for.
  String? _syncedRoot;

  @override
  List<DroppedFolder> build() {
    ref.listen(masterFoldersProvider(gameId), (_, _) => unawaited(sync()));
    ref.listen(gameLibraryProvider(gameId), (prev, next) {
      final scanned = next.scannedAt != null && !next.scanning;
      if (scanned && next.modsRoot != _syncedRoot) {
        _syncedRoot = next.modsRoot;
        unawaited(sync());
      } else if (scanned && state.isNotEmpty) {
        // Mods moved in or out: refresh the counts.
        state = [
          for (final d in state)
            DroppedFolder(id: d.id, path: d.path, mods: _modsIn(d.path)),
        ];
      }
    });
    Future.microtask(() {
      if (ref.mounted) unawaited(sync());
    });
    return const [];
  }

  Future<File> _appliedFile() async {
    final dir = await ref.read(appDataDirProvider.future);
    return File(p.join(dir.path, 'folders-$gameId-applied.json'));
  }

  Future<({String root, Map<String, String> folders})?> _loadApplied() async {
    try {
      final f = await _appliedFile();
      if (!await f.exists()) return null;
      final json = jsonDecode(await f.readAsString());
      if (json is! Map || json['root'] is! String || json['folders'] is! Map) {
        return null;
      }
      return (
        root: json['root'] as String,
        folders: {
          for (final e in (json['folders'] as Map).entries)
            if (e.key is String && e.value is String)
              e.key as String: e.value as String,
        },
      );
    } on Object {
      return null;
    }
  }

  Future<void> _saveApplied(String root, Map<String, String> folders) async {
    final f = await _appliedFile();
    await f.writeAsString(
      jsonEncode({'root': root, 'folders': folders}),
      flush: true,
    );
  }

  int _modsIn(String path) {
    final prefix = '${path.toLowerCase()}/';
    return ref
        .read(gameLibraryProvider(gameId))
        .mods
        .where((m) => m.relativePath.toLowerCase().startsWith(prefix))
        .length;
  }

  String _abs(String root, String rel) => p.joinAll([root, ...rel.split('/')]);

  /// Compares the list with the one last carried out and acts on the
  /// difference.
  Future<void> sync() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        await _sync();
      } while (_again && ref.mounted);
    } catch (e) {
      debugPrint('Folder sync for $gameId: $e');
    } finally {
      _busy = false;
    }
  }

  Future<void> _sync() async {
    final lib = ref.read(gameLibraryProvider(gameId));
    final root = lib.modsRoot;
    if (root == null || lib.scannedAt == null || lib.scanning) return;
    final list = ref.read(masterFoldersProvider(gameId));
    final applied = await _loadApplied();
    if (applied == null || !p.equals(applied.root, root)) {
      // First run for this Mods folder: nothing to carry out yet.
      await _saveApplied(root, list.byId);
      if (ref.mounted) state = const [];
      return;
    }
    final changes = list.changesSince(applied.folders);
    final next = list.byId;

    final renames = <Rename>[];
    for (final r in changes.renames) {
      if (!await Directory(_abs(root, r.from)).exists()) continue;
      if (r.from.toLowerCase() == r.to.toLowerCase()) {
        // Case only: through a temporary name.
        final tmp = '${r.from}.mmm-rename';
        renames
          ..add(Rename(r.from, tmp))
          ..add(Rename(tmp, r.to));
      } else if (await FileSystemEntity.type(_abs(root, r.to)) ==
          FileSystemEntityType.notFound) {
        renames.add(Rename(r.from, r.to));
      } else {
        // Both exist: leave the old one as the user's own folder.
        debugPrint('Folder list: ${r.to} exists, ${r.from} left as is.');
      }
    }
    if (renames.isNotEmpty) {
      final names = changes.renames
          .map((r) => p.posix.basename(r.from))
          .join(', ');
      final error = await ref
          .read(gameLibraryProvider(gameId).notifier)
          .moveFolders('Shared folders: rename $names', renames);
      if (error != null) {
        // Tried again on the next change or start.
        for (final r in changes.renames) {
          next[r.id] = r.from;
        }
        debugPrint('Folder list rename: ${error.message}');
      }
    }

    final dropped = <DroppedFolder>[];
    for (final d in changes.removed) {
      final dir = Directory(_abs(root, d.path));
      if (!await dir.exists()) continue;
      final hasFiles = await dir.list(recursive: true).any((e) => e is File);
      if (!hasFiles) {
        try {
          await dir.delete(recursive: true);
          continue;
        } on FileSystemException {
          // In use: ask like a full one.
        }
      }
      next[d.id] = d.path;
      dropped.add(DroppedFolder(id: d.id, path: d.path, mods: _modsIn(d.path)));
    }
    await _saveApplied(root, next);
    if (ref.mounted) state = dropped;
  }

  /// Moves a dropped folder and everything in it to the trash (undoable).
  Future<ErrorReport?> remove(String id) async {
    final d = state.where((x) => x.id == id).firstOrNull;
    if (d == null) return null;
    final error = await ref
        .read(gameLibraryProvider(gameId).notifier)
        .moveFolders('Remove folder ${d.path}', [
          Rename(
            d.path,
            '$installWorkDirName/trash/${newUuid()}/'
            '${p.posix.basename(d.path)}',
          ),
        ]);
    if (error == null) await _forget(id);
    return error;
  }

  /// Keeps a dropped folder as the user's own; it is not asked about again.
  Future<void> keep(String id) => _forget(id);

  Future<void> _forget(String id) async {
    final root = ref.read(gameLibraryProvider(gameId)).modsRoot;
    final applied = await _loadApplied();
    if (root != null && applied != null && p.equals(applied.root, root)) {
      await _saveApplied(root, {...applied.folders}..remove(id));
    }
    if (ref.mounted) {
      state = [
        for (final d in state)
          if (d.id != id) d,
      ];
    }
  }
}
