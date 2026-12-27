import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:path/path.dart' as p;

import 'desktop_config.dart';
import 'identity.dart';
import 'web_cert.dart';
import 'web_files.dart';
import 'web_pair.dart';

/// Makes a preview image [width] pixels wide from the file at [path].
/// Returns null if it cannot.
typedef Thumbnailer = Future<({List<int> bytes, String contentType})?> Function(
  String path,
  int width,
);

/// Runs commands from a phone and answers one result per command, in
/// order. Commands already applied (same `cmdId`) never reach it.
typedef CommandHandler = Future<List<CommandResult>> Function(
  List<Command> commands,
  SyncSession session,
);

/// A phone connected right now.
final class SyncSession {
  SyncSession._(this.device, this.address, this._socket, this.token);

  final PairedDevice device;
  final String address;
  final DateTime since = DateTime.now();
  final WebSocket _socket;

  /// Bearer token for HTTP requests (previews) during this session.
  final String token;
}

/// The desktop's LAN server: HTTPS + WebSocket on one port.
///
/// - `POST /v1/pair` trades a one-time pairing token for a device secret.
/// - `GET /v1/ws` is the message socket: challenge, `hello` with an HMAC
///   answer, then `welcome`, a snapshot, and a patch for every change.
/// - `GET /v1/preview/<game>/<mod>?w=256` serves resized previews to a
///   logged-in phone.
/// - `GET /v1/look/<game>/<mod>/<key section>/<index>?w=256` serves the
///   picture of one key look the same way.
/// - `GET /v1/menu/<game>/<mod>/<item>?w=128` serves the picture of one
///   item of a mod's in-game menu the same way.
/// - `GET /v1/menu-view/<game>/<mod>` is that menu as the game draws it now
///   ([MenuView], JSON), and `GET /v1/menu-texture/<game>/<mod>/<texture>`
///   one of its pictures.
/// - `GET /web/...` serves the web remote's page ([webMode]) on a second
///   port ([webPort]): plain HTTP in [WebRemoteMode.http], or TLS with
///   its own certificate in [WebRemoteMode.https] ([WebCertificate], with
///   the LAN addresses as names). The web port also carries the socket,
///   pictures and the mod source pass-through, but never `/v1/pair`.
final class SyncServer {
  SyncServer({
    required this._config,
    required this.saveConfig,
    required this.pcName,
    required this.previewPathOf,
    this.lookPathOf,
    this.menuPathOf,
    this.menuViewOf,
    this.menuTextureOf,
    this.port = defaultPort,
    this.onCommands,
    this.sourceAllowed,
    HttpClient? sourceClient,
    this.webMode = WebRemoteMode.off,
    this.webPort = defaultWebPort,
    String? webRoot,
    Thumbnailer? thumbnailer,
  }) : _sourceHttp = sourceClient,
       _thumbnailer = thumbnailer ?? _rawImage,
       _web = WebFiles(webRoot);

  static const defaultPort = 47321;
  static const defaultWebPort = 47322;
  static const pairingTtl = Duration(minutes: 5);
  static const _helloTimeout = Duration(seconds: 10);

  /// How many applied `cmdId`s are remembered for `duplicate` answers.
  static const rememberedCommands = 1000;

  /// Most commands in one batch.
  static const maxBatch = 500;

  final Future<void> Function(DesktopSyncConfig config) saveConfig;
  final String pcName;
  final String? Function(String gameId, String modId) previewPathOf;

  /// The picture of a key look ([ModSummary.looks]), if built.
  final String? Function(
    String gameId,
    String modId,
    String section,
    int index,
  )?
  lookPathOf;

  /// The picture of an item of a mod's menu ([ModSummary.menu]), if any.
  final String? Function(String gameId, String modId, String item)? menuPathOf;

  /// How a mod's menu looks in the game now.
  final MenuView? Function(String gameId, String modId)? menuViewOf;

  /// A picture of that view ([MenuViewPicture.texture]).
  final Future<String?> Function(String gameId, String modId, String texture)?
  menuTextureOf;
  final int port;
  final Thumbnailer _thumbnailer;

  /// Addresses `GET /v1/source?url=` may fetch for a logged-in device
  /// (the web remote browsing mod sites; browsers may refuse their
  /// answers, CORS). Null: no pass-through.
  final bool Function(Uri url)? sourceAllowed;

