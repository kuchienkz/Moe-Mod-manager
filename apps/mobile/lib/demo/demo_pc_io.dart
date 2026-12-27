import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sources/moe_sources.dart';
import 'package:moe_sync/moe_sync.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'demo_library.dart';
import 'demo_menu.dart';
import 'demo_pictures.dart';

/// A pretend PC inside the app, for trying it without one: the real
/// server of the link on this phone's own address, with the made-up
/// library of [DemoLibrary]. The app pairs with it like with a PC, so
/// every page works as usual. Changes stay in memory: each start begins
/// from the same library.
final class DemoPc {
  DemoPc._(this._server, this.pc, this._library);

  final SyncServer _server;
  final DemoState _library;

  /// What the app connects to.
  final PairedPc pc;

  /// Starts the pretend PC. Takes about a second (a new certificate, the
  /// pictures).
  /// [pictures] is where the pictures go (tests); by default the app's
  /// temporary folder.
  static Future<DemoPc> start({Directory? pictures}) async {
    BuiltinGames.add(DemoLibrary.game);
    final identity = await Isolate.run(() => ServerIdentity.generate());
    final secret = randomToken(32);
    const deviceId = 'demo-phone';
    final folder =
        pictures ??
        Directory(
          p.join((await getTemporaryDirectory()).path, 'demo-pictures'),
        );
    final library = DemoState(await DemoPictures.open(folder));
    await library.prepare();
    late final SyncServer server;
    server = SyncServer(
      config: DesktopSyncConfig(
        pcId: DemoLibrary.pcId,
        identity: identity,
        devices: [
          PairedDevice(
            id: deviceId,
            name: 'This phone',
            secret: secret,
            pairedAt: DateTime.now(),
          ),
        ],
      ),
      saveConfig: (_) async {},
      pcName: DemoLibrary.pcName,
      port: 0,
      previewPathOf: (_, modId) => library.previewOf(modId),
      lookPathOf: (_, modId, _, index) => library.lookOf(modId, index),
      menuViewOf: (_, modId) => library.menuViewOf(modId),
      menuTextureOf: (_, modId, texture) async =>
          library.menuTextureOf(modId, texture),
      onCommands: (commands, _) => library.run(commands),
    );
    library.onChange = () =>
        server.publish({DemoLibrary.gameId: library.state()});
    await server.start(address: InternetAddress.loopbackIPv4);
    library.onChange!();
    return DemoPc._(
      server,
      PairedPc(
        pcId: DemoLibrary.pcId,
        pcName: DemoLibrary.pcName,
        hosts: [InternetAddress.loopbackIPv4.address],
        port: server.boundPort!,
        fingerprint: identity.fingerprint,
        deviceId: deviceId,
        secret: secret,
      ),
      library,
    );
  }

  Future<void> stop() async {
    _library.dispose();
    await _server.stop();
  }
}

/// The demo's pictures as PNG files, which the server sends like a PC's
/// previews. Drawn once and kept in the app's temporary folder.
final class DemoPictures {
  DemoPictures._(this.folder);

  final Directory folder;

  static Future<DemoPictures> open(Directory folder) async {
    await folder.create(recursive: true);
    return DemoPictures._(folder);
  }

  String pathOf(int seed) => p.join(folder.path, 'v1-$seed.png');

  String menuPathOf(String texture) =>
      p.join(folder.path, 'menu1-$texture.png');

  /// Draws the pictures of [DemoMenu] unless they are there already.
  Future<void> ensureMenu() async {
    for (final name in DemoMenu.textures.keys) {
      final file = File(menuPathOf(name));
      if (await file.exists()) continue;
      await file.writeAsBytes(await DemoMenu.png(name), flush: true);
    }
  }

  /// Draws picture [seed] unless it is there already.
  Future<void> ensure(int seed) async {
    final file = File(pathOf(seed));
    if (await file.exists()) return;
    await file.writeAsBytes(await DemoPicture.png(seed), flush: true);
  }
}

