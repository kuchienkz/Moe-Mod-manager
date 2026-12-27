import 'dart:convert';
import 'dart:io';

import 'package:basic_utils/basic_utils.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/moe_sync.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late ServerIdentity identity;
  late Directory tmp;
  late String webRoot;
  final servers = <SyncServer>[];
  final http = HttpClient();

  setUpAll(() => identity = ServerIdentity.generate());

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('moe_web_test_');
    webRoot = p.join(tmp.path, 'web');
    await Directory(p.join(webRoot, 'assets')).create(recursive: true);
    await File(p.join(webRoot, 'index.html')).writeAsString('<p>remote</p>');
    await File(p.join(webRoot, 'main.dart.js')).writeAsString('main();');
    await File(p.join(webRoot, 'assets', 'a.json')).writeAsString('{}');
    await File(p.join(tmp.path, 'secret.txt')).writeAsString('no');
  });

  tearDown(() async {
    for (final s in servers) {
      await s.stop();
    }
    servers.clear();
    await tmp.delete(recursive: true);
  });

  Future<SyncServer> start(
    WebRemoteMode mode, {
    int webPort = 0,
    String? root,
    bool Function(Uri)? sourceAllowed,
    HttpClient? sourceClient,
  }) async {
    final server = SyncServer(
      config: DesktopSyncConfig(pcId: 'pc1', identity: identity),
      saveConfig: (_) async {},
      pcName: 'Test PC',
      previewPathOf: (_, _) => null,
      port: 0,
      webMode: mode,
      webPort: webPort,
      webRoot: root ?? webRoot,
      sourceAllowed: sourceAllowed,
      sourceClient: sourceClient,
    );
    servers.add(server);
    await server.start(address: InternetAddress.loopbackIPv4);
    return server;
  }

  Future<(int, String, HttpHeaders)> get(
    int port,
    String path, {
    String method = 'GET',
    Map<String, String> headers = const {},
  }) async {
    final req = await http.open(method, '127.0.0.1', port, path);
    req.followRedirects = false;
    headers.forEach(req.headers.set);
    final res = await req.close();
    final body = await utf8.decoder.bind(res).join();
    return (res.statusCode, body, res.headers);
  }

  group('http mode', () {
    test('serves the page on its own port', () async {
      final s = await start(WebRemoteMode.http);
      final port = s.boundWebPort!;
      expect(port, isNot(s.boundPort));

      final (code, body, headers) = await get(port, '/web/');
      expect(code, HttpStatus.ok);
      expect(body, endsWith('<p>remote</p>'));
      expect(headers.contentType?.mimeType, 'text/html');
      expect(headers.value('x-content-type-options'), 'nosniff');

      final (jsCode, js, jsHeaders) = await get(port, '/web/main.dart.js');
      expect(jsCode, HttpStatus.ok);
      expect(js, 'main();');
      expect(jsHeaders.contentType?.mimeType, 'text/javascript');

      expect((await get(port, '/web/assets/a.json')).$1, HttpStatus.ok);
    });

    test('redirects to /web/', () async {
      final s = await start(WebRemoteMode.http);
      for (final path in ['/', '/web']) {
        final (code, _, headers) = await get(s.boundWebPort!, path);
        expect(code, HttpStatus.found, reason: path);
        expect(headers.value('location'), '/web/', reason: path);
      }
    });

    test('app routes get index.html, missing files 404', () async {
      final s = await start(WebRemoteMode.http);
      final port = s.boundWebPort!;
      expect(
        (await get(port, '/web/library/zzz')).$2,
        endsWith('<p>remote</p>'),
      );
      expect((await get(port, '/web/nope.js')).$1, HttpStatus.notFound);
    });

    test('never leaves the web folder', () async {
      final s = await start(WebRemoteMode.http);
      final port = s.boundWebPort!;
      for (final path in [
        '/web/../secret.txt',
        '/web/%2e%2e/secret.txt',
        '/web/assets/%2e%2e/%2e%2e/secret.txt',
        '/web/..%5csecret.txt',
      ]) {
        final (code, body, _) = await get(port, path);
        expect(body, isNot('no'), reason: path);
        expect(code, isNot(HttpStatus.ok), reason: path);
      }
      expect(WebFiles(webRoot).resolve(['..', 'secret.txt']), isNull);
    });

    test('ETag gives 304', () async {
      final s = await start(WebRemoteMode.http);
      final port = s.boundWebPort!;
      final (_, _, headers) = await get(port, '/web/main.dart.js');
      final etag = headers.value('etag')!;
      final (code, _, _) = await get(
        port,
        '/web/main.dart.js',
        headers: {'if-none-match': etag},
      );
      expect(code, HttpStatus.notModified);
    });

    test('the page carries the build id; a new build changes it', () async {
      final s = await start(WebRemoteMode.http);
      final port = s.boundWebPort!;
      final build = WebFiles(webRoot).buildId!;
      final (_, body, headers) = await get(port, '/web/');
      expect(body, contains('<meta name="moe-build" content="$build">'));
      final etag = headers.value('etag')!;

      // A new build: the page's ETag changes, so no stale 304.
      await File(p.join(webRoot, 'main.dart.js'))
          .writeAsString('main(); // v2');
      final newBuild = WebFiles(webRoot).buildId!;
      expect(newBuild, isNot(build));
      final (code, again, _) = await get(
        port,
        '/web/',
        headers: {'if-none-match': etag},
      );
      expect(code, HttpStatus.ok);
      expect(again, contains('content="$newBuild"'));
    });

    test('meta goes in the head', () {
      expect(
        WebFiles.withBuildMeta(
          '<html><head><title>x</title></head></html>',
          'b1',
        ),
        '<html><head><title>x</title>  <meta name="moe-build" content="b1">\n'
        '</head></html>',
      );
    });

    test('no phone pairing on the plain port', () async {
      final s = await start(WebRemoteMode.http);
      await s.startPairing();
      final (code, _, _) = await get(
        s.boundWebPort!,
        '/v1/pair',
        method: 'POST',
      );
      expect(code, HttpStatus.notFound);
    });

    test('socket and pictures are on the plain port', () async {
      final s = await start(WebRemoteMode.http);
      final ws = await WebSocket.connect(
        'ws://127.0.0.1:${s.boundWebPort}/v1/ws',
      );
      final first = jsonDecode(await ws.first as String) as Map;
      expect(first['t'], 'challenge');
      await ws.close();

      final (code, _, _) = await get(s.boundWebPort!, '/v1/preview/zzz/a');
      expect(code, HttpStatus.unauthorized);
    });

    test('a taken port is reported, not swapped', () async {
      final blocker = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(blocker.close);
      final s = await start(WebRemoteMode.http, webPort: blocker.port);
      expect(s.boundWebPort, isNull);
      expect(s.webError, contains('${blocker.port}'));
      expect(s.boundPort, isNotNull); // Phones still work.
      expect(await s.webLinks(), isEmpty);
    });

    test('without a web build: a page that says so', () async {
      final s = await start(
        WebRemoteMode.http,
        root: p.join(tmp.path, 'missing'),
      );
      final (code, body, _) = await get(s.boundWebPort!, '/web/');
      expect(code, HttpStatus.serviceUnavailable);
      expect(body, contains('not installed'));
    });

    test('links point at the web port', () async {
      final s = await start(WebRemoteMode.http);
      final links = await s.webLinks();
      expect(links, isNotEmpty);
      for (final l in links) {
        expect(l.scheme, 'http');
        expect(l.port, s.boundWebPort);
        expect(l.path, '/web/');
      }
    });

    test('stop closes the web port', () async {
      final s = await start(WebRemoteMode.http);
      final port = s.boundWebPort!;
      await s.stop();
      expect(s.boundWebPort, isNull);
      await expectLater(
        Socket.connect('127.0.0.1', port),
        throwsA(isA<SocketException>()),
      );
    });
  });

  test('off: no web port, no page', () async {
    final s = await start(WebRemoteMode.off);
    expect(s.boundWebPort, isNull);
    expect(await s.webLinks(), isEmpty);
  });

  group('https mode', () {
    Future<SyncServer> startHttps(
      List<DesktopSyncConfig> saved, {
      DesktopSyncConfig? config,
    }) async {
      final server = SyncServer(
        config: config ?? DesktopSyncConfig(pcId: 'pc1', identity: identity),
        saveConfig: (c) async => saved.add(c),
        pcName: 'Test PC',
        previewPathOf: (_, _) => null,
        port: 0,
        webMode: WebRemoteMode.https,
        webPort: 0,
        webRoot: webRoot,
      );
      servers.add(server);
      await server.start(address: InternetAddress.loopbackIPv4);
      return server;
    }

    test('the web port serves the page with its own certificate', () async {
      final saved = <DesktopSyncConfig>[];
      final s = await startHttps(saved);
      final cert = s.config.webCert!;
      expect(saved.last.webCert, same(cert));
      expect(cert.ips, contains('127.0.0.1'));
      expect(cert.ips, containsAll(await SyncServer.lanAddresses()));
      expect(s.webCertFingerprint, cert.fingerprint);
      expect(cert.fingerprint, isNot(identity.fingerprint));

      // Trusting only this certificate, by address: the name matches.
      final client = HttpClient(
        context: SecurityContext(withTrustedRoots: false)
          ..setTrustedCertificatesBytes(utf8.encode(cert.certPem)),
      );
      addTearDown(client.close);
      final res = await (await client.getUrl(
        Uri.parse('https://127.0.0.1:${s.boundWebPort}/web/'),
      )).close();
      expect(res.statusCode, HttpStatus.ok);
      expect(await utf8.decoder.bind(res).join(), endsWith('<p>remote</p>'));

      final links = await s.webLinks();
      expect(links.first.scheme, 'https');
      expect(links.first.port, s.boundWebPort);
    });

    test(
      'the phones\' port serves no page, the web port no phone pairing',
      () async {
        final s = await startHttps([]);
        final client = HttpClient()..badCertificateCallback = (_, _, _) => true;
        addTearDown(client.close);
        Future<int> status(String method, int port, String path) async {
          final req = await client.openUrl(
            method,
            Uri.parse('https://127.0.0.1:$port$path'),
          );
          if (method == 'POST') req.write('{}');
          final res = await req.close();
          await res.drain<void>();
          return res.statusCode;
        }

        expect(await status('GET', s.boundPort!, '/web/'), HttpStatus.notFound);
        expect(
          await status('POST', s.boundWebPort!, '/v1/pair'),
          HttpStatus.notFound,
        );
      },
    );

    test('the certificate is kept, and made again for a new address', () async {
      final saved = <DesktopSyncConfig>[];
      final first = await startHttps(saved);
      final cert = first.config.webCert!;
      await first.stop();

      final again = await startHttps(saved, config: first.config);
      expect(again.config.webCert, same(cert));
      await again.stop();

      // Made when the PC had another address only: the old address stays.
      final old = WebCertificate.generate(['192.0.2.7']);
      final moved = await startHttps(
        saved,
        config: first.config.copyWith(webCert: old),
      );
      final made = moved.config.webCert!;
      expect(made.fingerprint, isNot(old.fingerprint));
      expect(made.ips, containsAll(['127.0.0.1', '192.0.2.7']));
    });
  });

  group('web certificate', () {
    test('names, usage and validity', () {
      final now = DateTime.utc(2026, 1, 1);
      final c = WebCertificate.generate([
        '192.168.1.20',
        '10.0.0.5',
        'nope',
        '::1',
      ], now: now);
      expect(c.ips, ['192.168.1.20', '10.0.0.5']);
      expect(
        c.notAfter,
        now.add(const Duration(days: WebCertificate.validDays)),
      );
      expect(WebCertificate.validDays, lessThanOrEqualTo(825));

      final x = X509Utils.x509CertificateFromPem(c.certPem);
      expect(
        x.tbsCertificate!.extensions!.subjectAlternativNames!,
        containsAll(['localhost', '192.168.1.20', '10.0.0.5']),
      );
      expect(
        x.tbsCertificate!.extensions!.extKeyUsage!,
        contains(ExtendedKeyUsage.SERVER_AUTH),
      );
    });

    test('fits: every address, not near expiry', () {
      final now = DateTime.utc(2026, 1, 1);
      final c = WebCertificate.generate([
        '192.168.1.20',
        '127.0.0.1',
      ], now: now);
      expect(c.fits(['192.168.1.20'], now: now), isTrue);
      expect(c.fits(['192.168.1.21'], now: now), isFalse);
      final late = c.notAfter.subtract(const Duration(days: 29));
      expect(c.fits(['192.168.1.20'], now: late), isFalse);
    });

    test('survives sync.json', () async {
      final file = File(p.join(tmp.path, 'sync.json'));
      final c = WebCertificate.generate(['192.168.1.20']);
      await DesktopSyncConfig(
        pcId: 'pc1',
        identity: identity,
        webCert: c,
      ).save(file);
      final back = (await DesktopSyncConfig.loadOrCreate(file)).webCert!;
      expect(back.fingerprint, c.fingerprint);
      expect(back.ips, c.ips);
      expect(back.notAfter, c.notAfter);
      // It works as a TLS identity.
      expect(back.securityContext, isNotNull);
    });

    test('a damaged one costs nothing else', () async {
      final file = File(p.join(tmp.path, 'sync.json'));
      await DesktopSyncConfig(
        pcId: 'pc1',
        identity: identity,
        webKey: 'k',
      ).save(file);
      final j = jsonDecode(await file.readAsString()) as Map<String, Object?>;
      j['webCert'] = {'cert': 1};
      await file.writeAsString(jsonEncode(j));
      final back = await DesktopSyncConfig.loadOrCreate(file);
      expect(back.webCert, isNull);
      expect(back.webKey, 'k');
      expect(back.pcId, 'pc1');
    });
  });

  group('browser pairing', () {
    Future<PairedPc> pair(
      SyncServer s, {
      String? token,
      String? code,
      String id = 'browser1',
    }) => SyncClient.pairBrowser(
      host: '127.0.0.1',
      port: s.boundWebPort!,
      token: token,
      code: code,
      deviceId: id,
      deviceName: 'Tablet',
      transport: PlainTransport(),
    );

    test('the link is the key: pairs, keeps working, then log in', () async {
      final s = await start(WebRemoteMode.http);
      final links = await s.webLinks();
      expect(links, isNotEmpty);
      expect(links.first.fragment, startsWith('pair='));
      final key = links.first.fragment.split('=').last;
      expect(key, s.config.webKey);

      final pc = await pair(s, token: key);
      expect(pc.pcId, 'pc1');
      final device = s.config.devices.single;
      expect(device.kind, DeviceKind.browser);
      expect(device.name, 'Tablet');
      expect(device.secret, pc.secret); // Derived on both sides.

      // Reusable: a second browser, and the first one again.
      await pair(s, token: key, id: 'browser2');
      final again = await pair(s, token: key);
      expect(s.config.devices, hasLength(2));
      expect(again.secret, isNot(pc.secret));

      final client = SyncClient(again, transport: PlainTransport())..start();
      addTearDown(client.dispose);
      await client.changes
          .firstWhere((_) => client.status == LinkStatus.online)
          .timeout(const Duration(seconds: 10));
      // The welcome says which page build the PC serves.
      expect(client.webBuild, WebFiles(webRoot).buildId);
    });

    test('a new link locks out old links and paired browsers', () async {
      final s = await start(WebRemoteMode.http);
      final old = s.config.webKey!;
      final pc = await pair(s, token: old);
      final client = SyncClient(pc, transport: PlainTransport())..start();
      addTearDown(client.dispose);
      await client.changes
          .firstWhere((_) => client.status == LinkStatus.online)
          .timeout(const Duration(seconds: 10));

      await s.newWebLink();
      expect(s.config.webKey, isNot(old));
      expect(s.config.devices, isEmpty);
      await client.changes
          .firstWhere((_) => client.status == LinkStatus.unpaired)
          .timeout(const Duration(seconds: 10));
      await expectLater(
        pair(s, token: old),
        throwsA(
          isA<SyncException>().having(
            (e) => e.message,
            'message',
            contains('old'),
          ),
        ),
      );
      await pair(s, token: s.config.webKey);
    });

    test('the key survives a restart', () async {
      DesktopSyncConfig? saved;
      final first = SyncServer(
        config: DesktopSyncConfig(pcId: 'pc1', identity: identity),
        saveConfig: (c) async => saved = c,
        pcName: 'Test PC',
        previewPathOf: (_, _) => null,
        port: 0,
        webMode: WebRemoteMode.http,
        webPort: 0,
      );
      servers.add(first);
      await first.start(address: InternetAddress.loopbackIPv4);
      expect(saved?.webKey, isNotNull);
      final file = File(p.join(tmp.path, 'sync.json'));
      await saved!.save(file);
      expect(
        (await DesktopSyncConfig.loadOrCreate(file)).webKey,
        saved!.webKey,
      );
    });

    test('by code; wrong codes run out', () async {
      final s = await start(WebRemoteMode.http);
      await expectLater(
        pair(s, code: '123456'),
        throwsA(
          isA<SyncException>().having(
            (e) => e.message,
            'message',
            contains('Show a code'),
          ),
        ),
      );
      var shown = s.showWebCode();
      final wrong = shown.code == '000000' ? '111111' : '000000';
      for (var i = WebPairing.maxCodeTries - 1; i >= 0; i--) {
        await expectLater(
          pair(s, code: wrong),
          throwsA(
            isA<SyncException>().having(
              (e) => e.message,
              'message',
              i == 0 ? contains('Too many') : contains('$i'),
            ),
          ),
        );
      }
      expect(s.webCodeExpires, isNull);
      await expectLater(
        pair(s, code: shown.code),
        throwsA(isA<SyncException>()),
      );

      shown = s.showWebCode();
      final pc = await pair(s, code: shown.code);
      expect(s.config.devices.single.secret, pc.secret);
      expect(s.webCodeExpires, isNull); // Single use.
    });

    test('device secrets match on both sides', () async {
      final a = await WebPairing.newKeys();
      final b = await WebPairing.newKeys();
      final one = await WebPairing.deviceSecret(
        mySeed: a.seed,
        theirPublicKey: b.publicKey,
        pairingSecret: 't',
        deviceId: 'd',
      );
      final two = await WebPairing.deviceSecret(
        mySeed: b.seed,
        theirPublicKey: a.publicKey,
        pairingSecret: 't',
        deviceId: 'd',
      );
      expect(one, two);
      final other = await WebPairing.deviceSecret(
        mySeed: b.seed,
        theirPublicKey: a.publicKey,
        pairingSecret: 'u',
        deviceId: 'd',
      );
      expect(other, isNot(one));
    });

    test('not on the TLS port in http mode', () async {
      final s = await start(WebRemoteMode.http);
      final client = HttpClient()..badCertificateCallback = (_, _, _) => true;
      addTearDown(client.close);
      final req = await client.postUrl(
        Uri.parse('https://127.0.0.1:${s.boundPort}/v1/web-pair'),
      );
      req.write('{}');
      final res = await req.close();
      await res.drain<void>();
      expect(res.statusCode, HttpStatus.notFound);
    });
  });

  group('mod source pass-through', () {
    late HttpServer site;
    final asked = <String>[];

    setUp(() async {
      asked.clear();
      site = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        identity.securityContext,
      );
      site.listen((req) async {
        asked.add(req.uri.path);
        final res = req.response;
        switch (req.uri.path) {
          case '/ok/json':
            res.headers.contentType = ContentType.json;
            res.write('{"a":1}');
          case '/ok/img':
            res.headers.contentType = ContentType('image', 'png');
            res.add([1, 2, 3]);
          case '/ok/page':
            res.headers.contentType = ContentType.html;
            res.write('<script>x</script>');
          case '/ok/hop':
            await res.redirect(Uri.parse('/ok/json'));
            return;
          case '/ok/away':
            await res.redirect(Uri.parse('/no/json'));
            return;
          case '/ok/big':
            res.add(List.filled(SyncServer.maxSourceBytes + 10, 0));
          default:
            res.statusCode = 404;
        }
        await res.close();
      });
    });
    tearDown(() => site.close(force: true));

    Uri at(String path) => Uri.parse('https://127.0.0.1:${site.port}$path');

    Future<(SyncServer, SyncClient)> online() async {
      final s = await start(
        WebRemoteMode.http,
        sourceAllowed: (u) =>
            u.host == '127.0.0.1' && u.path.startsWith('/ok/'),
        sourceClient: HttpClient()..badCertificateCallback = (_, _, _) => true,
      );
      final pc = await SyncClient.pairBrowser(
        host: '127.0.0.1',
        port: s.boundWebPort!,
        token: s.config.webKey,
        deviceId: 'b',
        deviceName: 'B',
        transport: PlainTransport(),
      );
      final c = SyncClient(pc, transport: PlainTransport())..start();
      addTearDown(c.dispose);
      await c.changes
          .firstWhere((_) => c.status == LinkStatus.online)
          .timeout(const Duration(seconds: 10));
      return (s, c);
    }

    test('passes allowed answers on, follows allowed redirects', () async {
      final (_, c) = await online();
      final json = await c.sourceGet(at('/ok/json'));
      expect(json.status, 200);
      expect(utf8.decode(json.body), '{"a":1}');
      expect((await c.sourceGet(at('/ok/img'))).body, [1, 2, 3]);
      expect(utf8.decode((await c.sourceGet(at('/ok/hop'))).body), '{"a":1}');
      expect((await c.sourceGet(at('/ok/missing'))).status, 404);
    });

    test('refuses other addresses, redirects away and big answers', () async {
      final (_, c) = await online();
      expect((await c.sourceGet(at('/no/json'))).status, 403);
      final plain = Uri.parse('http://127.0.0.1:${site.port}/ok/json');
      expect((await c.sourceGet(plain)).status, 403);
      expect((await c.sourceGet(at('/ok/away'))).status, 502);
      expect(asked, isNot(contains('/no/json')));
      expect((await c.sourceGet(at('/ok/big'))).status, 502);
    });

    test('pages are not passed on as HTML; token in the query', () async {
      final (s, c) = await online();
      final http = HttpClient();
      addTearDown(http.close);
      final req = await http.getUrl(
        Uri.parse('http://127.0.0.1:${s.boundWebPort}/v1/source').replace(
          queryParameters: {'url': '${at('/ok/page')}', 't': c.session!},
        ),
      );
      final res = await req.close();
      await res.drain<void>();
      expect(res.statusCode, 200);
      expect(res.headers.contentType?.mimeType, 'application/octet-stream');
    });

    test('needs a session; off without an allow list', () async {
      final s = await start(WebRemoteMode.http, sourceAllowed: (_) => true);
      final url = Uri.encodeQueryComponent('${at('/ok/json')}');
      final (code, _, _) = await get(
        s.boundWebPort!,
        '/v1/source?url=$url&t=x',
      );
      expect(code, HttpStatus.unauthorized);
      final off = await start(WebRemoteMode.http);
      expect(
        (await get(off.boundWebPort!, '/v1/source?url=$url')).$1,
        HttpStatus.notFound,
      );
      expect(asked, isEmpty);
    });
  });

  test('a PC on another protocol version: outdated, no retrying', () async {
    // A fake PC that refuses every hello for its version.
    final fake = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => fake.close(force: true));
    var hellos = 0;
    fake.listen((req) async {
      final ws = await WebSocketTransformer.upgrade(req);
      ws.add(
        jsonEncode(
          Envelope(
            type: MessageType.challenge,
            id: 'c',
            payload: const {'nonce': 'n', 'pcId': 'pc1', 'protocol': 99},
          ).toJson(),
        ),
      );
      await for (final _ in ws) {
        hellos++;
        ws.add(
          jsonEncode(
            Envelope(
              type: MessageType.error,
              id: 'e',
              payload: const {'error': 'version', 'message': 'Update.'},
            ).toJson(),
          ),
        );
        await ws.close(4426, 'Version');
      }
    });
    final client = SyncClient(
      PairedPc(
        pcId: 'pc1',
        pcName: 'PC',
        hosts: const ['127.0.0.1'],
        port: fake.port,
        fingerprint: '',
        deviceId: 'd',
        secret: 's',
      ),
      transport: PlainTransport(),
    )..start();
    addTearDown(client.dispose);
    await client.changes
        .firstWhere((_) => client.status == LinkStatus.outdated)
        .timeout(const Duration(seconds: 10));
    expect(client.error, 'Update.');
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(hellos, 1);
    expect(client.status, LinkStatus.outdated);
  });
}