  /// Largest answer the pass-through passes on.
  static const maxSourceBytes = 8 << 20;

  HttpClient? _sourceHttp;

  /// Whether and how browsers get the web remote.
  final WebRemoteMode webMode;

  /// The web remote's port (HTTP or HTTPS, [webMode]). Fixed: a taken
  /// port is not swapped for another, so bookmarks keep working
  /// ([webError]).
  final int webPort;
  final WebFiles _web;

  /// Runs `cmd.batch` commands. Without it, every command is `rejected`.
  CommandHandler? onCommands;

  DesktopSyncConfig _config;
  HttpServer? _server;
  HttpServer? _webServer;
  String? _webError;
  final _sessions = <SyncSession>[];
  ({String token, DateTime expires})? _pairing;
  ({String code, DateTime expires, int tries})? _webCode;
  final _changes = StreamController<void>.broadcast();

  // Revisions start at the clock, so they keep growing across restarts.
  LibrarySnapshot _current = LibrarySnapshot(
    rev: DateTime.now().millisecondsSinceEpoch,
    games: const {},
  );

  final _thumbs = <String, ({List<int> bytes, String contentType})>{};

  // Applied cmdIds, oldest first (a LinkedHashSet keeps insertion order).
  final _doneCommands = <String>{};

  // Batches run one at a time, in arrival order, from every phone.
  Future<void> _commandQueue = Future.value();

  DesktopSyncConfig get config => _config;
  int? get boundPort => _server?.port;

  /// The web remote's port while it listens.
  int? get boundWebPort => _webServer?.port;

  /// SHA-256 of the web remote's certificate while it listens in
  /// [WebRemoteMode.https], so the user can check what the browser shows.
  String? get webCertFingerprint =>
      webMode == WebRemoteMode.https && _webServer != null
      ? _config.webCert?.fingerprint
      : null;

  /// Why the web remote is not reachable, e.g. its port is taken. Null
  /// when it works or is off.
  String? get webError => _webError;

  /// This PC's id, as phones know it.
  String get pcId => _config.pcId;
  List<SyncSession> get sessions => List.unmodifiable(_sessions);
  int get rev => _current.rev;

  /// Pairing in progress, if any.
  DateTime? get pairingExpires => _pairing?.expires;

  /// Until when the code from [showWebCode] works, if one is shown.
  DateTime? get webCodeExpires => _webCode?.expires;

  /// Fires when sessions, devices or pairing change (for the UI).
  Stream<void> get changes => _changes.stream;

  Future<void> start({InternetAddress? address}) async {
    if (_server != null) return;
    final bind = address ?? InternetAddress.anyIPv4;
    final ctx = _config.identity.securityContext;
    HttpServer server;
    try {
      server = await HttpServer.bindSecure(bind, port, ctx);
    } on SocketException {
      server = await HttpServer.bindSecure(bind, 0, ctx); // Port taken.
    }
    _server = server;
    server.listen((r) => _handle(r, web: false), onError: (_) {});
    if (webMode != WebRemoteMode.off && _config.webKey == null) {
      _config = _config.copyWith(webKey: randomToken(24));
      await saveConfig(_config);
    }
    _webError = null;
    if (webMode != WebRemoteMode.off) {
      try {
        final web = webMode == WebRemoteMode.https
            ? await HttpServer.bindSecure(
                bind,
                webPort,
                (await _webCertificate()).securityContext,
              )
            : await HttpServer.bind(bind, webPort);
        _webServer = web;
        web.listen((r) => _handle(r, web: true), onError: (_) {});
      } on SocketException {
        _webError =
            'Port $webPort is taken by another program. Pick another port '
            'for the web remote.';
      }
    }
    _changes.add(null);
  }

  /// The saved web certificate, or a new one when an address of this PC
  /// is missing from it or it is close to expiry. Addresses of the old one
  /// stay in the new one (up to [_maxCertIps]): adapters that come and go
  /// (VPN, virtual machines) then cost one browser warning, not one per
  /// change. Checked at start only: after an address change, restart the
  /// server.
  Future<WebCertificate> _webCertificate() async {
    final ips = {...await lanAddresses(), '127.0.0.1'};
    final saved = _config.webCert;
    if (saved != null && saved.fits(ips)) return saved;
    final all = {...ips, ...?saved?.ips}.take(_maxCertIps).toList();
    final cert = WebCertificate.generate(all);
    _config = _config.copyWith(webCert: cert);
    await saveConfig(_config);
    return cert;
  }

