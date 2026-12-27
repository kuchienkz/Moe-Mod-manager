import 'dart:async';
import 'dart:convert';

import 'package:moe_core/moe_core.dart' show MenuView;
import 'package:moe_protocol/moe_protocol.dart';

import 'tokens.dart';
import 'transport.dart';
import 'web_pair.dart';
import 'transport_default.dart'
    if (dart.library.io) 'transport_default_io.dart'
    if (dart.library.js_interop) 'transport_default_web.dart';

/// What the phone keeps about its PC after pairing. Holds the secret:
/// store it in secure storage.
final class PairedPc {
  const PairedPc({
    required this.pcId,
    required this.pcName,
    required this.hosts,
    required this.port,
    required this.fingerprint,
    required this.deviceId,
    required this.secret,
  });

  final String pcId;
  final String pcName;

  /// Addresses to try, last one that worked first.
  final List<String> hosts;
  final int port;
  final String fingerprint;
  final String deviceId;
  final String secret;

  PairedPc withHostFirst(String host) => PairedPc(
    pcId: pcId,
    pcName: pcName,
    hosts: [host, ...hosts.where((h) => h != host)].take(maxHosts).toList(),
    port: port,
    fingerprint: fingerprint,
    deviceId: deviceId,
    secret: secret,
  );

  /// Addresses kept; older ones fall off as discovery finds new ones.
  static const maxHosts = 8;

  Map<String, Object?> toJson() => {
    'pcId': pcId,
    'pcName': pcName,
    'hosts': hosts,
    'port': port,
    'fingerprint': fingerprint,
    'deviceId': deviceId,
    'secret': secret,
  };

  factory PairedPc.fromJson(Map<String, Object?> json) => PairedPc(
    pcId: json['pcId']! as String,
    pcName: json['pcName']! as String,
    hosts: [...(json['hosts']! as List).cast<String>()],
    port: json['port']! as int,
    fingerprint: json['fingerprint']! as String,
    deviceId: json['deviceId']! as String,
    secret: json['secret']! as String,
  );
}

/// A pairing or connection problem worth showing as is.
final class SyncException implements Exception {
  const SyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

enum LinkStatus {
  /// Not trying (stopped).
  idle,
  connecting,
  online,

  /// Tried every address; retrying after a pause.
  offline,

  /// The PC no longer knows this phone. Stops retrying.
  unpaired,

  /// The PC speaks another protocol version: one of the two needs an
  /// update (a web page: reload). Stops retrying.
  outdated,
}

/// Finds the PC with this id on the network; returns its addresses.
typedef PcFinder = Future<List<String>> Function(String pcId);

/// mDNS service type the desktop announces (DNS-SD).
const discoveryServiceType = '_moemods._tcp';

/// TXT keys of the announcement: the PC id, and its LAN IPv4 addresses
/// (comma-separated), since phones cannot always resolve `.local` names.
const discoveryIdKey = 'id';
const discoveryAddressesKey = 'ips';

/// The phone's side of the LAN link. Keeps a mirror of the desktop library
/// and keeps reconnecting while started.
final class SyncClient {
  SyncClient(
    PairedPc pc, {
    this._mirror,
    this.onPcChanged,
    this.onMirrorChanged,
    this.findPc,
    SyncTransport? transport,
  }) : _pc = pc,
       _transport = transport ?? defaultTransport(pc.fingerprint);

  /// Looks for the PC on the network (mDNS) when no saved address
  /// answers; returns addresses to try. An address that works is saved
  /// first, so a PC that got a new IP is found without pairing again.
  final PcFinder? findPc;

  /// Called when the address order changes (save it).
  final void Function(PairedPc pc)? onPcChanged;

  /// Called after every snapshot or patch (save it for offline use).
  final void Function(LibrarySnapshot mirror)? onMirrorChanged;

