// Builds the previews of one mod folder into <outDir>.
// Usage: dart run tool/build.dart <modDir> <outDir>
import 'dart:io';

import 'package:moe_preview/moe_preview.dart';
import 'package:path/path.dart' as p;

void main(List<String> args) {
  final modDir = args[0];
  final inis = [
    for (final f in Directory(modDir).listSync(recursive: true))
      if (f is File &&
          f.path.toLowerCase().endsWith('.ini') &&
          !p.basename(f.path).toLowerCase().startsWith('disabled') &&
          p.basename(f.path).toLowerCase() != 'desktop.ini')
        f.path,
  ];
  final sw = Stopwatch()..start();
  final set = buildPreviews(modDir: modDir, iniFiles: inis, outDir: args[1]);
  print(
    'base: ${set.base}, ${set.looks.length} looks, '
    '${set.looks.where((l) => l.file != null).length} drawn, '
    '${sw.elapsedMilliseconds} ms',
  );
  for (final l in set.looks) {
    print(
      '  ${l.file ?? '-'}  ${l.label}  [${l.keyLabel}] ${l.kind.name}'
      '${l.context.isEmpty ? '' : ' with ${l.context}'}',
    );
  }
}
