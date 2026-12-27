import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_preview/moe_preview.dart' show decodeDds, encodePng;
import 'package:moe_protocol/moe_protocol.dart';
import 'package:path/path.dart' as p;

import '../platform/game_bridge.dart';
import 'game_bridge.dart';
import 'game_library.dart';
import 'game_vars.dart';
import 'mod_keys.dart';
import 'running_games.dart';
import 'settings.dart';

/// The menu a mod draws in the game, and what it is set to.
final class ModMenuInfo {
  const ModMenuInfo({
    required this.menu,
    required this.values,
    required this.icons,
    required this.stamp,
  });

  final ModMenu menu;

  /// Item id to its value now.
  final Map<String, double> values;

  /// Item id to its picture file.
  final Map<String, String> icons;

  /// Changes when the pictures do.
  final int stamp;
}

/// The menus of a game's mods, by mod id (mods that are off too).
///
/// The menus are read from the mods' ini files (`MenuReader`, in the
/// background). To change something in the running game, the app keeps one
/// ini file of its own at the top of the Mods folder (`MenuBridge`), which
/// has a key chord for every value the menus of the active mods can set,
/// and presses those.
final modMenusProvider =
    NotifierProvider.family<ModMenus, Map<String, ModMenuInfo>, String>(
      ModMenus.new,
    );

class ModMenus extends Notifier<Map<String, ModMenuInfo>> {
  ModMenus(this.gameId);

  final String gameId;

  /// The game does not look at keys while it reloads its mods.
  static const reloadTime = Duration(seconds: 4);

  /// A game found this soon was running before the app.
  static const _startUp = Duration(seconds: 10);

  /// Mod id to its menu (null: it has none) and the files it was read from.
  final _read = <String, ({String stamp, _Read? menu})>{};

  MenuBridge? _bridge;

  /// When [_bridge] was written, and why it could not be.
  DateTime? _writtenAt;
  String? _writeError;

  /// The bridge the game has loaded, as far as this app saw it happen.
  int? _loaded;
  DateTime? _reloadedAt;
  final _startedAt = DateTime.now();

  Future<void>? _refreshing;
  bool _again = false;
  Future<void> _turn = Future.value();

  @override
  Map<String, ModMenuInfo> build() {
    ref.listen(gameLibraryProvider(gameId).select((s) => s.mods), (_, _) {
      unawaited(sync());
    });
    ref.listen(gameVarsProvider(gameId), (_, _) => _update());
    ref.listen(runningGamesProvider.select((s) => s.contains(gameId)), (
      _,
      running,
    ) {
      // A game that starts now reads the file as it is now.
      _loaded = running && DateTime.now().difference(_startedAt) > _startUp
          ? _bridge?.stamp
          : null;
    });
    Future.microtask(sync);
    return const {};
  }

  /// Reads new and changed menus and brings the bridge file up to date.
  Future<void> sync() {
    if (_refreshing case final running?) {
      _again = true;
      return running;
    }
    return _refreshing = _sync().whenComplete(() => _refreshing = null);
  }

  Future<void> _sync() async {
    do {
      _again = false;
      if (!ref.mounted) return;
      final lib = ref.read(gameLibraryProvider(gameId));
      final root = lib.modsRoot;
      if (root == null) return;
      await _readMenus(lib.mods, root);
      if (!ref.mounted) return;
      _update();
      await _writeBridge(root);
    } while (_again && ref.mounted);
  }

