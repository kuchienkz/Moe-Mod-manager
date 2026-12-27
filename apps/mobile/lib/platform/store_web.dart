import 'package:web/web.dart' as web;

import 'store.dart';

AppStore platformStore() => _LocalStore('moe.');
AppStore platformSecrets() => _LocalStore('moe.secret.');

/// `localStorage`, one item per name. Per origin, so per PC address.
final class _LocalStore implements AppStore {
  const _LocalStore(this._prefix);

  final String _prefix;

  @override
  Future<String?> read(String name) async =>
      web.window.localStorage.getItem('$_prefix$name');

  @override
  Future<void> write(String name, String text) async =>
      web.window.localStorage.setItem('$_prefix$name', text);

  @override
  Future<void> delete(String name) async =>
      web.window.localStorage.removeItem('$_prefix$name');
}
