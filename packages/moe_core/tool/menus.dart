// Prints the in-game menus found in ini files or folders. Reads only.
// Usage: dart run tool/menus.dart [-v] <file.ini or folder>...
import 'dart:convert';
import 'dart:io';

import 'package:moe_core/moe_core.dart';

void main(List<String> args) {
  final verbose = args.contains('-v');
  final files = [
    for (final a in args.where((a) => a != '-v'))
      if (FileSystemEntity.isDirectorySync(a))
        ...Directory(a)
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.toLowerCase().endsWith('.ini'))
      else
        File(a),
  ];
  for (final f in files) {
    final text = utf8.decode(f.readAsBytesSync(), allowMalformed: true);
    final sw = Stopwatch()..start();
    final script = MenuReader.read(text, file: f.uri.pathSegments.last);
    final ms = sw.elapsedMilliseconds;
    if (script == null) {
      if (text.contains('cursor_')) print('-- no menu (${ms}ms) ${f.path}');
      continue;
    }
    final menu = script.menu;
    print('== ${menu.items.length} items (${ms}ms) ${f.path}');
    print('   opens with ${menu.openLabel} ${menu.openKeys}');
    for (final s in menu.sections) {
      print('   # ${s.title ?? '-'}');
      for (final row in s.rows) {
        for (final i in row) {
          print(
            '     ${i.kind.name.padRight(6)} ${i.label} (${i.id}) '
            '${i.kind == MenuItemKind.slider ? '${i.values.first}..${i.values.last}' : i.values}'
            '${i.off.isEmpty ? '' : ' off=${i.off}'} '
            '${script.iconFile(i.id)}'
            '${script.shadersOf(i.id).isEmpty ? '' : ' runs ${script.shadersOf(i.id)}'}',
          );
        }
        print('');
      }
    }
    if (verbose) {
      sw.reset();
      final n = script.domain.values.fold(0, (m, v) => m + v.length);
      print('   $n values in ${sw.elapsedMilliseconds}ms: ${script.domain}');
    }
  }
}
