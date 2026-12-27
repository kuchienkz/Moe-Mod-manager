// Prints how the menu of an ini file looks in the game (`MenuView`), as
// JSON. Reads only.
// Usage: dart run tool/menu_view.dart <file.ini>
import 'dart:convert';
import 'dart:io';

import 'package:moe_core/moe_core.dart';

void main(List<String> args) {
  final file = File(args.single);
  final text = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
  final script = MenuReader.read(text, file: file.uri.pathSegments.last);
  if (script == null) {
    stderr.writeln('No menu.');
    exit(1);
  }
  final opacity = {
    for (final MapEntry(:key, :value) in script.shaderFiles.entries)
      if (File.fromUri(file.parent.uri.resolve(value.replaceAll(r'\', '/')))
          case final f when f.existsSync())
        key: MenuScript.opacityOf(f.readAsStringSync()),
  };
  final sw = Stopwatch()..start();
  final view = script.view(script.defaults, opacity: opacity);
  stderr.writeln('${sw.elapsedMilliseconds}ms $opacity');
  stdout.writeln(
    jsonEncode({
      'view': view?.toJson(),
      'menu': script.menu.toJson(),
      'values': {
        for (final i in script.items) i.id: script.defaults['\$${i.id}'] ?? 0,
      },
      'files': {
        for (final p in view?.pages ?? const <MenuPage>[])
          for (final q in p.pictures) q.texture: script.textureFile(q.texture),
      },
    }),
  );
}
