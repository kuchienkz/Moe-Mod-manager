import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_desktop/state/game_library.dart';
import 'package:moe_desktop/state/game_vars.dart';
import 'package:moe_desktop/state/mod_menus.dart';
import 'package:moe_desktop/state/running_games.dart';
import 'package:moe_desktop/state/settings.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:path/path.dart' as p;

/// A library that is just what the test says.
class _Library extends GameLibraryController {
  _Library(super.gameId, this.initial);

  final GameLibraryState initial;

  @override
  GameLibraryState build() => initial;

  void show(GameLibraryState s) => state = s;
}

class _Running extends RunningGames {
  @override
  Set<String> build() => {'zzz'};

  void show(Set<String> s) => state = s;
}

/// Stands in for the game with 3DMigoto: loads the bridge file on F10 and
/// runs the chords pressed.
class _Game {
  _Game(this.bridgeFile);

  final File bridgeFile;
  String? _loaded;
  String outcome = 'sent';
  final vars = <String, double>{};
  final log = <String>[];

  Future<Object?> call(MethodCall call) async {
    switch (call.method) {
      case 'find':
        return {
          'pid': 1,
          'elevated': false,
          'foreground': true,
          'hasWindow': true,
        };
      case 'pressKey':
        final args = call.arguments as Map;
        if (outcome != 'sent') return outcome;
        final vk = args['vk'] as int;
        if (vk == 0x79) {
          log.add('F10');
          _loaded = bridgeFile.existsSync()
              ? bridgeFile.readAsStringSync()
              : null;
          return outcome;
        }
        expect(vk, 0x87);
        var code = 0;
        for (final m in (args['mods'] as List).cast<int>()) {
          code |= 1 << (m - 0x7C);
        }
        final body = _loaded!
            .split('[CommandListSet$code]\n')[1]
            .split('[')
            .first;
        for (final line in body.trim().split('\n')) {
          if (!line.startsWith(r'$')) continue;
          final [name, value] = line.split(' = ');
          vars[name.split(r'\').last] = double.parse(value);
          log.add('${name.split(r'\').last}=$value');
        }
        return outcome;
    }
    return null;
  }
}

Future<void> _until(bool Function() test, String what) async {
  final until = DateTime.now().add(const Duration(seconds: 20));
  while (!test()) {
    if (DateTime.now().isAfter(until)) fail('Never: $what');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await loadGamesFromDisk();
  final fixture = File('../../packages/moe_core/test/fixtures/garden_menu.ini')
      .readAsStringSync();
  const channel = MethodChannel('moe/game');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory tmp;
  late String root;
  late File bridgeFile;
  late _Library library;
  late _Running running;
  late _Game game;
  late ProviderContainer container;

  LibraryMod mod({bool on = true, String ini = 'Garden.ini'}) {
    final folder = on ? 'Garden' : 'DISABLED_Garden';
    return LibraryMod(
      id: 'm',
      gameId: 'zzz',
      folderName: folder,
      relativePath: folder,
      absolutePath: p.join(root, 'Garden'),
      iniFiles: [ini],
      hashes: const {},
      keyBindings: const [],
      fingerprint: 'f$on',
    );
  }

  GameLibraryState state(List<LibraryMod> mods) =>
      GameLibraryState(modsRoot: root, mods: mods);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('moe_menus_test_');
    // Like ZZMI with a Mods folder of its own for the app.
    root = p.join(tmp.path, 'ZZMI', 'Mods', 'Mine');
    await Directory(p.join(root, 'Garden', 'icons')).create(recursive: true);
    await File(p.join(tmp.path, 'ZZMI', 'd3dx.ini'))
        .writeAsString('[Hunting]\nreload_config = no_modifiers VK_F10\n');
    await File(p.join(root, 'Garden', 'Garden.ini')).writeAsString(fixture);
    await File(p.join(root, 'Garden', 'icons', 'hat.png'))
        .writeAsBytes([1, 2, 3]);
    bridgeFile = File(p.join(root, MenuBridge.fileName));
    game = _Game(bridgeFile);
    messenger.setMockMethodCallHandler(channel, game.call);
    messenger.setMockMethodCallHandler(
      const MethodChannel('moe/toast'),
      (_) async => null,
    );
    container = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWith((_) async => tmp),
        gameLibraryProvider('zzz')
            .overrideWith(() => library = _Library('zzz', state([mod()]))),
        runningGamesProvider.overrideWith(() => running = _Running()),
      ],
    );
    container.listen(modMenusProvider('zzz'), (_, _) {});
    await container.read(settingsProvider.future);
    await container.read(modMenusProvider('zzz').notifier).sync();
  });

  tearDown(() async {
    container.dispose();
    messenger.setMockMethodCallHandler(channel, null);
    await tmp.delete(recursive: true);
  });

  ModMenus menus() => container.read(modMenusProvider('zzz').notifier);
  ModMenuInfo? info() => container.read(modMenusProvider('zzz'))['m'];

  test('reads the menu, its state and its pictures', () {
    expect(info()!.menu.items, hasLength(6));
    expect(info()!.values, {
      'hat': 1,
      'scarf': 0,
      'boots': 0,
      'gloves': 1,
      'glow': 0.5,
    });
    expect(info()!.icons.keys, ['hat']);
    expect(info()!.menu.item('hat')!.hasIcon, isTrue);
    expect(info()!.menu.item('scarf')!.hasIcon, isFalse);
  });

  test('shows the menu as the game does', () async {
    // Only the hat has a picture file in this mod.
    final view = menus().viewOf('m')!;
    expect(view.pages.single.pictures.single.texture, 'resourcehaticon');
    expect(view.pages.single.pictures.single.opacity, 1);
    expect(menus().viewOf('m'), same(view));
    expect(
      await menus().textureOf('m', 'resourcehaticon'),
      endsWith('hat.png'),
    );
    expect(await menus().textureOf('m', 'resourcescarficon'), isNull);
    expect(await menus().textureOf('m', r'..\..\d3dx.ini'), isNull);
    expect(menus().viewOf('other'), isNull);
  });

  test('the bridge file is there while a mod with a menu is on', () async {
    final text = bridgeFile.readAsStringSync();
    expect(text, contains(r'$\Mods\Mine\Garden\Garden.ini\boots = 2'));
    // The mod itself is as it was.
    expect(
      File(p.join(root, 'Garden', 'Garden.ini')).readAsStringSync(),
      fixture,
    );
    library.show(state([mod(on: false)]));
    await _until(() => !bridgeFile.existsSync(), 'bridge file gone');
    expect(info(), isNotNull);
    library.show(state([mod()]));
    await _until(bridgeFile.existsSync, 'bridge file back');
    expect(bridgeFile.readAsStringSync(), text);
  });

  test('sets things in the game, after a first reload', () async {
    final all = await Future.wait([
      menus().set('m', 'hat', 0),
      menus().set('m', 'glow', 0.75),
    ]);
    expect(all.map((r) => r.status), everyElement(CommandStatus.applied));
    expect(game.log, ['F10', 'hat=0', 'glow=0.75']);
    expect(info()!.values, containsPair('hat', 0));
    expect(info()!.values, containsPair('glow', 0.75));

    game.log.clear();
    final action = info()!.menu.items.last.id;
    await menus().set('m', action, null);
    expect(game.vars, {'hat': 1, 'glow': 0.75, 'scarf': 1, 'boots': 2});
    expect(game.log, isNot(contains('F10')));
    expect(info()!.values, containsPair('boots', 2));

    // The game stopped: what was not saved is gone.
    running.show(const {});
    await _until(() => info()!.values['hat'] == 1.0, 'hat back');
    expect(info()!.values['boots'], 0);
  });

  test('a game that already has the file is not reloaded', () async {
    final stamp = RegExp(r'post \$stamp = (\d+)')
        .firstMatch(bridgeFile.readAsStringSync())!
        .group(1);
    game._loaded = bridgeFile.readAsStringSync();
    final saved = File(p.join(tmp.path, 'ZZMI', 'd3dx_user.ini'));
    await saved.writeAsString(
      '[Constants]\n'
      r'$\mods\mine\garden\garden.ini\boots = 1'
      '\n${MenuBridge.stampKey} = $stamp\n',
    );
    await saved.setLastModified(DateTime.now().add(const Duration(minutes: 1)));
    await container.read(gameVarsProvider('zzz').notifier).refresh();
    expect(info()!.values['boots'], 1);
    final r = await menus().set('m', 'scarf', 1);
    expect(r.status, CommandStatus.applied);
    expect(game.log, ['scarf=1']);
  });

  test('says why it cannot', () async {
    expect(
      (await menus().set('m', 'cape', 1)).message,
      'The mod has no such menu item.',
    );
    expect((await menus().set('x', 'hat', 1)).status, CommandStatus.rejected);
    game.outcome = 'notForeground';
    final r = await menus().set('m', 'hat', 0);
    expect(r.status, CommandStatus.rejected);
    expect(r.message, isNotEmpty);
    expect(info()!.values['hat'], 1);
    library.show(state([mod(on: false)]));
    expect((await menus().set('m', 'hat', 0)).message, contains('is off'));
  });
}
