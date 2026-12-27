// Prints how the scanner and classifier see a Mods folder. Writes nothing.
//
//   dart run tool/dry_scan.dart <Mods folder> [zzz|genshin]
import 'dart:io';

import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';

Future<void> main(List<String> args) async {
  await loadGamesFromDisk();
  if (args.isEmpty || args.length > 2) {
    stderr.writeln('usage: dart run tool/dry_scan.dart <Mods folder> [game]');
    exitCode = 64;
    return;
  }
  final game = BuiltinGames.byId(args.length == 2 ? args[1] : 'zzz')!;
  final watch = Stopwatch()..start();
  final r = await const ModScanner(writeSidecars: false)
      .scan(gameId: game.id, modsRoot: args.first);
  final mods = ModClassifier(game).classify(r.mods);
  final conflicts = findConflicts(mods);
  final elapsed = watch.elapsedMilliseconds;

  String? lastGroup = '';
  for (final m in mods) {
    if (m.groupRelativePath != lastGroup) {
      lastGroup = m.groupRelativePath;
      stdout.writeln('\n[${lastGroup ?? '(top level)'}]');
    }
    final state = m.active ? 'ON ' : (m.enabled ? 'on*' : 'off');
    final char = m.characterId == null
        ? '?'
        : '${game.characterById(m.characterId!)?.name ?? m.characterId} '
              '(${m.characterSource!.name})';
    stdout.writeln('  $state ${m.name}  -> $char');
  }

  final byId = {for (final m in mods) m.id: m};
  stdout.writeln('\nConflicts between active mods:');
  for (final c in conflicts) {
    stdout.writeln(
      '  ${byId[c.a]!.relativePath}  <>  ${byId[c.b]!.relativePath}  '
      '(${c.shared} shared)',
    );
  }

  final bySource = <String, int>{};
  for (final m in mods) {
    final k = m.characterSource?.name ?? 'unassigned';
    bySource.update(k, (n) => n + 1, ifAbsent: () => 1);
  }
  stdout
    ..writeln()
    ..writeln(
      '${mods.length} mods, ${mods.where((m) => m.active).length} active, '
      '${r.ignoredFolders.length} ignored folders, ${r.issues.length} issues, '
      '${conflicts.length} conflicts, $elapsed ms',
    )
    ..writeln('character source: $bySource');
  for (final i in r.issues) {
    stdout.writeln('issue: $i');
  }
}
