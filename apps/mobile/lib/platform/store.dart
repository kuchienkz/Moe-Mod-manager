import 'store_none.dart'
    if (dart.library.io) 'store_io.dart'
    if (dart.library.js_interop) 'store_web.dart'
    as impl;

/// Small text files the app keeps (mirror, outbox, settings). On the
/// phone: files in the app's support folder. In a browser: `localStorage`.
abstract class AppStore {
  /// The text saved under [name], or null.
  Future<String?> read(String name);

  /// Saves [text] under [name], replacing what was there.
  Future<void> write(String name, String text);

  Future<void> delete(String name);

  /// This platform's store. Tests may replace it.
  static AppStore instance = impl.platformStore();

  /// Secrets (the paired PC with its device secret). On the phone: the
  /// Android Keystore. In a browser: `localStorage`, readable by the
  /// page's own scripts; revoking the browser on the PC is the remedy.
  static AppStore secrets = impl.platformSecrets();
}

/// Keeps everything in memory (tests).
final class MemoryStore implements AppStore {
  final map = <String, String>{};

  @override
  Future<String?> read(String name) async => map[name];

  @override
  Future<void> write(String name, String text) async => map[name] = text;

  @override
  Future<void> delete(String name) async => map.remove(name);
}
