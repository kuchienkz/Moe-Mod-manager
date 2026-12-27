// Writes data/folders/<game>.json, the shared folder lists the apps fetch,
// from the bundled character lists. Entries already in a file that are
// not characters (hand-added folders) are kept.
//
//   dart run packages/moe_core/tool/write_master_folders.dart [repo root]
import 'dart:convert';
import 'dart:io';

import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';

Future<void> main(List<String> args) async {
  await loadGamesFromDisk();
  final root = args.isEmpty ? '.' : args.first;
  final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
  for (final game in BuiltinGames.all) {
    final file = File('$root/data/folders/${game.id}.json');
    var list = MasterFolders.bundled(game);
    if (file.existsSync()) {
      final old = MasterFolders.fromJson(
        jsonDecode(file.readAsStringSync()),
        gameId: game.id,
      );
      // Hand edits in the file (renames, extra folders) win.
      list = list.merge(old);
    }
    list = MasterFolders(
      gameId: game.id,
      folders: list.folders,
      updated: today,
    );
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(list.toJson())}\n',
    );
    stdout.writeln('${file.path}: ${list.folders.length} folders');
  }
}
