// Prints what each hotkey look of a mod's ini draws differently.
// Usage: dart run tool/variants.dart <file.ini>
import 'dart:io';

import 'package:moe_core/moe_core.dart';

void main(List<String> args) {
  final ini = MigotoIni.parse(File(args.single).readAsStringSync());
  final w = VariantWalker(ini);
  final base = w.frame(const {});
  print('default: ${base.draws.length} draws, unknown=${base.hasUnknown}');
  final sw = Stopwatch()..start();
  final vs = w.variants();
  for (final v in vs) {
    print(
      '${v.binding.label} #${v.index} ${v.sets}'
      '${v.context.isEmpty ? '' : ' (with ${v.context})'}',
    );
    if (v.changes.isEmpty) print('  (no change found)');
    for (final c in v.changes) {
      print('  $c');
    }
  }
  print('${vs.length} looks in ${sw.elapsedMilliseconds} ms');
}
