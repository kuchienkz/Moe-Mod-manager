import 'dart:async';
import 'dart:io';

import 'package:moe_core/moe_core.dart' show MenuBridge;
import 'package:path/path.dart' as p;

import 'mod_scanner.dart';

/// Emits once after changes under a Mods folder settle, so the library can
/// rescan. Our own sidecar writes and install work are ignored.
final class ModsWatcher {
  ModsWatcher(this.root, {this.debounce = const Duration(milliseconds: 700)});

  final String root;
  final Duration debounce;

  StreamSubscription<FileSystemEvent>? _sub;
  Timer? _timer;
  late final StreamController<void> _out = StreamController<void>.broadcast(
    onListen: _start,
    onCancel: _stop,
  );

  /// A `void` event per settled burst of changes. Errors (folder deleted,
  /// drive gone) are forwarded and watching stops.
  Stream<void> get changes => _out.stream;

  void _start() {
    _sub = Directory(root)
        .watch(recursive: true)
        .listen(
          (event) {
            if (p.basename(event.path) == sidecarFileName) return;
            if (p.basename(event.path) == MenuBridge.fileName) return;
            final rel = p.relative(event.path, from: root);
            if (p.split(rel).first == installWorkDirName) return;
            _timer?.cancel();
            _timer = Timer(debounce, () => _out.add(null));
          },
          onError: (Object e, StackTrace s) {
            _out.addError(e, s);
            _stop();
          },
        );
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    _sub?.cancel();
    _sub = null;
  }

  Future<void> close() async {
    _stop();
    await _out.close();
  }
}