/// Plain HTTP and ws://, as a browser on an HTTP page talks.
final class PlainTransport implements SyncTransport {
  final _http = HttpClient();

  @override
  Future<LinkSocket> connect(String host, int port) async =>
      _Socket(await WebSocket.connect('ws://$host:$port/v1/ws'));

  @override
  Future<HttpAnswer> get(
    String host,
    int port,
    String path, {
    Map<String, String> query = const {},
    Map<String, String> headers = const {},
  }) async {
    final req = await _http.getUrl(
      Uri(
        scheme: 'http',
        host: host,
        port: port,
        path: path,
        queryParameters: query.isEmpty ? null : query,
      ),
    );
    headers.forEach(req.headers.set);
    return _read(await req.close());
  }

  @override
  Future<HttpAnswer> postJson(
    String host,
    int port,
    String path,
    String json,
  ) async {
    final req = await _http.postUrl(
      Uri(scheme: 'http', host: host, port: port, path: path),
    );
    req.write(json);
    return _read(await req.close());
  }

  static Future<HttpAnswer> _read(HttpClientResponse res) async {
    final body = <int>[];
    await for (final c in res) {
      body.addAll(c);
    }
    return (status: res.statusCode, etag: null, body: body);
  }

  @override
  void close() => _http.close(force: true);
}

final class _Socket implements LinkSocket {
  _Socket(this._ws);

  final WebSocket _ws;

  @override
  late final Stream<String> messages = _ws.cast<String>();

  @override
  void send(String text) => _ws.add(text);

  @override
  Future<void> close() => _ws.close();
}
