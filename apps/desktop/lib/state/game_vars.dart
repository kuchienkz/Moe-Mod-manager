import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:path/path.dart' as p;

import 'game_library.dart';
import 'running_games.dart';

/// The values mod variables have in the game, as far as the PC can know:
/// from `d3dx_user.ini`, where 3DMigoto saves `persist` variables, and
/// from what this app set or pressed itself.
///
/// 3DMigoto writes that file once a minute (`settings_auto_save_interval`)
/// and before every reload, not right after a change. Until then what the
/// app did counts; once the file is newer it is right, also about what the
/// player did in the game. Everything else is forgotten when the game stops.
///
/// The state is a number that goes up when any value may have changed.
final gameVarsProvider = NotifierProvider.family<GameVars, int, String>(
  GameVars.new,
);

/// The folder of the importer (ZZMI, GIMI) a Mods folder belongs to: the
/// nearest one above with a `d3dx.ini`. The Mods folder of the app may be
/// a subfolder of `Mods`.
String importerDirOf(String modsRoot) {
  var dir = p.dirname(modsRoot);
  for (var i = 0; i < 4; i++) {
    if (File(p.join(dir, 'd3dx.ini')).existsSync()) return dir;
    final up = p.dirname(dir);
    if (up == dir) break;
    dir = up;
  }
  return p.dirname(modsRoot);
}

class GameVars extends Notifier<int> {
  GameVars(this.gameId);

  final String gameId;

  static const checkEvery = Duration(seconds: 2);

  /// `d3dx_user.ini` values and when the file was written.
  Map<String, double> _saved = const {};
  DateTime? _savedAt;

  /// Mod id to `d3dx_user.ini`-style key to value, set by this app.
  final _set = <String, Map<String, double>>{};

  /// The Mods folder and its importer folder.
  (String, String)? _importer;

  @override
  int build() {
    ref.listen(gameLibraryProvider(gameId).select((s) => s.mods), (_, mods) {
      final ids = {for (final m in mods) m.id};
      _set.removeWhere((id, _) => !ids.contains(id));
    });
    ref.listen(runningGamesProvider.select((s) => s.contains(gameId)), (
      _,
      running,
    ) {
      if (!running && _set.isNotEmpty) {
        _set.clear();
        state++;
      }
    });
    final timer = Timer.periodic(checkEvery, (_) => unawaited(refresh()));
    ref.onDispose(timer.cancel);
    Future.microtask(refresh);
    return 0;
  }

  String? get importerDir {
    final root = ref.read(gameLibraryProvider(gameId)).modsRoot;
    if (root == null) return null;
    if (_importer case (final of, final dir) when of == root) return dir;
    final dir = importerDirOf(root);
    _importer = (root, dir);
    return dir;
  }

  /// The value of the variable with the `d3dx_user.ini`-style [key] in
  /// mod [modId]; null when nothing is known. [persist]: 3DMigoto saves it.
  double? valueOf(String modId, String key, {required bool persist}) =>
      _set[modId]?[key] ?? (persist ? _saved[key] : null);

  /// A saved value whichever mod it belongs to.
  double? saved(String key) => _saved[key];

  /// When 3DMigoto last wrote the file; null if there is none.
  DateTime? get savedAt => _savedAt;

  /// The app just set these in the game (`d3dx_user.ini`-style keys).
  void record(String modId, Map<String, double> values) {
    (_set[modId] ??= {}).addAll(values);
    state++;
  }

  /// Reads the file again if it changed.
  Future<void> refresh() async {
    final dir = importerDir;
    if (dir == null) return;
    final file = File(p.join(dir, 'd3dx_user.ini'));
    try {
      final stat = await file.stat();
      if (!ref.mounted) return;
      if (stat.type == FileSystemEntityType.notFound) {
        if (_savedAt == null) return;
        _saved = const {};
        _savedAt = null;
        state++;
        return;
      }
      if (stat.modified == _savedAt) return;
      final values = parseD3dxUser(await file.readAsString());
      if (!ref.mounted) return;
      _saved = values;
      _savedAt = stat.modified;
      // The file is newer than what we set, for the variables it keeps.
      for (final mine in _set.values) {
        mine.removeWhere((k, _) => _saved.containsKey(k));
      }
      state++;
    } on FileSystemException {
      // Being written; next check reads it.
    } on FormatException {
      // Not UTF-8: keep what we had.
    }
  }
}
