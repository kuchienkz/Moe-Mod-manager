// Renders a mod's default look, or one key look, to a PNG.
// Usage: dart run tool/look.dart <file.ini> <out.png> [<KeySection> <index>]
import 'dart:io';

import 'package:moe_core/moe_core.dart';
import 'package:moe_preview/moe_preview.dart';
import 'package:path/path.dart' as p;

void main(List<String> args) {
  final ini = MigotoIni.parse(File(args[0]).readAsStringSync());
  final w = VariantWalker(ini);
  final loader = MeshLoader(w, p.dirname(args[0]));
  final sw = Stopwatch()..start();
  final items = [
    for (final d in w.frame(const {}).draws)
      if (loader.load(d) case final m?) RenderItem(m, Look.full),
  ];
  final img = render(items, view: View.auto(items.map((i) => i.mesh)));
  File(args[1]).writeAsBytesSync(encodePng(img));
  print('${items.length} pieces, ${sw.elapsedMilliseconds} ms');
}
