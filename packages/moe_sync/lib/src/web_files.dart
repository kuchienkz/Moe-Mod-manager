import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// How the browser reaches the web remote.
enum WebRemoteMode {
  /// No web remote: only phones, on the TLS port.
  off,

  /// Plain HTTP on its own port ([SyncServer.defaultWebPort]).
  http,

  /// The TLS port serves the page too. No second listener.
  https,
}

/// Serves the web remote's static files (a Flutter web build) under
/// `/web/`. The files hold no data, so they need no login.
final class WebFiles {
  WebFiles(this.root);

  /// The folder with `index.html`, or null if the app has no web build.
  final String? root;

  /// Name of the `<meta>` tag in the served `index.html` that holds
  /// [buildId], so the page knows which build it runs.
  static const buildMeta = 'moe-build';

  /// Identifies the web build on disk now: the app's code file's time and
  /// size. Null without a build. A page whose own id (from [buildMeta])
  /// differs runs an older build and should reload.
  String? get buildId {
    final base = root;
    if (base == null) return null;
    for (final name in const ['main.dart.js', 'main.dart.wasm', 'index.html']) {
      final f = File(p.join(base, name));
      if (f.existsSync()) return _stamp(f.statSync());
    }
    return null;
  }

  static String _stamp(FileStat stat) =>
      '${stat.modified.millisecondsSinceEpoch.toRadixString(36)}-'
      '${stat.size.toRadixString(36)}';

  static const _types = {
    '.html': 'text/html; charset=utf-8',
    '.js': 'text/javascript; charset=utf-8',
    '.mjs': 'text/javascript; charset=utf-8',
    '.json': 'application/json',
    '.css': 'text/css; charset=utf-8',
    '.wasm': 'application/wasm',
    '.png': 'image/png',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.webp': 'image/webp',
    '.gif': 'image/gif',
    '.ico': 'image/x-icon',
    '.svg': 'image/svg+xml',
    '.ttf': 'font/ttf',
    '.otf': 'font/otf',
    '.woff': 'font/woff',
    '.woff2': 'font/woff2',
    '.txt': 'text/plain; charset=utf-8',
    '.map': 'application/json',
    '.bin': 'application/octet-stream',
    '.frag': 'application/octet-stream',
  };

  /// Answers `GET /web/...`. [segments] is the path after `web`.
  Future<void> serve(HttpRequest req, List<String> segments) async {
    final res = req.response;
    _commonHeaders(res);
    if (req.method != 'GET' && req.method != 'HEAD') {
      res.statusCode = HttpStatus.methodNotAllowed;
      res.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
      await res.close();
      return;
    }
    final base = root;
    if (base == null || !File(p.join(base, 'index.html')).existsSync()) {
      res
        ..statusCode = HttpStatus.serviceUnavailable
        ..headers.contentType = ContentType.html
        ..write(_notBuiltPage);
      await res.close();
      return;
    }

    final file = resolve(segments);
    if (file == null) {
      res.statusCode = HttpStatus.notFound;
      await res.close();
      return;
    }

    final stat = await file.stat();
    // index.html carries the build id, so its ETag does too.
    final isIndex = p.basename(file.path) == 'index.html';
    final build = isIndex ? buildId : null;
    final etag = '"${_stamp(stat)}${build == null ? '' : '.$build'}"';
    res.headers
      ..set(HttpHeaders.etagHeader, etag)
      // Always ask: the files change when the app updates, and the LAN
      // is fast. A matching ETag costs one small request.
      ..set(HttpHeaders.cacheControlHeader, 'no-cache');
    if (req.headers.value(HttpHeaders.ifNoneMatchHeader) == etag) {
      res.statusCode = HttpStatus.notModified;
      await res.close();
      return;
    }
    res
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.parse(
        _types[p.extension(file.path).toLowerCase()] ??
            'application/octet-stream',
      )
      ..contentLength = stat.size;
    if (build != null) {
      final html = withBuildMeta(await file.readAsString(), build);
      final bytes = utf8.encode(html);
      res.contentLength = bytes.length;
      if (req.method != 'HEAD') res.add(bytes);
      await res.close();
      return;
    }
    if (req.method == 'HEAD') {
      await res.close();
      return;
    }
    await res.addStream(file.openRead());
    await res.close();
  }

  /// [html] with `<meta name="moe-build" content="[build]">` in its head.
  static String withBuildMeta(String html, String build) {
    final tag = '<meta name="$buildMeta" content="$build">';
    final at = html.indexOf('</head>');
    return at < 0
        ? '$tag$html'
        : '${html.substring(0, at)}  $tag\n${html.substring(at)}';
  }

  /// The file for [segments], or null. Never leaves [root]. A path with
  /// no file extension that is not a file gets `index.html` (the app's
  /// own routes).
  File? resolve(List<String> segments) {
    final base = root;
    if (base == null) return null;
    for (final s in segments) {
      if (s == '..' || s == '.' || s.contains('\\') || s.contains(':')) {
        return null;
      }
    }
    final parts = segments.where((s) => s.isNotEmpty).toList();
    final rootPath = p.normalize(p.absolute(base));
    final path = p.normalize(p.joinAll([rootPath, ...parts]));
    if (path != rootPath && !p.isWithin(rootPath, path)) return null;
    final file = File(path);
    if (parts.isNotEmpty && file.existsSync()) return file;
    if (parts.isEmpty || p.extension(parts.last).isEmpty) {
      final index = File(p.join(rootPath, 'index.html'));
      return index.existsSync() ? index : null;
    }
    return null;
  }

  static void _commonHeaders(HttpResponse res) {
    res.headers
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('Referrer-Policy', 'no-referrer')
      ..set('X-Frame-Options', 'DENY');
  }

  static const _notBuiltPage = '''<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Moe Mod Manager</title></head>
<body style="font-family: system-ui, sans-serif; max-width: 32rem; margin: 3rem auto; padding: 0 1rem">
<h1>Web remote not installed</h1>
<p>This copy of Moe Mod Manager was built without the web remote page.
Rebuild the desktop app after building the web remote
(<code>flutter build web --base-href /web/ --no-web-resources-cdn</code>
in <code>apps/mobile</code>).</p>
</body></html>
''';
}