/// The pretend PC's library and what its commands do to it. Close to what
/// the PC does, kept simple: a mod turned on turns the other mods of its
/// character off, installs take a few seconds and download nothing.
final class DemoState {
  DemoState(this.pictures);

  final DemoPictures pictures;

  /// Called after every change.
  void Function()? onChange;

  final _mods = {for (final m in DemoLibrary.mods()) m.id: m};
  final _pictureOf = <String, int>{};
  final _allowed = <String>{};
  final _installs = <RemoteInstall>[];
  final _downloads = DemoLibrary.downloads();
  final _characters = [...DemoLibrary.characters];
  ({String name, List<String> mods})? _beforeAllOff;
  final _timers = <Timer>{};
  var _installed = 0;

  Future<void> prepare() async {
    for (final m in _mods.values) {
      _pictureOf[m.id] = DemoLibrary.pictureOf(m.id);
      await pictures.ensure(_pictureOf[m.id]!);
    }
    for (var i = 0; i < DemoLibrary.lookCount; i++) {
      await pictures.ensure(DemoLibrary.pictureOf(DemoLibrary.lookMod, i));
    }
    await pictures.ensureMenu();
  }

  String? previewOf(String modId) => switch (_pictureOf[modId]) {
    final seed? => pictures.pathOf(seed),
    null => null,
  };

  String? lookOf(String modId, int index) => modId == DemoLibrary.lookMod
      ? pictures.pathOf(DemoLibrary.pictureOf(modId, index))
      : null;

  MenuView? menuViewOf(String modId) => modId == DemoLibrary.menuMod
      ? DemoMenu.view(_mods[modId]?.menuState ?? const {})
      : null;

  String? menuTextureOf(String modId, String texture) =>
      modId == DemoLibrary.menuMod && DemoMenu.textures.containsKey(texture)
      ? pictures.menuPathOf(texture)
      : null;

  static String _pair(String a, String b) =>
      a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';

  GameState state() {
    final on = [
      for (final m in _mods.values)
        if (m.enabled) m,
    ];
    return GameState(
      gameId: DemoLibrary.gameId,
      mods: [..._mods.values],
      conflicts: [
        for (var i = 0; i < on.length; i++)
          for (var j = i + 1; j < on.length; j++)
            if (on[i].characterId != null &&
                on[i].characterId == on[j].characterId &&
                !_allowed.contains(_pair(on[i].id, on[j].id)))
              (on[i].id, on[j].id),
      ],
      profiles: [
        for (final MapEntry(:key, value: (name, ids))
            in DemoLibrary.profiles.entries)
          ProfileSummary(id: key, name: name, modCount: ids.length),
        if (_beforeAllOff case final b?)
          ProfileSummary(
            id: 'auto',
            name: b.name,
            modCount: b.mods.length,
            auto: true,
          ),
      ],
      installs: [..._installs],
      characters: [..._characters],
      running: true,
      downloads: [..._downloads],
    );
  }

  ModSummary _with(
    ModSummary m, {
    bool? enabled,
    Map<String, int>? keyState,
    Map<String, double>? menuState,
    SourceLink? source,
    ({String? id, bool picked})? character,
  }) => ModSummary.fromJson({
    ...m.toJson(),
    'enabled': ?enabled,
    'active': ?enabled,
    'keyState': ?keyState,
    'menuState': ?menuState,
    if (source != null) 'source': source.toJson(),
    if (character case final c?) ...{
      'characterId': c.id,
      'characterPicked': c.picked,
    },
    'rev': m.rev + 1,
  });

  void _setEnabled(String id, bool on) {
    final mod = _mods[id];
    if (mod == null || mod.enabled == on) return;
    _mods[id] = _with(mod, enabled: on);
  }

  void _turnOn(String id) {
    final mod = _mods[id];
    if (mod == null) return;
    if (mod.characterId == null) return _setEnabled(id, true);
    for (final other in _mods.values.toList()) {
      if (other.id != id &&
          other.enabled &&
          other.characterId == mod.characterId) {
        _setEnabled(other.id, false);
      }
    }
    _setEnabled(id, true);
  }