  static const _maxCertIps = 16;

  /// Links that open the web remote, one per LAN address, most likely
  /// first. Each carries the key (`#pair=<key>`, never sent by the
  /// browser): opening it pairs the browser ([WebPairing]). Empty while
  /// the web remote is off or not listening.
  Future<List<Uri>> webLinks() async {
    final key = _config.webKey;
    final (scheme, port) = switch (webMode) {
      WebRemoteMode.off => (null, null),
      WebRemoteMode.http => ('http', boundWebPort),
      WebRemoteMode.https => ('https', boundWebPort),
    };
    if (scheme == null || port == null || key == null) return const [];
    return [
      for (final host in await lanAddresses())
        Uri(
          scheme: scheme,
          host: host,
          port: port,
          path: '/web/',
          fragment: '${WebPairing.fragmentKey}=$key',
        ),
    ];
  }

  Future<void> stop() async {
    for (final s in [..._sessions]) {
      await s._socket.close(WebSocketStatus.goingAway);
    }
    _sessions.clear();
    await _server?.close(force: true);
    _server = null;
    await _webServer?.close(force: true);
    _webServer = null;
    _sourceHttp?.close(force: true);
    _sourceHttp = null;
    _webError = null;
    _changes.add(null);
  }

  /// Starts pairing: a link (for the QR code) valid for [pairingTtl], for
  /// one phone. A new call replaces the old link.
  Future<PairingLink> startPairing() async {
    final token = randomToken(24);
    _pairing = (token: token, expires: DateTime.now().add(pairingTtl));
    _changes.add(null);
    return PairingLink(
      hosts: await lanAddresses(),
      port: boundPort ?? port,
      fingerprint: _config.identity.fingerprint,
      token: token,
      pcId: _config.pcId,
      pcName: pcName,
    );
  }

  /// Makes a new web link key: old links stop working, and browsers
  /// paired so far are removed and disconnected.
  Future<void> newWebLink() async {
    final browsers = {
      for (final d in _config.devices)
        if (d.kind == DeviceKind.browser) d.id,
    };
    _config = _config.copyWith(
      webKey: randomToken(24),
      devices: [
        for (final d in _config.devices)
          if (!browsers.contains(d.id)) d,
      ],
    );
    _webCode = null;
    await saveConfig(_config);
    for (final s in [..._sessions]) {
      if (browsers.contains(s.device.id)) {
        await s._socket.close(4401, 'Unpaired');
      }
    }
    _changes.add(null);
  }

  /// A 6-digit code for a browser that opened the bare address (no key in
  /// it), valid for [pairingTtl] and one browser, at most
  /// [WebPairing.maxCodeTries] wrong tries. A new call replaces it.
  ({String code, DateTime expires}) showWebCode() {
    final code = WebPairing.newCode();
    final expires = DateTime.now().add(pairingTtl);
    _webCode = (code: code, expires: expires, tries: WebPairing.maxCodeTries);
    _changes.add(null);
    return (code: code, expires: expires);
  }

  void cancelWebCode() {
    _webCode = null;
    _changes.add(null);
  }

  void cancelPairing() {
    _pairing = null;
    _changes.add(null);
  }

  /// Forgets a phone and drops its connections. It must pair again.
  Future<void> revoke(String deviceId) async {
    _config = _config.copyWith(
      devices: [
        for (final d in _config.devices)
          if (d.id != deviceId) d,
      ],
    );
    await saveConfig(_config);
    for (final s in [..._sessions]) {
      if (s.device.id == deviceId) {
        await s._socket.close(4401, 'Unpaired');
      }
    }
    _changes.add(null);
  }

  /// Sets the library state and the PC's colors ([theme]; null leaves them
  /// as they were). Connected phones get a patch if anything visible
  /// changed.
  void publish(Map<String, GameState> games, {ThemeChoice? theme}) {
    final next = LibrarySnapshot(
      rev: _current.rev + 1,
      games: games,
      theme: theme ?? _current.theme,
    );
    final patch = next.diffFrom(_current);
    if (patch == null) return;
    _current = next;
    final message = _envelope(MessageType.patch, patch.toJson());
    for (final s in _sessions) {
      s._socket.add(message);
    }
  }