  Future<void> _readMenus(List<LibraryMod> mods, String root) async {
    final ids = {for (final m in mods) m.id};
    _read.removeWhere((id, _) => !ids.contains(id));
    final wanted = [
      for (final m in mods)
        if (_read[m.id]?.stamp != _stampOf(m)) m,
    ];
    if (wanted.isEmpty) return;
    final importer = importerDirOf(root);
    final paths = {
      for (final m in wanted)
        m.id: [
          for (final rel in m.iniFiles)
            p.joinAll([m.absolutePath, ...rel.split('/')]),
        ],
    };
    // Few mods have one: find those first, all in one go.
    final candidates = await _findMenus(paths);
    String? icons;
    for (final m in wanted) {
      if (!ref.mounted) return;
      _Read? menu;
      if (candidates[m.id] case final inis?) {
        icons ??= p.join(
          (await ref.read(appDataDirProvider.future)).path,
          'menus',
          gameId,
        );
        final dir = p.join(icons, m.id);
        try {
          menu = await _readInBackground(
            m.id,
            m.absolutePath,
            inis,
            importer,
            dir,
          );
        } catch (_) {
          // A menu nobody can read is as good as none.
        }
      }
      _read[m.id] = (stamp: _stampOf(m), menu: menu);
      if (menu != null && ref.mounted) _update();
    }
  }

  static String _stampOf(LibraryMod m) => '${m.absolutePath}|${m.fingerprint}';

  /// Works out what every menu is set to.
  void _update() {
    final vars = ref.read(gameVarsProvider(gameId).notifier);
    final out = <String, ModMenuInfo>{};
    for (final MapEntry(key: id, value: (stamp: _, menu: read))
        in _read.entries) {
      if (read == null) continue;
      final now = _valuesOf(vars, id, read);
      final values = {
        for (final i in read.menu.items)
          if (i.kind != MenuItemKind.action) i.id: now['\$${i.id}'] ?? 0.0,
      };
      final old = state[id];
      out[id] =
          old != null &&
              identical(old.menu, read.menu) &&
              values.entries.every((e) => old.values[e.key] == e.value)
          ? old
          : ModMenuInfo(
              menu: read.menu,
              values: values,
              icons: read.icons,
              stamp: read.iconStamp,
            );
    }
    if (out.length != state.length ||
        out.entries.any((e) => !identical(state[e.key], e.value))) {
      state = out;
    }
  }

  Map<String, double> _valuesOf(GameVars vars, String modId, _Read read) => {
    for (final name in read.script.variables)
      name:
          vars.valueOf(
            modId,
            d3dxUserKey(read.namespace, name),
            persist: read.script.persistent.contains(name),
          ) ??
          read.script.defaults[name] ??
          0,
  };

  // ---- As the game draws it -----------------------------------------------

  /// How the menu of [modId] looks in the game now.
  MenuView? viewOf(String modId) {
    final read = _read[modId]?.menu;
    if (read == null) return null;
    final now = _valuesOf(
      ref.read(gameVarsProvider(gameId).notifier),
      modId,
      read,
    );
    if (read.view case (final view, final of)
        when of.length == now.length &&
            of.entries.every((e) => now[e.key] == e.value)) {
      return view;
    }
    final view = read.script.view(
      now,
      opacity: read.opacity,
      hasTexture: (t) => read.sourceOf(t) != null,
    );
    read.view = (view, now);
    return view;
  }

  /// The file of a picture of [viewOf], made a PNG first if needed.
  Future<String?> textureOf(String modId, String texture) async {
    final read = _read[modId]?.menu;
    final source = read?.sourceOf(texture);
    if (read == null || source == null) return null;
    return read.textures[texture] ??= _pictureInBackground(
      source,
      read.pictureDir,
    );
  }

  // ---- The bridge file ----------------------------------------------------

  Future<void> _writeBridge(String root) async {
    final active = {
      for (final m in ref.read(gameLibraryProvider(gameId)).mods)
        if (m.active) m.id,
    };
    final bridge = MenuBridge.build([
      for (final MapEntry(key: id, value: (stamp: _, menu: read))
          in _read.entries)
        if (read != null && active.contains(id)) read.bridge,
    ]);
    if (_bridge?.text == bridge.text && _writeError == null) return;
    final file = File(p.join(root, MenuBridge.fileName));
    try {
      final exists = await file.exists();
      if (bridge.isEmpty) {
        if (exists) await file.delete();
        _writtenAt = null;
      } else if (exists && await file.readAsString() == bridge.text) {
        _writtenAt = await file.lastModified();
      } else {
        await file.writeAsString(bridge.text, flush: true);
        _writtenAt = await file.lastModified();
      }
      _writeError = null;
    } on FileSystemException catch (e) {
      _writeError = e.message;
    }
    _bridge = bridge;
  }