  Future<List<CommandResult>> run(List<Command> commands) async {
    final results = [for (final c in commands) _run(c)];
    onChange?.call();
    return results;
  }

  CommandResult _run(Command c) {
    CommandResult done([String? message]) => CommandResult(
      cmdId: c.cmdId,
      status: CommandStatus.applied,
      message: message,
    );
    CommandResult no(String message) => CommandResult(
      cmdId: c.cmdId,
      status: CommandStatus.rejected,
      message: message,
    );
    final mod = switch (c) {
      SetModEnabled(:final modId) ||
      PressModKey(:final modId) ||
      SelectLook(:final modId) ||
      SetMenuItem(:final modId) ||
      SetCharacter(:final modId) ||
      DeleteMod(:final modId) => _mods[modId],
      _ => null,
    };
    switch (c) {
      case SetModEnabled(:final enabled):
        if (mod == null) return no('That mod is gone.');
        enabled ? _turnOn(mod.id) : _setEnabled(mod.id, false);
      case ReloadMods():
        break;
      case PressModKey(:final section, :final reverse):
        if (mod == null) return no('That mod is gone.');
        final key = mod.keyBindings
            .where((k) => k.section.toLowerCase() == section.toLowerCase())
            .firstOrNull;
        if (key == null) return no('No such key.');
        final count = key.variables.values.firstOrNull?.length ?? 2;
        final now = mod.keyState[key.section] ?? 0;
        _mods[mod.id] = _with(
          mod,
          keyState: {
            ...mod.keyState,
            key.section: (now + (reverse ? count - 1 : 1)) % count,
          },
        );
      case SelectLook(:final section, :final index):
        if (mod == null) return no('That mod is gone.');
        _mods[mod.id] = _with(
          mod,
          keyState: {...mod.keyState, section: index < 0 ? 0 : index},
        );
      case SetMenuItem(item: final id, :final value):
        if (mod == null) return no('That mod is gone.');
        if (!mod.active) return no('${mod.name} is off. Turn it on first.');
        final item = mod.menu?.item(id);
        if (item == null) return no('The mod has no such menu item.');
        _mods[mod.id] = _with(
          mod,
          menuState: id == DemoLibrary.menuReset
              ? DemoLibrary.menuDefaults
              : {...mod.menuState, id: value ?? item.after(mod.menuState[id])},
        );
      case ApplyProfile(:final profileId):
        final ids = profileId == 'auto'
            ? _beforeAllOff?.mods
            : DemoLibrary.profiles[profileId]?.$2;
        if (ids == null) return no('That profile is gone.');
        for (final m in _mods.values.toList()) {
          _setEnabled(m.id, ids.contains(m.id));
        }
      case TurnAllOff():
        _beforeAllOff = (
          name: 'Before "Turn all off"',
          mods: [
            for (final m in _mods.values)
              if (m.enabled) m.id,
          ],
        );
        for (final m in _mods.values.toList()) {
          _setEnabled(m.id, false);
        }
      case InstallFromSource():
        return _install(c) ? done() : no('This demo has no such mod.');
      case DeleteMod():
        if (mod == null) return no('That mod is gone.');
        _mods.remove(mod.id);
      case SetCharacter(character: var id, :final newCharacter):
        if (mod == null) return no('That mod is gone.');
        if (newCharacter != null) id = _addCharacter(newCharacter);
        _mods[mod.id] = _with(
          mod,
          character: (
            id: switch (id) {
              null => CharacterMatcher(
                _characters,
              ).folderCharacter(mod.groupPath ?? ''),
              unassignedOverride => null,
              _ => id,
            },
            picked: id != null,
          ),
        );
      case RetryDownload():
        return no('Nothing to retry: demo downloads do not fail.');
      case ClearDownloads():
        _downloads.removeWhere((d) => d.status == DownloadStatus.done);
        _installs.removeWhere(
          (i) =>
              i.state == RemoteInstallState.done ||
              i.state == RemoteInstallState.failed,
        );
      case KeepMods(:final modIds, :final duplicates):
        if (!duplicates && modIds.length == 2) {
          _allowed.add(_pair(modIds[0], modIds[1]));
        }
      case DiscardInstall(:final downloadId):
        _downloads.removeWhere((d) => d.id == downloadId);
    }
    return done();
  }

