import 'dart:io';

import 'package:moe_preview/moe_preview.dart';
import 'package:path/path.dart' as p;

// Builds previews for every N-th mod folder under the roots (a folder
// holding an ini), for checking the builder on a real library.
// Usage: dart run tool/sweep.dart <outDir> <every> <root>...
void main(List<String> args) {
  final out = args[0];
  final every = int.parse(args[1]);
  final mods = <String>{};
  for (final root in args.skip(2)) {
    for (final f in Directory(root).listSync(recursive: true)) {
      if (f is File &&
          f.path.toLowerCase().endsWith('.ini') &&
          !p.basename(f.path).toLowerCase().startsWith('disabled') &&
          p.basename(f.path).toLowerCase() != 'desktop.ini') {
        mods.add(p.dirname(f.path));
      }
    }
  }
  final list = mods.toList()..sort();
  var i = 0, n = 0, drawn = 0, looks = 0, fail = 0, noBase = 0;
  final sw = Stopwatch()..start();
  for (final m in list) {
    if (i++ % every != 0) continue;
    n++;
    final t = Stopwatch()..start();
    try {
      final inis = [
        for (final f in Directory(m).listSync())
          if (f is File &&
              f.path.toLowerCase().endsWith('.ini') &&
              !p.basename(f.path).toLowerCase().startsWith('disabled'))
            f.path,
      ];
      final s = buildPreviews(modDir: m, iniFiles: inis, outDir: '$out/$n');
      looks += s.looks.length;
      drawn += s.looks.where((l) => l.file != null).length;
      if (s.base == null) noBase++;
      print(
        '${t.elapsedMilliseconds}ms base=${s.base != null} looks=${s.looks.length} $n ${p.basename(m)}',
      );
    } catch (e, st) {
      fail++;
      print('FAIL $m: $e\n${st.toString().split('\n').take(3).join('\n')}');
    }
  }
  print(
    '$n mods, $fail failed, $noBase without base, $looks looks, $drawn drawn, ${sw.elapsed.inSeconds}s',
  );
}