  // --- HTTP -------------------------------------------------------------

  /// [web]: the request came on the web remote's port ([webPort]), which
  /// serves the page, the socket, pictures and the pass-through, but not
  /// phone pairing. The phones' port serves no page.
  Future<void> _handle(HttpRequest req, {required bool web}) async {
    try {
      final path = req.uri.pathSegments;
      final webHere = web;
      if (webHere && path.isNotEmpty && path[0] == 'web') {
        if (path.length == 1 && !req.uri.path.endsWith('/')) {
          await _redirect(req, '/web/'); // Relative paths need the slash.
        } else {
          await _web.serve(req, path.sublist(1));
        }
      } else if (webHere && path.isEmpty) {
        await _redirect(req, '/web/');
      } else if (webHere &&
          req.method == 'POST' &&
          req.uri.path == WebPairing.path) {
        await _webPair(req);
      } else if (path.length == 2 && path[0] == 'v1' && path[1] == 'ws') {
        await _socket(req);
      } else if (!web &&
          req.method == 'POST' &&
          path.length == 2 &&
          path[0] == 'v1' &&
          path[1] == 'pair') {
        await _pair(req);
      } else if (req.method == 'GET' && req.uri.path == '/v1/source') {
        await _source(req);
      } else if (req.method == 'GET' &&
          path.length == 4 &&
          path[0] == 'v1' &&
          path[1] == 'preview') {
        await _image(req, () => previewPathOf(path[2], path[3]));
      } else if (req.method == 'GET' &&
          path.length == 6 &&
          path[0] == 'v1' &&
          path[1] == 'look') {
        final index = int.tryParse(path[5]);
        await _image(
          req,
          () => index == null
              ? null
              : lookPathOf?.call(path[2], path[3], path[4], index),
        );
      } else if (req.method == 'GET' &&
          path.length == 5 &&
          path[0] == 'v1' &&
          path[1] == 'menu') {
        await _image(req, () => menuPathOf?.call(path[2], path[3], path[4]));
      } else if (req.method == 'GET' &&
          path.length == 5 &&
          path[0] == 'v1' &&
          path[1] == 'menu-texture') {
        await _image(req, () => menuTextureOf?.call(path[2], path[3], path[4]));
      } else if (req.method == 'GET' &&
          path.length == 4 &&
          path[0] == 'v1' &&
          path[1] == 'menu-view') {
        await _menuView(req, path[2], path[3]);
      } else {
        await _reply(req, HttpStatus.notFound, {'error': 'not found'});
      }
    } catch (e) {
      try {
        await _reply(req, HttpStatus.internalServerError, {'error': '$e'});
      } catch (_) {
        // Response already started or socket gone.
      }
    }
  }

  Future<void> _pair(HttpRequest req) async {
    final body = await _readJson(req);
    final token = body?['token'];
    final deviceId = body?['deviceId'];
    final deviceName = body?['deviceName'];
    final pairing = _pairing;
    if (token is! String ||
        deviceId is! String ||
        deviceId.isEmpty ||
        deviceName is! String ||
        pairing == null ||
        DateTime.now().isAfter(pairing.expires) ||
        !sameSecret(token, pairing.token)) {
      await _reply(req, HttpStatus.forbidden, {
        'error': 'Pairing code is wrong or expired. Show a new one.',
      });
      return;
    }
    _pairing = null; // Single use.
    final secret = randomToken(32);
    _config = _config.copyWith(
      devices: [
        for (final d in _config.devices)
          if (d.id != deviceId) d,
        PairedDevice(
          id: deviceId,
          name: deviceName.trim().isEmpty ? 'Phone' : deviceName.trim(),
          secret: secret,
          pairedAt: DateTime.now(),
        ),
      ],
    );
    await saveConfig(_config);
    _changes.add(null);
    await _reply(req, HttpStatus.ok, {
      'pcId': _config.pcId,
      'pcName': pcName,
      'secret': secret,
    });
  }