  PairedPc _pc;
  LibrarySnapshot? _mirror;
  LinkStatus _status = LinkStatus.idle;
  String? _error;
  String? _host;
  String? _session;
  String? _webBuild;
  DateTime? _syncedAt;
  bool _inSync = false;
  LinkSocket? _socket;
  bool _running = false;
  Completer<void>? _wake;
  final _changes = StreamController<void>.broadcast();
  final _previews = <String, ({String etag, List<int> bytes})>{};
  final _pending = <String, Completer<List<CommandResult>>>{};
  final SyncTransport _transport;

  static const _backoff = [1, 2, 5, 10, 30];

  PairedPc get pc => _pc;
  LibrarySnapshot? get mirror => _mirror;
  LinkStatus get status => _status;

  /// Retrying cannot help: unpaired, or another protocol version.
  bool get _stopped =>
      _status == LinkStatus.unpaired || _status == LinkStatus.outdated;

  /// Why the last attempt failed, if it did.
  String? get error => _error;

  /// Address in use while online.
  String? get host => _host;

  /// This connection's token for HTTP requests to the PC (pictures, the
  /// mod source pass-through). Null while offline.
  String? get session => _session;

  /// The web remote build the PC serves now (from its last welcome), or
  /// null if it has none. A web page running another build should reload.
  String? get webBuild => _webBuild;

  /// When the mirror last matched the PC.
  DateTime? get syncedAt => _syncedAt;

  /// Online and the mirror has caught up with the PC in this connection
  /// (its revision matched at login, or a snapshot arrived). Queued
  /// commands should wait for this.
  bool get inSync => _inSync && _status == LinkStatus.online;

  Stream<void> get changes => _changes.stream;

  // --- Pairing ----------------------------------------------------------

  /// Trades the QR code's one-time token for a device secret.
  static Future<PairedPc> pair(
    PairingLink link, {
    required String deviceId,
    required String deviceName,
    SyncTransport? transport,
  }) async {
    final http = transport ?? defaultTransport(link.fingerprint);
    Object? lastError;
    try {
      for (final host in link.hosts) {
        try {
          final res = await http
              .postJson(
                host,
                link.port,
                '/v1/pair',
                jsonEncode({
                  'token': link.token,
                  'deviceId': deviceId,
                  'deviceName': deviceName,
                }),
              )
              .timeout(const Duration(seconds: 10));
          final json =
              jsonDecode(utf8.decode(res.body)) as Map<String, Object?>;
          if (res.status != 200) {
            throw SyncException(
              (json['error'] as String?) ?? 'Pairing failed (${res.status}).',
            );
          }
          if (json['pcId'] != link.pcId) {
            throw const SyncException('A different PC answered.');
          }
          return PairedPc(
            pcId: link.pcId,
            pcName: (json['pcName'] as String?) ?? link.pcName,
            hosts: [host, ...link.hosts.where((h) => h != host)],
            port: link.port,
            fingerprint: link.fingerprint,
            deviceId: deviceId,
            secret: json['secret']! as String,
          );
        } on SyncException {
          rethrow;
        } catch (e) {
          lastError = e; // Try the next address.
        }
      }
    } finally {
      if (transport == null) http.close();
    }
    throw SyncException(
      'Cannot reach ${link.pcName}. Is the phone on the same Wi-Fi, and is '
      'the app allowed through the PC firewall?'
      '${lastError == null ? '' : ' ($lastError)'}',
    );
  }

