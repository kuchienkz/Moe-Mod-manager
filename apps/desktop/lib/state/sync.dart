import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint, listEquals;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_preview/moe_preview.dart' show PreviewLook;
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sources/moe_sources.dart' show GameBananaSource;
import 'package:moe_sync/moe_sync.dart';
import 'package:path/path.dart' as p;

import '../platform/mdns.dart';
import 'download_history.dart';
import 'downloads.dart';
import 'game_library.dart';
import 'key_states.dart';
import 'mod_menus.dart';
import 'previews.dart';
import 'phone_commands.dart';
import 'remote_installs.dart';
import 'running_games.dart';
import 'settings.dart';
import 'sources.dart';

/// Start or stop the phone server by hand (the Phone page). Null: follow
/// the setting `startServerWithApp`.
final serverSwitchProvider = NotifierProvider<ServerSwitch, bool?>(
  ServerSwitch.new,
);

class ServerSwitch extends Notifier<bool?> {
  @override
  bool? build() => null;

  void set(bool on) => state = on;
}

/// The LAN server for the phone, or null while it is off. Starts with the
/// app unless the setting says not to, and publishes every library change.
/// Keeps every game's library alive (and scanned), so the phone sees all
/// of them.
final syncServerProvider = FutureProvider<SyncServer?>((ref) async {
  final manual = ref.watch(serverSwitchProvider);
  final withApp = await ref.watch(
    settingsProvider.selectAsync((s) => s.startServerWithApp),
  );
  if (!(manual ?? withApp)) return null;
  final web = await ref.watch(
    settingsProvider.selectAsync(
      (s) => (on: s.webRemote, https: s.webHttps, port: s.webPort),
    ),
  );
  final dir = await ref.watch(appDataDirProvider.future);
  final file = File(p.join(dir.path, 'sync.json'));
  final config = await DesktopSyncConfig.loadOrCreate(file);

  final server = SyncServer(
    config: config,
    saveConfig: (c) => c.save(file),
    pcName: Platform.localHostname,
    previewPathOf: (gameId, modId) {
      if (BuiltinGames.byId(gameId) == null) return null;
      return ref
              .read(gameLibraryProvider(gameId))
              .mods
              .where((m) => m.id == modId)
              .firstOrNull
              ?.previewPath ??
          ref.read(previewsProvider(gameId)).byMod[modId]?.basePath;
    },
    lookPathOf: (gameId, modId, section, index) {
      if (BuiltinGames.byId(gameId) == null) return null;
      return ref
          .read(previewsProvider(gameId))
          .byMod[modId]
          ?.lookPath(section, index);
    },
    menuPathOf: (gameId, modId, item) => BuiltinGames.byId(gameId) == null
        ? null
        : ref.read(modMenusProvider(gameId))[modId]?.icons[item],
    menuViewOf: (gameId, modId) => BuiltinGames.byId(gameId) == null
        ? null
        : ref.read(modMenusProvider(gameId).notifier).viewOf(modId),
    menuTextureOf: (gameId, modId, texture) async =>
        BuiltinGames.byId(gameId) == null
        ? null
        : ref.read(modMenusProvider(gameId).notifier).textureOf(modId, texture),
    thumbnailer: _thumbnail,
    webMode: !web.on
        ? WebRemoteMode.off
        : web.https
        ? WebRemoteMode.https
        : WebRemoteMode.http,
    webPort: web.port,
    // The web remote browses mod sites through the PC (CORS).
    sourceAllowed: GameBananaSource.isOwnUrl,
    webRoot: webRemoteFolder(),
  );
  server.onCommands = (commands, _) => runPhoneCommands(ref, commands);
  await server.start();
  ref.onDispose(server.stop);
  _announce(ref, server);

  Timer? pending;
  void publish() {
    pending?.cancel();
    pending = Timer(const Duration(milliseconds: 250), () {
      server.publish({
        for (final g in BuiltinGames.all)
          if (ref.read(gameLibraryProvider(g.id)) case final lib
              when lib.modsRoot != null)
            g.id: _gameState(
              g.id,
              lib,
              characters: ref.read(gameProvider(g.id)).characters,
              updates: ref.read(modUpdatesProvider(g.id)).updates.keys.toSet(),
              installs: ref.read(remoteInstallsProvider.notifier).forGame(g.id),
              running: ref.read(runningGamesProvider).contains(g.id),
              keyStates: ref.read(keyStatesProvider(g.id)),
              menus: ref.read(modMenusProvider(g.id)),
              previews: ref.read(previewsProvider(g.id)).byMod,
              downloads: downloadsOf(ref, g.id),
            ),
      }, theme: ref.read(settingsProvider).value?.theme);
    });
  }

  for (final g in BuiltinGames.all) {
    ref.listen(gameLibraryProvider(g.id), (_, _) => publish());
    ref.listen(modUpdatesProvider(g.id), (_, _) => publish());
    ref.listen(keyStatesProvider(g.id), (_, _) => publish());
    ref.listen(modMenusProvider(g.id), (_, _) => publish());
    ref.listen(
      previewsProvider(g.id).select((s) => s.byMod),
      (_, _) => publish(),
    );
  }
  ref.listen(
    settingsProvider.select((s) => s.value?.theme),
    (_, _) => publish(),
  );
  ref.listen(remoteInstallsProvider, (_, _) => publish());
  ref.listen(downloadQueueProvider, (_, _) => publish());
  ref.listen(downloadHistoryProvider, (_, _) => publish());
  ref.listen(runningGamesProvider, (_, _) => publish());
  ref.onDispose(() => pending?.cancel());
  publish();
  return server;
});