  Future<void> _webPair(HttpRequest req) async {
    final body = await _readJson(req);
    final via = body?['via'];
    final deviceId = body?['deviceId'];
    final deviceName = body?['deviceName'];
    final browserKey = body?['publicKey'];
    final proof = body?['proof'];
    final code = _webCode;
    final codeLive = code != null && DateTime.now().isBefore(code.expires);
    final secret = switch (via) {
      'token' => _config.webKey,
      'code' when codeLive => code.code,
      _ => null,
    };
    final wellFormed =
        deviceId is String &&
        deviceId.isNotEmpty &&
        deviceId.length <= 64 &&
        deviceName is String &&
        browserKey is String &&
        proof is String;
    if (!wellFormed || secret == null) {
      await _reply(req, HttpStatus.forbidden, {
        'error': via == 'code' ? 'expired' : 'bad',
        'message': via == 'code'
            ? 'No code is shown on the PC right now. On the PC, press "Show '
                  'a code" in the Web remote card.'
            : 'Open the link from the PC (scan its QR code).',
      });
      return;
    }
    if (!WebPairing.sameProof(
      proof,
      WebPairing.browserProof(secret, deviceId, browserKey),
    )) {
      if (via == 'token') {
        // A 24-byte key cannot be guessed: no tries to count.
        await _reply(req, HttpStatus.forbidden, {
          'error': 'old',
          'message':
              'This link is old: the PC made a new one. Scan the QR '
              'code on the PC again.',
        });
        return;
      }
      final tries = code!.tries - 1;
      _webCode = tries <= 0
          ? null
          : (code: code.code, expires: code.expires, tries: tries);
      _changes.add(null);
      await _reply(req, HttpStatus.forbidden, {
        'error': 'wrong',
        'message': tries <= 0
            ? 'Too many wrong codes. On the PC, press "Show a code" again.'
            : 'Wrong code. $tries ${tries == 1 ? 'try' : 'tries'} left.',
      });
      return;
    }
    if (via == 'code') _webCode = null; // Single use.
    final keys = await WebPairing.newKeys();
    final String deviceSecret;
    try {
      deviceSecret = await WebPairing.deviceSecret(
        mySeed: keys.seed,
        theirPublicKey: browserKey,
        pairingSecret: secret,
        deviceId: deviceId,
      );
    } catch (_) {
      await _reply(req, HttpStatus.badRequest, {
        'error': 'key',
        'message': 'The browser sent a broken key. Try again.',
      });
      return;
    }
    final name = deviceName.trim();
    _config = _config.copyWith(
      devices: [
        for (final d in _config.devices)
          if (d.id != deviceId) d,
        PairedDevice(
          id: deviceId,
          name: name.isEmpty
              ? 'Browser'
              : name.substring(0, name.length.clamp(0, 60)),
          secret: deviceSecret,
          pairedAt: DateTime.now(),
          kind: DeviceKind.browser,
        ),
      ],
    );
    await saveConfig(_config);
    _changes.add(null);
    await _reply(req, HttpStatus.ok, {
      'pcId': _config.pcId,
      'pcName': pcName,
      'publicKey': keys.publicKey,
      'proof': WebPairing.pcProof(secret, browserKey, keys.publicKey),
    });
  }

  /// A session's token in `Authorization: Bearer`, or in `t=` where a
  /// header cannot be set (`<img>` in a browser).
  bool _loggedIn(HttpRequest req, {bool query = false}) {
    final auth = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final token = auth.startsWith('Bearer ')
        ? auth.substring(7)
        : query
        ? req.uri.queryParameters['t'] ?? ''
        : '';
    return token.isNotEmpty && _sessions.any((s) => sameSecret(s.token, token));
  }

