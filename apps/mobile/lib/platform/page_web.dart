import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Kept by `web/index.html` from the link's `#pair=<token>`.
const _tokenKey = 'moe.pairToken';

({String host, int port})? pageOrigin() {
  final l = web.window.location;
  final port = int.tryParse(l.port) ?? (l.protocol == 'https:' ? 443 : 80);
  return (host: l.hostname, port: port);
}

String? pairTokenInLink() {
  final token = web.window.sessionStorage.getItem(_tokenKey);
  return token == null || token.isEmpty ? null : token;
}

void clearPairToken() => web.window.sessionStorage.removeItem(_tokenKey);

String? browserName() {
  final ua = web.window.navigator.userAgent;
  final device = ua.contains('iPhone')
      ? 'iPhone'
      : ua.contains('iPad') ||
            (ua.contains('Macintosh') &&
                web.window.navigator.maxTouchPoints > 1)
      ? 'iPad'
      : ua.contains('Android')
      ? 'Android'
      : ua.contains('Windows')
      ? 'Windows PC'
      : ua.contains('Macintosh')
      ? 'Mac'
      : ua.contains('CrOS')
      ? 'Chromebook'
      : ua.contains('Linux')
      ? 'Linux PC'
      : 'Device';
  final browser = ua.contains('Edg/')
      ? 'Edge'
      : ua.contains('OPR/')
      ? 'Opera'
      : ua.contains('SamsungBrowser')
      ? 'Samsung Internet'
      : ua.contains('Firefox') || ua.contains('FxiOS')
      ? 'Firefox'
      : ua.contains('Chrome') || ua.contains('CriOS')
      ? 'Chrome'
      : ua.contains('Safari')
      ? 'Safari'
      : 'browser';
  return '$device · $browser';
}

bool isInstalledApp() {
  if (web.window.matchMedia('(display-mode: standalone)').matches) {
    return true;
  }
  final standalone = (web.window.navigator as JSObject).getProperty<JSAny?>(
    'standalone'.toJS,
  );
  return standalone.isA<JSBoolean>() && (standalone as JSBoolean).toDart;
}

JSObject? get _installPrompt {
  final p = web.window.getProperty<JSAny?>('moeInstallPrompt'.toJS);
  return p.isA<JSObject>() ? p as JSObject : null;
}

bool canPromptInstall() => _installPrompt != null;

Future<bool> promptInstall() async {
  final p = _installPrompt;
  if (p == null) return false;
  web.window.setProperty('moeInstallPrompt'.toJS, null); // Usable once.
  p.callMethod<JSAny?>('prompt'.toJS);
  final choice = await p
      .getProperty<JSPromise<JSObject>>('userChoice'.toJS)
      .toDart;
  return choice.getProperty<JSAny?>('outcome'.toJS).dartify() == 'accepted';
}

enum InstallHelp { ios, android, desktop }

InstallHelp installHelp() {
  final ua = web.window.navigator.userAgent;
  if (ua.contains('iPhone') ||
      ua.contains('iPad') ||
      (ua.contains('Macintosh') && web.window.navigator.maxTouchPoints > 1)) {
    return InstallHelp.ios;
  }
  return ua.contains('Android') ? InstallHelp.android : InstallHelp.desktop;
}

void dropKeyFromAddress() {
  final l = web.window.location;
  web.window.history.replaceState(null, '', '${l.pathname}${l.search}');
}

String sourceUrlViaPc(Uri url, String? session) {
  if (session == null) return url.toString();
  return Uri.parse(web.window.location.origin)
      .replace(
        path: '/v1/source',
        queryParameters: {'url': '$url', 't': session},
      )
      .toString();
}

String? pageBuild() {
  final meta = web.document.querySelector('meta[name="moe-build"]');
  final build = meta?.getAttribute('content');
  return build == null || build.isEmpty ? null : build;
}

void reloadPage() => web.window.location.reload();