  /// Adds a character called [name] unless there is one; gives its id.
  String _addCharacter(String name) {
    final added = GameCharacter.named(name.trim());
    if (!_characters.any((c) => c.id == added.id)) _characters.add(added);
    return added.id;
  }

  /// Pretends to download and install: progress over about three
  /// seconds, then a new mod, off (or the installed one updated).
  bool _install(InstallFromSource c) {
    final item = DemoLibrary.itemById(c.itemId);
    if (item == null) return false;
    final file =
        item.files.where((f) => f.id == c.fileId).firstOrNull ??
        item.files.first;
    if (c.newCharacter case final name? when name.trim().isNotEmpty) {
      _addCharacter(name);
    }
    void show(RemoteInstallState state, {int? progress, List<String>? ids}) {
      final install = RemoteInstall(
        id: c.cmdId,
        sourceId: c.sourceId,
        itemId: c.itemId,
        title: item.name,
        state: state,
        progress: progress,
        message: state == RemoteInstallState.done ? 'Installed.' : null,
        modIds: ids ?? const [],
      );
      final download = DownloadInfo(
        id: c.cmdId,
        origin: DownloadOrigin.phone,
        title: item.name,
        sourceId: c.sourceId,
        itemId: c.itemId,
        status: switch (state) {
          RemoteInstallState.downloading => DownloadStatus.downloading,
          RemoteInstallState.installing => DownloadStatus.installing,
          RemoteInstallState.waiting => DownloadStatus.waiting,
          RemoteInstallState.done => DownloadStatus.done,
          RemoteInstallState.failed => DownloadStatus.failed,
        },
        at: DateTime.now(),
        fileName: file.name,
        progress: progress,
      );
      _installs
        ..removeWhere((i) => i.id == c.cmdId)
        ..insert(0, install);
      _downloads
        ..removeWhere((d) => d.id == c.cmdId)
        ..insert(0, download);
    }

    show(RemoteInstallState.downloading, progress: 0);
    var step = 0;
    late final Timer timer;
    timer = Timer.periodic(const Duration(milliseconds: 450), (_) async {
      step++;
      if (step <= 5) {
        show(RemoteInstallState.downloading, progress: step * 20);
      } else if (step == 6) {
        show(RemoteInstallState.installing);
      } else {
        timer.cancel();
        _timers.remove(timer);
        final id = await _addMod(item, file, c.folder);
        show(RemoteInstallState.done, ids: [id]);
      }
      onChange?.call();
    });
    _timers.add(timer);
    return true;
  }

  Future<String> _addMod(
    SourceItem item,
    SourceFile file,
    String? folder,
  ) async {
    final link = SourceLink(
      sourceId: item.sourceId,
      itemId: item.id,
      fileId: file.id,
      updatedAt: item.updatedAt,
    );
    final old = _mods.values
        .where((m) => m.source?.itemId == item.id)
        .firstOrNull;
    if (old != null) {
      _mods[old.id] = _with(old, source: link); // An update keeps its state.
      return old.id;
    }
    final character = _characters
        .where((ch) => ch.name == item.category)
        .firstOrNull;
    final group = (folder != null && folder.isNotEmpty)
        ? folder
        : 'Characters/${character?.name ?? 'Other'}';
    final id = 'installed-${++_installed}';
    final seed = DemoPicture.seedOf(item.thumbnailUrl!) ?? 1;
    await pictures.ensure(seed);
    _pictureOf[id] = seed;
    _mods[id] = ModSummary(
      id: id,
      gameId: DemoLibrary.gameId,
      name: item.name,
      relativePath: '$group/${item.name}',
      groupPath: group,
      category: 'character',
      characterId: character?.id,
      enabled: false,
      rev: 1,
      hasPreview: true,
      source: link,
    );
    return id;
  }

  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
  }
}