  /// Pairs a browser with the PC that served the page, at [host]:[port],
  /// with the link's token or the code shown on the PC
  /// ([WebPairing]). Throws [SyncException] with a message for the user.
  static Future<PairedPc> pairBrowser({
    required String host,
    required int port,
    String? token,
    String? code,
    required String deviceId,
    required String deviceName,
    SyncTransport? transport,
  }) async {
    final secret = token ?? code;
    if (secret == null || secret.isEmpty) {
      throw const SyncException('Scan the code on the PC, or type its code.');
    }
    final keys = await WebPairing.newKeys();
    final http = transport ?? defaultTransport('');
    final HttpAnswer res;
    try {
      res = await http
          .postJson(
            host,
            port,
            WebPairing.path,
            jsonEncode({
              'via': token != null ? 'token' : 'code',
              'deviceId': deviceId,
              'deviceName': deviceName,
              'publicKey': keys.publicKey,
              'proof': WebPairing.browserProof(
                secret,
                deviceId,
                keys.publicKey,
              ),
            }),
          )
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      throw SyncException('Cannot reach the PC: $e');
    } finally {
      if (transport == null) http.close();
    }
    Map<String, Object?> json;
    try {
      json = jsonDecode(utf8.decode(res.body)) as Map<String, Object?>;
    } catch (_) {
      throw SyncException('The PC gave a strange answer (${res.status}).');
    }
    if (res.status != 200) {
      throw SyncException(
        (json['message'] as String?) ?? 'Pairing failed (${res.status}).',
      );
    }
    final pcKey = json['publicKey'];
    final proof = json['proof'];
    final pcId = json['pcId'];
    if (pcKey is! String ||
        proof is! String ||
        pcId is! String ||
        !WebPairing.sameProof(
          proof,
          WebPairing.pcProof(secret, keys.publicKey, pcKey),
        )) {
      throw const SyncException(
        'The answer did not come from your PC. Someone on this network may '
        'be in the way: turn on HTTPS for the web remote on the PC.',
      );
    }
    return PairedPc(
      pcId: pcId,
      pcName: (json['pcName'] as String?) ?? 'PC',
      hosts: [host],
      port: port,
      fingerprint: '',
      deviceId: deviceId,
      secret: await WebPairing.deviceSecret(
        mySeed: keys.seed,
        theirPublicKey: pcKey,
        pairingSecret: secret,
        deviceId: deviceId,
      ),
    );
  }

  // --- Connection -------------------------------------------------------

  /// Connects and keeps reconnecting until [stop].
  void start() {
    if (_running) return;
    _running = true;
    unawaited(_loop());
  }

  /// Retry now instead of after the pause.
  void retryNow() => _wake?.complete();

  Future<void> stop() async {
    _running = false;
    _wake?.complete();
    await _socket?.close();
    _set(LinkStatus.idle);
  }

  Future<void> dispose() async {
    await stop();
    _transport.close();
    await _changes.close();
  }

  Future<void> _loop() async {
    var attempt = 0;
    while (_running) {
      _set(LinkStatus.connecting);
      var wasOnline = false;
      for (final host in [..._pc.hosts]) {
        if (!_running) return;
        try {
          wasOnline = await _connectTo(host);
        } on SyncException catch (e) {
          _error = e.message;
        } catch (e) {
          _error = 'Cannot reach ${_pc.pcName} at $host: $e';
        }
        if (_stopped || wasOnline) break;
      }
      if (_stopped) {
        _running = false;
        return;
      }
      if (!_running) return;
      if (!wasOnline && findPc != null) {
        wasOnline = await _tryFound();
        if (_stopped) {
          _running = false;
          return;
        }
        if (!_running) return;
      }
      attempt = wasOnline ? 0 : attempt + 1;
      _set(LinkStatus.offline);
      final wait = _backoff[(attempt).clamp(0, _backoff.length - 1)];
      final wake = _wake = Completer<void>();
      await Future.any([
        wake.future,
        Future<void>.delayed(Duration(seconds: wait)),
      ]);
      _wake = null;
    }
  }

  /// Tries the addresses [findPc] gives that are not saved yet.
  Future<bool> _tryFound() async {
    List<String> found;
    try {
      found = await findPc!(_pc.pcId).timeout(const Duration(seconds: 10));
    } catch (_) {
      return false;
    }
    final known = _pc.hosts.toSet();
    for (final host in found.toSet()) {
      if (!_running || known.contains(host)) continue;
      try {
        if (await _connectTo(host)) return true;
      } on SyncException catch (e) {
        _error = e.message;
      } catch (e) {
        _error = 'Cannot reach ${_pc.pcName} at $host: $e';
      }
      if (_stopped) return false;
    }
    return false;
  }

