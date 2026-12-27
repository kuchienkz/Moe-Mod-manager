import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'store.dart';

AppStore platformStore() => FileStore();
AppStore platformSecrets() => _SecureStore();

/// One file per name in a folder (the app's support folder by default).
/// Writes go to a temporary file first, so a crash never leaves half a
/// file.
final class FileStore implements AppStore {
  FileStore([this._dir]);

  final Directory? _dir;

  Future<File> _file(String name) async =>
      File(p.join((_dir ?? await getApplicationSupportDirectory()).path, name));

  @override
  Future<String?> read(String name) async {
    final f = await _file(name);
    return await f.exists() ? f.readAsString() : null;
  }

  @override
  Future<void> write(String name, String text) async {
    final f = await _file(name);
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<void> delete(String name) async {
    final f = await _file(name);
    if (await f.exists()) await f.delete();
  }
}

final class _SecureStore implements AppStore {
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String name) => _storage.read(key: name);

  @override
  Future<void> write(String name, String text) =>
      _storage.write(key: name, value: text);

  @override
  Future<void> delete(String name) => _storage.delete(key: name);
}
