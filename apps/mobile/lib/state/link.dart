import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/client.dart';

import '../platform/discovery.dart';
import '../platform/page.dart';
import '../platform/store.dart';
import 'demo.dart';
import 'remote.dart' show outboxName;

AppStore get _storage => AppStore.secrets;
const _mirrorName = 'mirror.json';
const _pcKey = 'pairedPc';
const _deviceIdKey = 'deviceId';
const _pairedKeyKey = 'pairedKey';

/// The paired PC (with its secret), kept in secure storage. Null when not
/// paired.
final pairedPcProvider = AsyncNotifierProvider<PairedPcController, PairedPc?>(
  PairedPcController.new,
);

class PairedPcController extends AsyncNotifier<PairedPc?> {
  @override
  Future<PairedPc?> build() async {
    final saved = await _load();
    // The link's key stays in the address bar, so it comes with every
    // load. Pair again only with a key not used yet (the PC made a new
    // link): a browser locked out by "New link" gets back in by itself.
    // Without a saved PC, the pair screen does it (and shows errors).
    final token = pairTokenInLink();
    if (saved != null &&
        token != null &&
        await _storage.read(_pairedKeyKey) != _keyTag(token)) {
      try {
        return await _pairBrowser(token: token);
      } catch (_) {
        clearPairToken(); // Old link: keep what works.
      }
    }
    return saved;
  }

  /// Which link key this browser paired with: a tag, not the key.
  static String _keyTag(String key) => answerChallenge(key, 'paired-key');

  Future<PairedPc?> _load() async {
    final raw = await _storage.read(_pcKey);
    if (raw == null) return null;
    try {
      return PairedPc.fromJson(jsonDecode(raw) as Map<String, Object?>);
    } catch (_) {
      return null;
    }
  }

  /// Pairs with the PC in [linkText] (the QR code's content). Throws
  /// [SyncException] with a message for the user.
  Future<void> pair(String linkText, String deviceName) async {
    final link = PairingLink.tryParse(linkText);
    if (link == null) {
      throw const SyncException('That is not a Moe Mod Manager pairing code.');
    }
    final deviceId = await _deviceId();
    final pc = await SyncClient.pair(
      link,
      deviceId: deviceId,
      deviceName: deviceName,
    );
    await _save(pc);
    await AppStore.instance.delete(_mirrorName); // Another PC's library.
    // The outbox is keyed by PC id, so another PC's changes are ignored.
    state = AsyncData(pc);
  }

  /// Pairs this browser with the PC that served the page, by the link's
  /// key or the code shown on the PC. Throws [SyncException].
  Future<void> pairBrowser({String? token, String? code}) async {
    final pc = await _pairBrowser(token: token, code: code);
    state = AsyncData(pc);
  }

  Future<PairedPc> _pairBrowser({String? token, String? code}) async {
    final origin = pageOrigin();
    if (origin == null) {
      throw const SyncException('Only in a browser.');
    }
    final pc = await SyncClient.pairBrowser(
      host: origin.host,
      port: origin.port,
      token: token,
      code: code,
      deviceId: await _deviceId(),
      deviceName: browserName() ?? 'Browser',
    );
    final before = await _load();
    await _save(pc);
    if (token != null) await _storage.write(_pairedKeyKey, _keyTag(token));
    if (before?.pcId != pc.pcId) {
      await AppStore.instance.delete(_mirrorName); // Another PC's library.
    }
    clearPairToken();
    return pc;
  }

  Future<String> _deviceId() async {
    var id = await _storage.read(_deviceIdKey);
    if (id == null) {
      id = randomToken(12);
      await _storage.write(_deviceIdKey, id);
    }
    return id;
  }

  Future<void> unpair() async {
    await _storage.delete(_pcKey);
    await _storage.delete(_pairedKeyKey);
    clearPairToken();
    dropKeyFromAddress(); // Or the next load connects again.
    for (final name in [_mirrorName, outboxName]) {
      await AppStore.instance.delete(name);
    }
    state = const AsyncData(null);
  }

  /// Saves a new address order without rebuilding the client.
  Future<void> remember(PairedPc pc) => _save(pc);

  Future<void> _save(PairedPc pc) =>
      _storage.write(_pcKey, jsonEncode(pc.toJson()));
}

/// The live link to the paired PC. Starts with the last saved mirror, so
/// the library shows offline too.
final syncClientProvider = FutureProvider<SyncClient?>((ref) async {
  if (await ref.watch(demoModeProvider.future)) {
    final demo = await ref.watch(demoPcProvider.future);
    if (demo == null) return null;
    // Nothing saved: the demo starts from the same library every time.
    final client = SyncClient(demo.pc);
    client.start();
    ref.onDispose(client.dispose);
    return client;
  }
  final pc = await ref.watch(pairedPcProvider.future);
  if (pc == null) return null;

  LibrarySnapshot? mirror;
  final store = AppStore.instance;
  final saved = await store.read(_mirrorName);
  if (saved != null) {
    try {
      mirror = LibrarySnapshot.fromJson(
        jsonDecode(saved) as Map<String, Object?>,
      );
    } catch (_) {
      // Unreadable: wait for a fresh snapshot.
    }
  }

  Timer? saveLater;
  final client = SyncClient(
    pc,
    mirror: mirror,
    onPcChanged: (pc) => ref.read(pairedPcProvider.notifier).remember(pc),
    findPc: findPcOnNetwork,
    onMirrorChanged: (m) {
      // Patches come in bursts; write once they settle.
      saveLater?.cancel();
      saveLater = Timer(const Duration(seconds: 1), () async {
        try {
          await store.write(_mirrorName, jsonEncode(m.toJson()));
        } catch (_) {
          // Not saved (storage full): the next start waits for a snapshot.
        }
      });
    },
  );
  client.start();
  ref.onDispose(() {
    saveLater?.cancel();
    client.dispose();
  });
  return client;
});

/// Ticks on every client change, so widgets that read the client rebuild.
final linkTickProvider = StreamProvider<int>((ref) async* {
  final client = await ref.watch(syncClientProvider.future);
  if (client == null) return;
  var n = 0;
  yield n;
  await for (final _ in client.changes) {
    yield ++n;
  }
});

/// Game [id] with the character list the PC sent in [state], else the one
/// that came with the app.
GameDefinition? gameFrom(String id, GameState? state) {
  final game = BuiltinGames.byId(id);
  final characters = state?.characters ?? const <GameCharacter>[];
  return characters.isEmpty ? game : game?.copyWith(characters: characters);
}
