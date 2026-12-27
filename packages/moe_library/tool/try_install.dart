// Prepares archives into a throwaway Mods folder and prints the plans.
// Reads the real library (dry run, no sidecars written) for character
// homes and clashes. Usage:
//   dart run tool/try_install.dart <real Mods folder> <game> <archive>...
import 'dart:io';

import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:path/path.dart' as p;

Future<void> main(List<String> args) async {
  await loadGamesFromDisk();
  final game = BuiltinGames.byId(args[1])!;
  final lib = ModClassifier(game).classify(
    (await const ModScanner(
      writeSidecars: false,
    ).scan(gameId: game.id, modsRoot: args[0])).mods,
  );
  final tmp = await Directory.systemTemp.createTemp('mmm_try_');
  final ops = await ModOps.open(
    File(p.join(tmp.path, 'j.jsonl')),
    rootOf: (_) => tmp.path,
  );
  final inst = Installer(modsRoot: tmp.path, game: game, ops: ops);
  print('tool: ${(await ArchiveTool.find())?.name}');
  for (final a in args.skip(2)) {
    final sw = Stopwatch()..start();
    try {
      final plan = await inst.prepare(a, library: lib);
      print('${p.basename(a)} (${sw.elapsedMilliseconds} ms)');
      print(
        '  name: ${plan.suggestedName}  into: "${plan.suggestedParent}"'
        '  char: ${plan.characterId}  replaces: ${plan.replaces?.relativePath}',
      );
      print(
        '  ${plan.fileCount} files, ${plan.totalBytes >> 20} MB, '
        'mods: ${plan.mods.map((m) => m.relativePath).join(', ')}',
      );
      if (plan.riskyFiles.isNotEmpty) print('  risky: ${plan.riskyFiles}');
      if (plan.unusualRunLines.isNotEmpty) {
        print('  run: ${plan.unusualRunLines.take(3)}');
      }
      if (plan.clashesWith.isNotEmpty) print('  clashes: ${plan.clashesWith}');
      await inst.discard(plan);
    } on InstallException catch (e) {
      print('${p.basename(a)}: ERROR $e');
    }
  }
  await tmp.delete(recursive: true);
}