  Future<void> _source(HttpRequest req) async {
    final allowed = sourceAllowed;
    if (allowed == null) {
      await _reply(req, HttpStatus.notFound, {'error': 'not found'});
      return;
    }
    if (!_loggedIn(req, query: true)) {
      await _reply(req, HttpStatus.unauthorized, {'error': 'log in first'});
      return;
    }
    var url = Uri.tryParse(req.uri.queryParameters['url'] ?? '');
    if (url == null || url.scheme != 'https' || !allowed(url)) {
      await _reply(req, HttpStatus.forbidden, {
        'error': 'This address is not a mod source.',
      });
      return;
    }
    final http = _sourceHttp ??= HttpClient()
      ..userAgent = 'MoeModManager/0.1 (web remote via PC)'
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      HttpClientResponse res;
      for (var hops = 0; ; hops++) {
        final out = await http.getUrl(url!);
        out.followRedirects = false;
        res = await out.close().timeout(const Duration(seconds: 30));
        if (!res.isRedirect) break;
        final next = res.headers.value(HttpHeaders.locationHeader);
        await res.drain<void>();
        url = next == null ? null : url.resolve(next);
        if (hops >= 3 ||
            url == null ||
            url.scheme != 'https' ||
            !allowed(url)) {
          await _reply(req, HttpStatus.badGateway, {
            'error': 'The mod source sent us somewhere else.',
          });
          return;
        }
      }
      final body = BytesBuilder(copy: false);
      await for (final chunk in res.timeout(const Duration(seconds: 30))) {
        body.add(chunk);
        if (body.length > maxSourceBytes) {
          await _reply(req, HttpStatus.badGateway, {'error': 'Too large.'});
          return;
        }
      }
      final type = res.headers.contentType;
      final keep =
          type != null &&
          (type.primaryType == 'image' || type.mimeType == 'application/json');
      req.response
        ..statusCode = res.statusCode
        ..headers.contentType = keep ? type : ContentType.binary
        ..headers.set(HttpHeaders.cacheControlHeader, 'private, max-age=300')
        ..headers.set('X-Content-Type-Options', 'nosniff')
        ..add(body.takeBytes());
      await req.response.close();
    } on TimeoutException {
      await _reply(req, HttpStatus.gatewayTimeout, {
        'error': 'The mod source did not answer in time.',
      });
    } on IOException catch (e) {
      await _reply(req, HttpStatus.badGateway, {
        'error': 'The PC cannot reach the mod source: $e',
      });
    }
  }

  Future<void> _menuView(HttpRequest req, String gameId, String modId) async {
    if (!_loggedIn(req)) {
      await _reply(req, HttpStatus.unauthorized, {'error': 'log in first'});
      return;
    }
    final view = menuViewOf?.call(gameId, modId);
    await (view == null
        ? _reply(req, HttpStatus.notFound, {'error': 'no menu'})
        : _reply(req, HttpStatus.ok, view.toJson()));
  }

  Future<void> _image(
    HttpRequest req,
    FutureOr<String?> Function() pathOf,
  ) async {
    if (!_loggedIn(req)) {
      await _reply(req, HttpStatus.unauthorized, {'error': 'log in first'});
      return;
    }
    final file = await pathOf();
    if (file == null || !await File(file).exists()) {
      await _reply(req, HttpStatus.notFound, {'error': 'no preview'});
      return;
    }
    final width = (int.tryParse(req.uri.queryParameters['w'] ?? '') ?? 256)
        .clamp(32, 1024);
    final stat = await File(file).stat();
    final etag =
        '"${stat.modified.millisecondsSinceEpoch.toRadixString(36)}-'
        '${stat.size.toRadixString(36)}-$width"';
    if (req.headers.value(HttpHeaders.ifNoneMatchHeader) == etag) {
      req.response.statusCode = HttpStatus.notModified;
      await req.response.close();
      return;
    }
    final key = '$file|$etag';
    var thumb = _thumbs[key];
    if (thumb == null) {
      thumb = await _thumbnailer(file, width);
      if (thumb == null) {
        await _reply(req, HttpStatus.notFound, {'error': 'unreadable'});
        return;
      }
      if (_thumbs.length > 300) _thumbs.remove(_thumbs.keys.first);
      _thumbs[key] = thumb;
    }
    req.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.parse(thumb.contentType)
      ..headers.set(HttpHeaders.etagHeader, etag)
      ..headers.set(HttpHeaders.cacheControlHeader, 'private, no-cache')
      ..add(thumb.bytes);
    await req.response.close();
  }

  // --- Socket -----------------------------------------------------------

  Future<void> _socket(HttpRequest req) async {
    if (!WebSocketTransformer.isUpgradeRequest(req)) {
      await _reply(req, HttpStatus.badRequest, {'error': 'websocket only'});
      return;
    }
    final address = req.connectionInfo?.remoteAddress.address ?? '?';
    final ws = await WebSocketTransformer.upgrade(req);
    ws.pingInterval = const Duration(seconds: 20);
    final nonce = randomToken(24);
    ws.add(
      _envelope(MessageType.challenge, {
        'nonce': nonce,
        'pcId': _config.pcId,
        'protocol': protocolVersion,
      }),
    );

    SyncSession? session;
    final timeout = Timer(_helloTimeout, () {
      if (session == null) ws.close(4408, 'No hello');
    });

    await for (final raw in ws.handleError((_) {})) {
      final Envelope msg;
      try {
        msg = Envelope.fromJson(
          jsonDecode(raw as String) as Map<String, Object?>,
        );
      } catch (_) {
        await ws.close(WebSocketStatus.invalidFramePayloadData, 'Bad message');
        break;
      }

      if (session == null) {
        session = await _login(ws, msg, nonce, address);
        timeout.cancel();
        if (session == null) break;
        continue;
      }

      switch (msg.type) {
        case MessageType.ping:
          ws.add(_envelope(MessageType.pong, const {}, replyTo: msg.id));
        case MessageType.resync:
          ws.add(_envelope(MessageType.snapshot, _current.toJson()));
        case MessageType.commandBatch:
          final s = session;
          final run = _commandQueue.then((_) => _runBatch(ws, msg, s));
          _commandQueue = run.catchError((_) {});
        default:
          ws.add(
            _envelope(MessageType.error, {
              'error': 'Not supported yet: ${msg.type}',
            }, replyTo: msg.id),
          );
      }
    }

    timeout.cancel();
    if (session != null) {
      _sessions.remove(session);
      _changes.add(null);
    }
  }

  Future<SyncSession?> _login(
    WebSocket ws,
    Envelope msg,
    String nonce,
    String address,
  ) async {
    final deviceId = msg.payload['deviceId'];
    final answer = msg.payload['answer'];
    final device = _config.devices.where((d) => d.id == deviceId).firstOrNull;
    if (msg.type != MessageType.hello ||
        device == null ||
        answer is! String ||
        !sameSecret(answer, answerChallenge(device.secret, nonce))) {
      ws.add(
        _envelope(MessageType.error, {
          'error': 'unpaired',
          'message': 'This phone is not paired with this PC. Pair it again.',
        }),
      );
      await ws.close(4401, 'Unpaired');
      return null;
    }
    if (msg.payload['protocol'] != protocolVersion) {
      ws.add(
        _envelope(MessageType.error, {
          'error': 'version',
          'message': 'Update the app: PC and phone speak different versions.',
        }),
      );
      await ws.close(4426, 'Version');
      return null;
    }

    final seen = device.seenNow();
    _config = _config.copyWith(
      devices: [for (final d in _config.devices) d.id == device.id ? seen : d],
    );
    unawaited(saveConfig(_config));

    final session = SyncSession._(seen, address, ws, randomToken(24));
    _sessions.add(session);
    _changes.add(null);
    ws.add(
      _envelope(MessageType.welcome, {
        'pcId': _config.pcId,
        'pcName': pcName,
        'rev': _current.rev,
        'session': session.token,
        'webBuild': ?_web.buildId,
      }, replyTo: msg.id),
    );
    // The phone keeps its mirror if it is already at this revision.
    if (msg.payload['lastRev'] != _current.rev) {
      ws.add(_envelope(MessageType.snapshot, _current.toJson()));
    }
    return session;
  }

  // --- Commands ---------------------------------------------------------

  Future<void> _runBatch(
    WebSocket ws,
    Envelope msg,
    SyncSession session,
  ) async {
    final results = await runCommands(msg.payload['commands'], session);
    if (ws.readyState != WebSocket.open) return;
    ws.add(
      _envelope(MessageType.commandResults, {
        'results': [for (final r in results) r.toJson()],
        'rev': _current.rev,
      }, replyTo: msg.id),
    );
  }

  /// Decodes [raw] (the batch's `commands` list), answers repeats with
  /// `duplicate`, and passes the rest to [onCommands]. Visible for tests.
  Future<List<CommandResult>> runCommands(
    Object? raw,
    SyncSession? session,
  ) async {
    if (raw is! List || raw.length > maxBatch) {
      return const [];
    }
    final results = List<CommandResult?>.filled(raw.length, null);
    final todo = <(int, Command)>[];
    final inBatch = <String>{};
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      final cmdId = item is Map ? item['cmdId'] : null;
      if (cmdId is! String) {
        results[i] = CommandResult(
          cmdId: '',
          status: CommandStatus.rejected,
          message: 'Command without id.',
        );
        continue;
      }
      if (_doneCommands.contains(cmdId) || !inBatch.add(cmdId)) {
        results[i] = CommandResult(
          cmdId: cmdId,
          status: CommandStatus.duplicate,
        );
        continue;
      }
      try {
        todo.add((i, Command.fromJson((item as Map).cast<String, Object?>())));
      } catch (_) {
        results[i] = CommandResult(
          cmdId: cmdId,
          status: CommandStatus.rejected,
          message: 'Unknown or broken command. Update the app.',
        );
      }
    }

    if (todo.isNotEmpty) {
      final handler = onCommands;
      List<CommandResult> answers;
      if (handler == null || session == null) {
        answers = [
          for (final (_, c) in todo)
            CommandResult(
              cmdId: c.cmdId,
              status: CommandStatus.rejected,
              message: 'This PC does not take commands.',
            ),
        ];
      } else {
        try {
          answers = await handler([for (final (_, c) in todo) c], session);
        } catch (e, s) {
          answers = const [];
          final report = ErrorReport.from(e, s, where: 'Run phone commands');
          for (final (i, c) in todo) {
            results[i] = CommandResult(
              cmdId: c.cmdId,
              status: CommandStatus.failed,
              message: report.message,
              detail: report.toJson(),
            );
          }
        }
      }
      for (var k = 0; k < todo.length && k < answers.length; k++) {
        final (i, c) = todo[k];
        final answer = answers[k];
        results[i] = answer.cmdId == c.cmdId
            ? answer
            : CommandResult(
                cmdId: c.cmdId,
                status: answer.status,
                message: answer.message,
                rev: answer.rev,
                detail: answer.detail,
              );
      }
      for (final (i, c) in todo) {
        results[i] ??= CommandResult(
          cmdId: c.cmdId,
          status: CommandStatus.failed,
          message: 'No answer from the PC.',
        );
        if (results[i]!.status == CommandStatus.applied) _remember(c.cmdId);
      }
    }
    return [for (final r in results) r!];
  }

  void _remember(String cmdId) {
    _doneCommands.add(cmdId);
    if (_doneCommands.length > rememberedCommands) {
      _doneCommands.remove(_doneCommands.first);
    }
  }

  // --- Helpers ----------------------------------------------------------

  static String _envelope(
    String type,
    Map<String, Object?> payload, {
    String? replyTo,
  }) => jsonEncode(
    Envelope(
      type: type,
      id: randomToken(12),
      replyTo: replyTo,
      payload: payload,
    ).toJson(),
  );

  static Future<void> _redirect(HttpRequest req, String to) async {
    req.response
      ..statusCode = HttpStatus.found
      ..headers.set(HttpHeaders.locationHeader, to);
    await req.response.close();
  }

  static Future<Map<String, Object?>?> _readJson(HttpRequest req) async {
    try {
      final text = await utf8.decoder.bind(req.take(64 * 1024)).join();
      return jsonDecode(text) as Map<String, Object?>;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _reply(
    HttpRequest req,
    int status,
    Map<String, Object?> body,
  ) async {
    req.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await req.response.close();
  }

  static Future<({List<int> bytes, String contentType})?> _rawImage(
    String path,
    int width,
  ) async {
    final type = switch (p.extension(path).toLowerCase()) {
      '.png' => 'image/png',
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.webp' => 'image/webp',
      '.gif' => 'image/gif',
      _ => 'application/octet-stream',
    };
    return (bytes: await File(path).readAsBytes(), contentType: type);
  }

  /// This PC's LAN IPv4 addresses, private ranges first.
  static Future<List<String>> lanAddresses() async {
    final list = <String>[];
    for (final ni in await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    )) {
      for (final a in ni.addresses) {
        if (a.isLoopback || a.isLinkLocal) continue;
        list.add(a.address);
      }
    }
    int rank(String ip) => ip.startsWith('192.168.')
        ? 0
        : ip.startsWith('10.')
        ? 1
        : RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip)
        ? 2
        : 3;
    list.sort((a, b) => rank(a).compareTo(rank(b)));
    return list.isEmpty ? ['127.0.0.1'] : list;
  }
}