/// The web remote's files, shipped next to the exe (`data\web_remote`,
/// copied there by the Windows build from `apps/mobile/build/web`).
String webRemoteFolder() =>
    p.join(p.dirname(Platform.resolvedExecutable), 'data', 'web_remote');

/// Rebuilds when sessions, devices or pairing change.
final syncChangesProvider = StreamProvider<int>((ref) async* {
  final server = await ref.watch(syncServerProvider.future);
  var n = 0;
  yield n;
  if (server == null) return;
  await for (final _ in server.changes) {
    yield ++n;
  }
});

GameState _gameState(
  String gameId,
  GameLibraryState lib, {
  List<GameCharacter> characters = const [],
  Set<String> updates = const {},
  List<RemoteJob> installs = const [],
  bool running = false,
  Map<String, Map<String, int>> keyStates = const {},
  Map<String, ModMenuInfo> menus = const {},
  Map<String, ModPreviews> previews = const {},
  List<DownloadInfo> downloads = const [],
}) => GameState(
  gameId: gameId,
  characters: characters,
  running: running,
  mods: [
    for (final m in lib.mods)
      m.toSummary(
        hasUpdate: updates.contains(m.id),
        builtPreview: previews[m.id]?.basePath != null,
        keyState: keyStates[m.id] ?? const {},
        looks: _looksOf(previews[m.id]),
        looksStamp: previews[m.id]?.set.builtAt.millisecondsSinceEpoch,
        menu: menus[m.id]?.menu,
        menuState: menus[m.id]?.values ?? const {},
        menuStamp: menus[m.id]?.stamp,
      ),
  ],
  installs: [for (final j in installs) j.toWire()],
  downloads: downloads,
  conflicts: [for (final c in lib.conflicts) (c.a, c.b)],
  duplicates: [
    for (final d in lib.duplicates) (kind: d.kind.name, modIds: d.modIds),
  ],
  profiles: [
    for (final p in lib.profiles)
      ProfileSummary(
        id: p.id,
        name: p.name,
        modCount: p.mods.length,
        auto: p.auto,
      ),
  ],
);

/// The built key looks that have a picture, for the phone.
List<LookSummary> _looksOf(ModPreviews? built) => [
  for (final l in built?.set.looks ?? const <PreviewLook>[])
    if (l.file != null)
      LookSummary(
        section: l.keySection,
        index: l.index,
        isDefault: l.isDefault,
      ),
];

/// Resizes with the engine's decoders (PNG, JPEG, WebP, GIF), never up.
Future<({List<int> bytes, String contentType})?> _thumbnail(
  String path,
  int width,
) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(
      await File(path).readAsBytes(),
    );
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final codec = await descriptor.instantiateCodec(
      targetWidth: math.min(width, descriptor.width),
    );
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    if (data == null) return null;
    return (bytes: data.buffer.asUint8List(), contentType: 'image/png');
  } catch (_) {
    return null;
  }
}

/// Announces the PC on the network (mDNS, [discoveryServiceType]) with its
/// id and LAN addresses, so a paired phone finds it after its IP changed.
/// Announced again when the addresses change (checked every 5 minutes).
/// Failures only cost the discovery; the saved addresses still work.
void _announce(Ref ref, SyncServer server) {
  var announced = <String>[];
  var disposed = false;
  var busy = false;

  Future<void> update() async {
    if (busy || disposed) return;
    busy = true;
    try {
      final hosts = await SyncServer.lanAddresses();
      if (disposed || listEquals(hosts, announced)) return;
      if (hosts.isEmpty) {
        await MdnsAnnouncer.unregister();
      } else {
        final ok = await MdnsAnnouncer.register(
          name: 'Moe Mod Manager ${server.pcId.substring(0, 6)}',
          type: discoveryServiceType,
          port: server.boundPort ?? server.port,
          txt: {
            discoveryIdKey: server.pcId,
            discoveryAddressesKey: hosts.join(','),
          },
        );
        if (!ok) debugPrint('mDNS announce refused by Windows.');
      }
      announced = hosts;
    } catch (e) {
      debugPrint('mDNS announce: $e');
    } finally {
      busy = false;
    }
  }

  final timer = Timer.periodic(const Duration(minutes: 5), (_) => update());
  ref.onDispose(() {
    disposed = true;
    timer.cancel();
    unawaited(MdnsAnnouncer.unregister());
  });
  unawaited(update());
}
