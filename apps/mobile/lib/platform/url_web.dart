import 'dart:ui_web' as ui_web;

import 'package:web/web.dart' as web;

/// Keeps the address bar as it was opened (`/web/#pair=<key>`), so a
/// home-screen icon made from it carries the key. Screens push history
/// entries with the same address, so the back button still works.
final class _KeepAddress extends ui_web.HashUrlStrategy {
  @override
  String getPath() => '/';

  @override
  String prepareExternalUrl(String internalUrl) {
    final l = web.window.location;
    return '${l.pathname}${l.search}${l.hash}';
  }
}

void keepAddress() => ui_web.urlStrategy = _KeepAddress();