  /// One connection to [host]. Returns true if it got online.
  Future<bool> _connectTo(String host) async {
    final ws = await _transport
        .connect(host, _pc.port)
        .timeout(const Duration(seconds: 6));
    _socket = ws;
    var online = false;
    try {
      await for (final raw in ws.messages) {
        final msg = Envelope.fromJson(jsonDecode(raw) as Map<String, Object?>);
        switch (msg.type) {
          case MessageType.challenge:
            if (msg.payload['pcId'] != _pc.pcId) {
              throw SyncException('Another PC is at $host.');
            }
            ws.send(
              _envelope(MessageType.hello, {
                'deviceId': _pc.deviceId,
                'answer': answerChallenge(
                  _pc.secret,
                  msg.payload['nonce']! as String,
                ),
                'protocol': protocolVersion,
                'lastRev': ?_mirror?.rev,
              }),
            );
          case MessageType.welcome:
            online = true;
            _session = msg.payload['session'] as String?;
            _webBuild = msg.payload['webBuild'] as String?;
            _host = host;
            _error = null;
            if (_pc.hosts.first != host) {
              _pc = _pc.withHostFirst(host);
              onPcChanged?.call(_pc);
            }
            if (msg.payload['rev'] == _mirror?.rev) {
              _syncedAt = DateTime.now();
              _inSync = true;
            }
            _set(LinkStatus.online);
          case MessageType.snapshot:
            _inSync = true;
            _setMirror(LibrarySnapshot.fromJson(msg.payload));
          case MessageType.patch:
            final patch = LibraryPatch.fromJson(msg.payload);
            final mirror = _mirror;
            if (mirror == null || mirror.rev != patch.fromRev) {
              ws.send(_envelope(MessageType.resync, const {}));
            } else {
              _setMirror(mirror.apply(patch));
            }
          case MessageType.commandResults:
            final waiting = _pending.remove(msg.replyTo);
            final list = msg.payload['results'];
            if (waiting != null && list is List) {
              waiting.complete([
                for (final r in list)
                  CommandResult.fromJson((r as Map).cast<String, Object?>()),
              ]);
            }
          case MessageType.error:
            final waiting = _pending.remove(msg.replyTo);
            if (waiting != null) {
              waiting.completeError(
                SyncException(
                  msg.payload['message'] as String? ??
                      msg.payload['error'] as String? ??
                      'The PC refused the request.',
                ),
              );
              continue;
            }
            if (msg.payload['error'] == 'unpaired') {
              _error = msg.payload['message'] as String?;
              _set(LinkStatus.unpaired);
            } else if (msg.payload['error'] == 'version') {
              _error = msg.payload['message'] as String?;
              _set(LinkStatus.outdated);
            } else {
              _error =
                  msg.payload['message'] as String? ??
                  msg.payload['error'] as String?;
              _changes.add(null);
            }
        }
      }
    } finally {
      _failPending('Connection to ${_pc.pcName} lost.');
      _inSync = false;
      _socket = null;
      _session = null;
      _host = null;
      await ws.close();
    }
    return online;
  }

  void _setMirror(LibrarySnapshot m) {
    _mirror = m;
    _syncedAt = DateTime.now();
    onMirrorChanged?.call(m);
    _changes.add(null);
  }

  void _set(LinkStatus s) {
    if (_status == s && s != LinkStatus.online) return;
    _status = s;
    if (!_changes.isClosed) _changes.add(null);
  }

  // --- Commands ---------------------------------------------------------

  /// Sends [commands] as one batch and waits for one result per command.
  /// Throws [SyncException] when offline, on timeout, or if the connection
  /// drops first: the commands may or may not have run, and resending them
  /// is safe (same `cmdId`s are answered `duplicate`).
  Future<List<CommandResult>> send(
    List<Command> commands, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final ws = _socket;
    if (ws == null || _status != LinkStatus.online) {
      throw SyncException('${_pc.pcName} is offline.');
    }
    if (commands.isEmpty) return const [];
    final id = randomToken(12);
    final done = Completer<List<CommandResult>>();
    _pending[id] = done;
    ws.send(
      jsonEncode(
        Envelope(
          type: MessageType.commandBatch,
          id: id,
          payload: {
            'commands': [for (final c in commands) c.toJson()],
          },
        ).toJson(),
      ),
    );
    try {
      return await done.future.timeout(timeout);
    } on TimeoutException {
      throw SyncException('${_pc.pcName} did not answer in time.');
    } finally {
      _pending.remove(id);
    }
  }

