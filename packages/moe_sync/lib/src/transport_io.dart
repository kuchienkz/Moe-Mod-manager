import 'dart:async';
import 'dart:io';

import 'identity.dart';
import 'transport.dart';

/// The phone app's transport: `wss://` and `https://`, trusting only the
/// PC certificate whose SHA-256 is [fingerprint].
final class IoTransport implements SyncTransport {
  IoTransport(String fingerprint) : _http = pinnedClient(fingerprint);

  final HttpClient _http;

  @override
  Future<LinkSocket> connect(String host, int port) async {
    final ws = await WebSocket.connect(
      Uri(scheme: 'wss', host: host, port: port, path: '/v1/ws').toString(),
      customClient: _http,
    );
    ws.pingInterval = const Duration(seconds: 20);
    return _IoSocket(ws);
  }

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
        scheme: 'https',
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
      Uri(scheme: 'https', host: host, port: port, path: path),
    );
    req.headers.contentType = ContentType.json;
    req.write(json);
    return _read(await req.close());
  }

  static Future<HttpAnswer> _read(HttpClientResponse res) async {
    final body = <int>[];
    await for (final chunk in res) {
      body.addAll(chunk);
    }
    return (
      status: res.statusCode,
      etag: res.headers.value(HttpHeaders.etagHeader),
      body: body,
    );
  }

  @override
  void close() => _http.close(force: true);
}

final class _IoSocket implements LinkSocket {
  _IoSocket(this._ws);

  final WebSocket _ws;

  @override
  late final Stream<String> messages = _ws
      .where((m) => m is String)
      .cast<String>();

  @override
  void send(String text) => _ws.add(text);

  @override
  Future<void> close() async {
    await _ws.close();
  }
}
