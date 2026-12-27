import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'transport.dart';

/// The browser's transport for the web remote. The page comes from the
/// PC, so it talks to its own origin: `ws://` on a plain HTTP page,
/// `wss://` on HTTPS. No pinning: the browser checks the certificate.
final class BrowserTransport implements SyncTransport {
  BrowserTransport({bool? secure})
    : _secure = secure ?? web.window.location.protocol == 'https:';

  final bool _secure;

  Uri _uri(String host, int port, String path, [Map<String, String>? q]) => Uri(
    scheme: _secure ? 'https' : 'http',
    host: host,
    port: port,
    path: path,
    queryParameters: q == null || q.isEmpty ? null : q,
  );

  @override
  Future<LinkSocket> connect(String host, int port) async {
    final url = Uri(
      scheme: _secure ? 'wss' : 'ws',
      host: host,
      port: port,
      path: '/v1/ws',
    ).toString();
    final socket = _WebSocket(web.WebSocket(url));
    await socket.opened;
    return socket;
  }

  @override
  Future<HttpAnswer> get(
    String host,
    int port,
    String path, {
    Map<String, String> query = const {},
    Map<String, String> headers = const {},
  }) async {
    final h = web.Headers();
    headers.forEach((k, v) => h.set(k, v));
    return _fetch(
      _uri(host, port, path, query),
      web.RequestInit(method: 'GET', headers: h, cache: 'no-store'),
    );
  }

  @override
  Future<HttpAnswer> postJson(String host, int port, String path, String json) {
    final h = web.Headers()..set('Content-Type', 'application/json');
    return _fetch(
      _uri(host, port, path),
      web.RequestInit(method: 'POST', headers: h, body: json.toJS),
    );
  }

  static Future<HttpAnswer> _fetch(Uri url, web.RequestInit init) async {
    final res = await web.window.fetch(url.toString().toJS, init).toDart;
    final buffer = await res.arrayBuffer().toDart;
    return (
      status: res.status,
      etag: res.headers.get('ETag'),
      body: Uint8List.view(buffer.toDart),
    );
  }

  @override
  void close() {}
}

final class _WebSocket implements LinkSocket {
  _WebSocket(this._ws) {
    _ws.onopen = ((web.Event _) {
      if (!_open.isCompleted) _open.complete();
    }).toJS;
    _ws.onmessage = ((web.MessageEvent e) {
      final data = e.data;
      if (data.isA<JSString>()) _messages.add((data as JSString).toDart);
    }).toJS;
    _ws.onerror = ((web.Event _) {
      if (!_open.isCompleted) {
        _open.completeError(StateError('Cannot open the socket.'));
      }
    }).toJS;
    _ws.onclose = ((web.CloseEvent _) {
      if (!_open.isCompleted) {
        _open.completeError(StateError('Socket closed.'));
      }
      _messages.close();
    }).toJS;
  }

  final web.WebSocket _ws;
  final _open = Completer<void>();
  final _messages = StreamController<String>();

  Future<void> get opened => _open.future;

  @override
  Stream<String> get messages => _messages.stream;

  @override
  void send(String text) => _ws.send(text.toJS);

  @override
  Future<void> close() async {
    if (_ws.readyState <= web.WebSocket.OPEN) _ws.close();
  }
}