  void _failPending(String message) {
    final waiting = [..._pending.values];
    _pending.clear();
    for (final w in waiting) {
      if (!w.isCompleted) w.completeError(SyncException(message));
    }
  }

  // --- Mod sources through the PC ---------------------------------------

  /// `GET` [url] on a mod source through the PC (`/v1/source`), for a
  /// browser that may not fetch it itself (CORS). Throws [SyncException]
  /// while offline.
  Future<({int status, List<int> body})> sourceGet(Uri url) async {
    final host = _host;
    final session = _session;
    if (host == null || session == null) {
      throw SyncException('${_pc.pcName} is offline.');
    }
    final res = await _transport.get(
      host,
      _pc.port,
      '/v1/source',
      query: {'url': '$url'},
      headers: {'Authorization': 'Bearer $session'},
    );
    return (status: res.status, body: res.body);
  }

  // --- Previews ---------------------------------------------------------

  /// A mod's preview, [width] pixels wide, or null (no preview, offline).
  /// Cached for this run; asks the PC again with its ETag.
  Future<List<int>?> preview(String gameId, String modId, {int width = 256}) =>
      _image('/v1/preview/$gameId/$modId', width);

  /// The picture of look [index] of [section] in a mod
  /// ([ModSummary.looks]), [width] pixels wide, or null.
  Future<List<int>?> look(
    String gameId,
    String modId,
    String section,
    int index, {
    int width = 256,
  }) => _image(
    '/${Uri(pathSegments: ['v1', 'look', gameId, modId, section, '$index']).path}',
    width,
  );

  /// The picture of [item] in a mod's in-game menu ([ModSummary.menu]),
  /// [width] pixels wide, or null.
  Future<List<int>?> menuPicture(
    String gameId,
    String modId,
    String item, {
    int width = 128,
  }) => _image(
    '/${Uri(pathSegments: ['v1', 'menu', gameId, modId, item]).path}',
    width,
  );

  /// How a mod's in-game menu looks in the game now, or null (none,
  /// offline, or a PC that does not know this yet).
  Future<MenuView?> menuView(String gameId, String modId) async {
    final host = _host;
    final session = _session;
    if (host == null || session == null) return null;
    try {
      final res = await _transport
          .get(
            host,
            _pc.port,
            '/${Uri(pathSegments: ['v1', 'menu-view', gameId, modId]).path}',
            headers: {'Authorization': 'Bearer $session'},
          )
          .timeout(const Duration(seconds: 15));
      if (res.status != 200) return null;
      return MenuView.fromJson(
        jsonDecode(utf8.decode(res.body)) as Map<String, Object?>,
      );
    } catch (_) {
      return null;
    }
  }

  /// A picture of [menuView] ([MenuViewPicture.texture]), at most [width]
  /// pixels wide, or null.
  Future<List<int>?> menuTexture(
    String gameId,
    String modId,
    String texture, {
    int width = 128,
  }) => _image(
    '/${Uri(pathSegments: ['v1', 'menu-texture', gameId, modId, texture]).path}',
    width,
  );

  Future<List<int>?> _image(String path, int width) async {
    final host = _host;
    final session = _session;
    final key = '$path?$width';
    final cached = _previews[key];
    if (host == null || session == null) return cached?.bytes;
    try {
      final res = await _transport
          .get(
            host,
            _pc.port,
            path,
            query: {'w': '$width'},
            headers: {
              'Authorization': 'Bearer $session',
              'If-None-Match': ?cached?.etag,
            },
          )
          .timeout(const Duration(seconds: 15));
      if (res.status == 304) return cached?.bytes;
      if (res.status != 200) return null;
      _previews[key] = (etag: res.etag ?? '', bytes: res.body);
      return res.body;
    } catch (_) {
      return cached?.bytes;
    }
  }

  static String _envelope(String type, Map<String, Object?> payload) =>
      jsonEncode(
        Envelope(type: type, id: randomToken(12), payload: payload).toJson(),
      );
}
