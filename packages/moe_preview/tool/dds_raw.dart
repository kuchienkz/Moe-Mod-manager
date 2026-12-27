// Decodes each .dds given to raw RGBA (<file>.rgba next to [outDir]) for
// comparing with another decoder.
// Usage: dart run tool/dds_raw.dart <outDir> (<dds>... | <list.txt>)
import 'dart:io';

import 'package:moe_preview/moe_preview.dart';

void main(List<String> args) {
  final out = args.first;
  var i = 0;
  final paths = args.length == 2 && args[1].endsWith(".txt")
      ? File(args[1]).readAsLinesSync()
      : args.skip(1);
  for (final p in paths) {
    final img = decodeDds(File(p).readAsBytesSync(), maxSize: 1 << 20);
    final name = '$out/${i++}';
    if (img == null) {
      File('$name.none').writeAsStringSync(p);
      continue;
    }
    File('$name.rgba').writeAsBytesSync(img.pixels);
    File('$name.txt').writeAsStringSync('${img.width} ${img.height}\n$p');
  }
}
