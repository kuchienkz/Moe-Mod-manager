import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Emits once after changes to [file] settle: edits, deletion, or another
/// file renamed onto it (how many editors save). The file need not exist,
/// its folder must. It cannot tell who made a change; compare contents for
/// that.
Stream<void> watchFile(
  File file, {
  Duration debounce = const Duration(milliseconds: 500),
}) {
  bool same(String? path) =>
      path != null && p.equals(p.basename(path), p.basename(file.path));

  StreamSubscription<FileSystemEvent>? sub;
  Timer? timer;
  late final StreamController<void> out;
  out = StreamController<void>(
    onListen: () {
      sub = file.parent.watch().listen((e) {
        if (!same(e.path) &&
            !(e is FileSystemMoveEvent && same(e.destination))) {
          return;
        }
        timer?.cancel();
        timer = Timer(debounce, () => out.add(null));
      }, onError: out.addError);
    },
    onCancel: () {
      timer?.cancel();
      return sub?.cancel();
    },
  );
  return out.stream;
}
