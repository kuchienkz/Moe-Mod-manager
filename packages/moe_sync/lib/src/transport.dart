/// One open message socket to the PC (text frames only).
abstract interface class LinkSocket {
  /// Incoming text messages. Ends when the socket closes.
  Stream<String> get messages;

  void send(String text);

  Future<void> close();
}

/// An HTTP answer, body read in full.
typedef HttpAnswer = ({int status, String? etag, List<int> body});

/// How the client reaches the PC: pinned TLS from the phone app
/// (`IoTransport`), or the page's own origin from a browser
/// (`BrowserTransport`).
abstract interface class SyncTransport {
  /// Opens `/v1/ws` on [host]:[port].
  Future<LinkSocket> connect(String host, int port);

  /// `GET` [path] on [host]:[port].
  Future<HttpAnswer> get(
    String host,
    int port,
    String path, {
    Map<String, String> query = const {},
    Map<String, String> headers = const {},
  });

  /// `POST` [json] (already encoded) to [path] on [host]:[port].
  Future<HttpAnswer> postJson(String host, int port, String path, String json);

  void close();
}