  /// The game was just told to reload its mods.
  void reloaded() {
    _loaded = _bridge?.stamp;
    _reloadedAt = DateTime.now();
  }

  /// The game has the bridge file as it is now: this app saw it load, or
  /// the game said so in `d3dx_user.ini` since the file was written.
  bool get _isLoaded {
    final stamp = _bridge?.stamp;
    if (stamp == null) return false;
    if (_loaded == stamp) return true;
    final vars = ref.read(gameVarsProvider(gameId).notifier);
    final (written, saved) = (_writtenAt, vars.savedAt);
    return written != null &&
        saved != null &&
        saved.isAfter(written) &&
        vars.saved(MenuBridge.stampKey) == stamp;
  }

  // ---- Changing things ----------------------------------------------------

  static KeyResult _reject(String why) =>
      (status: CommandStatus.rejected, message: why, report: null);

  static const _done = (
    status: CommandStatus.applied,
    message: null,
    report: null,
  );

  /// Puts item [itemId] of [modId]'s menu on [value] in the running game
  /// (null: clicks it once), with everything the mod changes along with
  /// it. [toFront]: see [ModKeys.press]. One at a time, in the order asked.
  Future<KeyResult> set(
    String modId,
    String itemId,
    double? value, {
    bool toFront = false,
  }) {
    final result = _turn.then((_) async {
      try {
        return await _set(modId, itemId, value, toFront: toFront);
      } catch (e, s) {
        return (
          status: CommandStatus.failed,
          message: 'Could not change it in the game.',
          report: ErrorReport.from(
            e,
            s,
            where: 'Use mod menu',
            data: {'game': gameId, 'mod': modId, 'item': itemId},
          ),
        );
      }
    });
    _turn = result.then((_) {});
    return result;
  }

  Future<KeyResult> _set(
    String modId,
    String itemId,
    double? value, {
    required bool toFront,
  }) async {
    final game = BuiltinGames.byId(gameId);
    if (game == null) return _reject('This game is not set up on the PC.');
    await sync();
    final mod = ref
        .read(gameLibraryProvider(gameId))
        .mods
        .where((m) => m.id == modId)
        .firstOrNull;
    if (mod == null) return _reject('Mod not found on the PC.');
    if (!mod.active) return _reject('${mod.name} is off. Turn it on first.');
    final read = _read[modId]?.menu;
    if (read == null || read.menu.item(itemId) == null) {
      return _reject('The mod has no such menu item.');
    }
    if (_writeError case final why?) {
      return _reject('Cannot write to the Mods folder: $why');
    }
    final bridge = _bridge!;
    if (bridge.leftOut.contains(modId)) {
      return _reject(
        read.bridge.reachable
            ? 'Too many mods with menus are on. Turn some off first.'
            : 'The game cannot set this mod while its folder name has a '
                  'comma, semicolon or equals sign. Rename the folder.',
      );
    }

    if (toFront) await GameProcessBridge.toFront(game);
    if (!_isLoaded) {
      final gameBridge = ref.read(gameBridgeProvider);
      final outcome = await gameBridge.reload(
        gameId,
        summary: 'Getting mod menus ready',
      );
      if (outcome != KeyPressOutcome.sent) {
        final key = await gameBridge.reloadKey(gameId);
        return _result(outcome, GameBridge.explain(outcome, key.label));
      }
    }
    if (_reloadedAt case final at?) {
      final left = reloadTime - DateTime.now().difference(at);
      if (left > Duration.zero) await Future<void>.delayed(left);
    }

    final vars = ref.read(gameVarsProvider(gameId).notifier);
    final changes = read.script.apply(
      itemId,
      value,
      _valuesOf(vars, modId, read),
      time: DateTime.now().millisecondsSinceEpoch % 100000 / 1000,
    );
    if (changes == null) return _reject('The menu cannot be set to that.');
    final twins = read.script.twins;
    final keys = <(String, double, KeySpec)>[];
    for (final MapEntry(key: name, value: v) in changes.entries) {
      if (twins.contains(name)) continue;
      final key = bridge.keyFor(modId, name, v);
      if (key == null) return _reject('The menu cannot be set to that.');
      keys.add((name, v, key));
    }
    for (final (i, (name, v, key)) in keys.indexed) {
      if (i > 0) await Future<void>.delayed(ModKeys.pressGap);
      final outcome = await GameProcessBridge.press(game, key);
      if (outcome != KeyPressOutcome.sent) {
        return _result(outcome, _explain(outcome));
      }
      vars.record(modId, {
        for (final n in [name, ...?read.bridge.twins[name]])
          d3dxUserKey(read.namespace, n): v,
      });
    }
    return _done;
  }

  static KeyResult _result(KeyPressOutcome outcome, String? message) => (
    status: switch (outcome) {
      KeyPressOutcome.sent => CommandStatus.applied,
      KeyPressOutcome.notRunning ||
      KeyPressOutcome.notForeground => CommandStatus.rejected,
      KeyPressOutcome.elevated ||
      KeyPressOutcome.failed => CommandStatus.failed,
    },
    message: message,
    report: null,
  );

  static String? _explain(KeyPressOutcome outcome) => switch (outcome) {
    KeyPressOutcome.sent => null,
    KeyPressOutcome.notRunning => 'The game is not running.',
    KeyPressOutcome.notForeground => 'The game window is not in front.',
    KeyPressOutcome.elevated =>
      'The game runs as administrator, so Windows blocks the app. Turn on '
          '"Press keys in games run as administrator" on the PC (Settings, '
          'Phone and browsers).',
    KeyPressOutcome.failed => 'Could not reach the game.',
  };
}

/// A menu as read in the background.
final class _Read {
  _Read({
    required this.script,
    required this.menu,
    required this.bridge,
    required this.icons,
    required this.iconStamp,
    required this.dirs,
    required this.pictureDir,
    required this.opacity,
  });

  final MenuScript script;

  /// The script's menu, [MenuItem.hasIcon] only where the file was there.
  final ModMenu menu;
  final BridgeMenu bridge;
  final Map<String, String> icons;
  final int iconStamp;

  /// Where file names in the ini start from: its folder, else the importer.
  final List<String> dirs;

  /// Where pictures made of the mod's go.
  final String pictureDir;

  /// How see-through each `[CustomShader*]` draws.
  final Map<String, double> opacity;

  /// The last view and the values it was made for.
  (MenuView?, Map<String, double>)? view;
  final textures = <String, Future<String?>>{};
  final _sources = <String, String?>{};

  /// The mod's own file of a picture.
  String? sourceOf(String texture) => _sources.putIfAbsent(texture, () {
    final file = _find(script.textureFile(texture), dirs);
    return file != null && _isPicture(file) ? file : null;
  });

  String get namespace => bridge.namespace;
}

// Out here, so what is sent to the isolate is only what they are given.
Future<Map<String, List<String>>> _findMenus(Map<String, List<String>> paths) =>
    Isolate.run(() => _mayHaveMenu(paths));

Future<_Read?> _readInBackground(
  String modId,
  String modDir,
  List<String> inis,
  String importer,
  String iconDir,
) => Isolate.run(() => _readMenu(modId, modDir, inis, importer, iconDir));

Future<String?> _pictureInBackground(String source, String dir) =>
    Isolate.run(() => _picture(File(source), dir, maxSize: 1024));

/// The file an ini calls [name], in the first of [dirs] that has it.
String? _find(String? name, List<String> dirs) {
  if (name == null) return null;
  final parts = name.trim().split(RegExp(r'[\\/]')).where((s) => s.isNotEmpty);
  for (final dir in dirs) {
    final path = p.normalize(p.joinAll([dir, ...parts]));
    if (File(path).existsSync()) return path;
  }
  return null;
}

String _text(String path) =>
    utf8.decode(File(path).readAsBytesSync(), allowMalformed: true);

/// The ini files worth reading, by mod.
Map<String, List<String>> _mayHaveMenu(Map<String, List<String>> paths) {
  final out = <String, List<String>>{};
  for (final MapEntry(key: id, value: inis) in paths.entries) {
    for (final path in inis) {
      try {
        if (MenuReader.mayHaveMenu(_text(path))) (out[id] ??= []).add(path);
      } on FileSystemException {
        // Gone or locked; the next scan brings it back.
      }
    }
  }
  return out;
}

/// Reads the biggest menu in [inis] and saves its pictures in [iconDir].
_Read? _readMenu(
  String modId,
  String modDir,
  List<String> inis,
  String importer,
  String iconDir,
) {
  MenuScript? script;
  String? from;
  for (final path in inis) {
    final s = MenuReader.read(
      _text(path),
      file: p.relative(path, from: modDir).replaceAll(r'\', '/'),
    );
    if (s != null && s.items.length > (script?.items.length ?? 0)) {
      (script, from) = (s, path);
    }
  }
  if (script == null || from == null) return null;

  final icons = <String, String>{};
  var stamp = 0;
  final dirs = [p.dirname(from), importer];
  for (final item in script.items) {
    final path = _find(script.iconFile(item.id), dirs);
    if (path == null) continue;
    final source = File(path);
    final saved = _picture(source, iconDir, maxSize: 256);
    if (saved == null) continue;
    icons[item.id] = saved;
    stamp = Object.hash(
      stamp,
      source.lastModifiedSync().millisecondsSinceEpoch,
    );
  }
  final opacity = <String, double>{};
  for (final MapEntry(key: shader, value: name) in script.shaderFiles.entries) {
    if (_find(name, dirs) case final path?) {
      opacity[shader] = MenuScript.opacityOf(_text(path));
    }
  }
  return _Read(
    script: script,
    menu: ModMenu(
      file: script.file,
      openKeys: script.menu.openKeys,
      items: [
        for (final i in script.items) i.withIcon(icons.containsKey(i.id)),
      ],
    ),
    bridge: script.forBridge(modId, p.relative(from, from: importer)),
    icons: icons,
    iconStamp: stamp & 0x3FFFFFFF,
    dirs: dirs,
    pictureDir: iconDir,
    opacity: opacity,
  );
}

const _shown = {'.png', '.jpg', '.jpeg', '.bmp'};

bool _isPicture(String path) {
  final type = p.extension(path).toLowerCase();
  return type == '.dds' || _shown.contains(type);
}

/// The picture as a file the apps can show: the mod's own, or a PNG made
/// of its DDS. The time in the name makes a changed one a new file.
String? _picture(File source, String dir, {required int maxSize}) {
  if (!_isPicture(source.path)) return null;
  if (_shown.contains(p.extension(source.path).toLowerCase())) {
    return source.path;
  }
  try {
    final time = source.lastModifiedSync().millisecondsSinceEpoch;
    final name = p.basenameWithoutExtension(source.path);
    // Files of the same name can come from different folders.
    final from = _hash(p.dirname(source.path)).toRadixString(36);
    final file = File(
      p.join(dir, '$name-$from-${time.toRadixString(36)}-$maxSize.png'),
    );
    if (!file.existsSync()) {
      final image = decodeDds(source.readAsBytesSync(), maxSize: maxSize);
      if (image == null) return null;
      file
        ..createSync(recursive: true)
        ..writeAsBytesSync(encodePng(image));
    }
    return file.path;
  } catch (_) {
    return null; // No picture; the item shows its name.
  }
}

/// The same in every run, unlike `hashCode`.
int _hash(String s) => s.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0x3FFFFFFF);
