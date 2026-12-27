import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_mobile/demo/demo_library.dart';
import 'package:moe_mobile/demo/demo_menu.dart';
import 'package:moe_mobile/demo/demo_pc_io.dart';
import 'package:moe_mobile/demo/demo_pictures.dart';
import 'package:moe_mobile/demo/demo_source.dart';
import 'package:moe_mobile/platform/store.dart';
import 'package:moe_mobile/state/demo.dart';
import 'package:moe_mobile/state/sources.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/client.dart';

SetModEnabled _switch(String id, bool on) => SetModEnabled(
  cmdId: randomToken(8),
  createdAt: DateTime.now(),
  gameId: DemoLibrary.gameId,
  modId: id,
  enabled: on,
);

bool _on(GameState s, String id) =>
    s.mods.firstWhere((m) => m.id == id).enabled;

Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await loadGamesFromDisk();
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('moe-demo-test');
    AppStore.instance = MemoryStore();
  });
  tearDown(() => temp.delete(recursive: true));

  test('the demo names no real game', () {
    final text = [
      DemoLibrary.game.name,
      for (final m in DemoLibrary.mods()) m.name,
      for (final i in DemoLibrary.catalog) '${i.name} ${i.description}',
    ].join(' ').toLowerCase();
    for (final g in BuiltinGames.all.where((g) => g.id != 'demo')) {
      expect(text, isNot(contains(g.name.toLowerCase())));
      for (final c in g.characters) {
        expect(
          RegExp('\\b${RegExp.escape(c.name.toLowerCase())}\\b').hasMatch(text),
          isFalse,
          reason: '${c.name} of ${g.name}',
        );
      }
    }
    expect(DemoLibrary.catalog.any((i) => i.mature), isFalse);
  });

  group('demo state', () {
    late DemoState demo;
    setUp(() async {
      demo = DemoState(await DemoPictures.open(temp));
      await demo.prepare();
    });
    tearDown(() => demo.dispose());

    test(
      'starts with a clash; turning a mod on turns its character off',
      () async {
        expect(demo.state().conflicts, [('mira-summer', 'mira-knight')]);
        await demo.run([_switch('mira-cozy', true)]);
        final s = demo.state();
        expect(_on(s, 'mira-cozy'), isTrue);
        expect(_on(s, 'mira-summer'), isFalse);
        expect(_on(s, 'mira-knight'), isFalse);
        expect(s.conflicts, isEmpty);
        expect(File(demo.previewOf('mira-cozy')!).existsSync(), isTrue);
      },
    );

    test('keeping a clash stops listing it', () async {
      await demo.run([
        KeepMods(
          cmdId: 'k',
          createdAt: DateTime.now(),
          gameId: DemoLibrary.gameId,
          duplicates: false,
          modIds: const ['mira-knight', 'mira-summer'],
        ),
      ]);
      expect(demo.state().conflicts, isEmpty);
    });

    test('turn all off saves a profile that brings them back', () async {
      final before = [
        for (final m in demo.state().mods)
          if (m.enabled) m.id,
      ];
      await demo.run([
        TurnAllOff(cmdId: 't', createdAt: DateTime.now(), gameId: 'demo'),
      ]);
      expect(demo.state().mods.where((m) => m.enabled), isEmpty);
      expect(demo.state().profiles.where((p) => p.auto), hasLength(1));
      await demo.run([
        ApplyProfile(
          cmdId: 'p',
          createdAt: DateTime.now(),
          gameId: 'demo',
          profileId: 'auto',
        ),
      ]);
      expect([
        for (final m in demo.state().mods)
          if (m.enabled) m.id,
      ], before);
    });

    test('keys cycle and looks are picked', () async {
      final mod = demo.state().mods.firstWhere(
        (m) => m.id == DemoLibrary.lookMod,
      );
      expect(mod.keyBindings.single.section, DemoLibrary.lookSection);
      PressModKey press({bool reverse = false}) => PressModKey(
        cmdId: randomToken(8),
        createdAt: DateTime.now(),
        gameId: 'demo',
        modId: mod.id,
        section: DemoLibrary.lookSection,
        reverse: reverse,
      );
      int look() => demo
          .state()
          .mods
          .firstWhere((m) => m.id == mod.id)
          .keyState[DemoLibrary.lookSection]!;
      await demo.run([press()]);
      expect(look(), 1);
      await demo.run([press(reverse: true), press(reverse: true)]);
      expect(look(), 2);
      expect(File(demo.lookOf(mod.id, 2)!).existsSync(), isTrue);
    });

    test('a mod gets another character, a new one, none', () async {
      ModSummary mod() =>
          demo.state().mods.firstWhere((m) => m.id == 'mira-cozy');
      Future<void> set({String? to, String? name}) async {
        final r = await demo.run([
          SetCharacter(
            cmdId: randomToken(8),
            createdAt: DateTime.now(),
            gameId: 'demo',
            modId: 'mira-cozy',
            character: to,
            newCharacter: name,
          ),
        ]);
        expect(r.single.isDone, isTrue);
      }

      await set(to: 'juno');
      expect((mod().characterId, mod().characterPicked), ('juno', true));
      await set(name: 'New One');
      expect(mod().characterId, 'new_one');
      expect(demo.state().characters.last.name, 'New One');
      await set(to: unassignedOverride);
      expect((mod().characterId, mod().characterPicked), (null, true));
      await set();
      expect((mod().characterId, mod().characterPicked), ('mira', false));
    });

    test('the in-game menu changes the mod', () async {
      ModSummary mod() =>
          demo.state().mods.firstWhere((m) => m.id == DemoLibrary.menuMod);
      Future<CommandResult> set(String item, double? value) async =>
          (await demo.run([
            SetMenuItem(
              cmdId: randomToken(8),
              createdAt: DateTime.now(),
              gameId: 'demo',
              modId: DemoLibrary.menuMod,
              item: item,
              value: value,
            ),
          ])).single;
      expect(mod().menuState.keys, [
        for (final i in mod().menu!.items)
          if (i.kind != MenuItemKind.action) i.id,
      ]);
      expect((await set('hat', 0)).isDone, isTrue);
      await set('glow', 0.9);
      expect(mod().menuState, containsPair('hat', 0));
      expect(mod().menuState, containsPair('glow', 0.9));
      await set(DemoLibrary.menuReset, null);
      expect(mod().menuState, DemoLibrary.menuDefaults);
      expect((await set('cape', 1)).status, CommandStatus.rejected);
      await demo.run([_switch(DemoLibrary.menuMod, false)]);
      expect((await set('hat', 0)).status, CommandStatus.rejected);
    });

    test('the in-game menu has a look of its own', () {
      final menu = demo
          .state()
          .mods
          .firstWhere((m) => m.id == DemoLibrary.menuMod)
          .menu!;
      final page = demo.menuViewOf(DemoLibrary.menuMod)!.pages.single;
      expect(
        page.spots.map((s) => s.item),
        unorderedEquals([for (final i in menu.items) i.id]),
      );
      for (final boots in menu.item('boots')!.values) {
        final view = DemoMenu.view({'boots': boots});
        for (final q in view.pages.single.pictures) {
          final file = demo.menuTextureOf(DemoLibrary.menuMod, q.texture);
          expect(File(file!).lengthSync(), greaterThan(0));
        }
      }
      expect(demo.menuViewOf('mira-cozy'), isNull);
      expect(demo.menuTextureOf(DemoLibrary.menuMod, '../x'), isNull);
    });

    test('an install shows progress, then adds the mod off', () async {
      final item = DemoLibrary.catalog.first;
      final results = await demo.run([
        InstallFromSource(
          cmdId: 'i1',
          createdAt: DateTime.now(),
          gameId: 'demo',
          sourceId: DemoLibrary.sourceId,
          itemId: item.id,
        ),
      ]);
      expect(results.single.isDone, isTrue);
      expect(demo.state().downloads.first.status, DownloadStatus.downloading);
      final until = DateTime.now().add(const Duration(seconds: 10));
      while (demo.state().installs.first.state != RemoteInstallState.done) {
        if (DateTime.now().isAfter(until)) fail('No install');
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final s = demo.state();
      final id = s.installs.first.modIds.single;
      final mod = s.mods.firstWhere((m) => m.id == id);
      expect(mod.enabled, isFalse);
      expect(mod.source?.itemId, item.id);
      expect(mod.characterId, 'mira');
      expect(s.downloads.first.status, DownloadStatus.done);
    });
  });

  test('the app connects to the pretend PC like to a PC', () async {
    HttpOverrides.global = null;
    final demo = await DemoPc.start(pictures: temp);
    final client = SyncClient(demo.pc)..start();
    try {
      await client.changes
          .firstWhere((_) => client.inSync)
          .timeout(const Duration(seconds: 10));
      final game = client.mirror!.games[DemoLibrary.gameId]!;
      expect(game.mods, hasLength(DemoLibrary.mods().length));
      expect(BuiltinGames.byId(DemoLibrary.gameId)?.name, 'Demo Garden');
      final png = await client.preview(DemoLibrary.gameId, 'juno-lab');
      expect(png?.take(4), [0x89, 0x50, 0x4E, 0x47]);
      final result = await client.send([_switch('juno-garden', true)]);
      expect(result.single.isDone, isTrue);
      if (!_on(client.mirror!.games['demo']!, 'juno-garden')) {
        await client.changes
            .firstWhere(
              (_) => _on(client.mirror!.games['demo']!, 'juno-garden'),
            )
            .timeout(const Duration(seconds: 5));
      }
      expect(_on(client.mirror!.games['demo']!, 'juno-lab'), isFalse);
    } finally {
      await client.dispose();
      await demo.stop();
    }
  });

  test('demo source pages, searches and reads its links', () async {
    final source = DemoSource();
    final first = await source.browse('demo');
    expect(first.items, hasLength(DemoSource.pageSize));
    expect(first.hasMore, isTrue);
    final found = await source.browse('demo', query: 'pip');
    expect(found.items.every((i) => i.name.startsWith('Pip')), isTrue);
    expect(source.itemIdFromUrl('${source.pageUrl('105')}'), '105');
    expect(source.itemIdFromUrl('https://example.com/mods/1'), isNull);
    expect(DemoPicture.seedOf(first.items.first.thumbnailUrl!), isNotNull);
    expect(source.supportsGame('zzz'), isFalse);
  });

  group('mature setting', () {
    ProviderContainer make() {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      return c;
    }

    test('is locked at first; showing needs the unlock', () async {
      final c = make();
      final s = await c.read(matureProvider.future);
      expect(s.unlocked, isFalse);
      await c.read(matureProvider.notifier).setShow(true);
      expect(c.read(matureProvider).value!.showing, isFalse);
      await c.read(matureProvider.notifier).unlock();
      await c.read(matureProvider.notifier).setShow(true);
      expect(c.read(matureProvider).value!.showing, isTrue);
    });

    test('the unlock is saved; lock hides them again', () async {
      final a = make();
      await a.read(matureProvider.future);
      await a.read(matureProvider.notifier).unlock();
      final b = make();
      expect((await b.read(matureProvider.future)).unlocked, isTrue);
      await b.read(matureProvider.notifier).lock();
      final c = make();
      final s = await c.read(matureProvider.future);
      expect(s.unlocked || s.show, isFalse);
    });

    test('who had them on keeps them', () async {
      await AppStore.instance.write('browse.json', '{"showMature":true}');
      final s = await make().read(matureProvider.future);
      expect(s.showing, isTrue);
    });

    test('never in the demo', () async {
      await AppStore.instance.write('browse.json', '{"showMature":true}');
      final c = make();
      await c.read(demoModeProvider.notifier).set(true);
      final s = await c.read(matureProvider.future);
      expect(s.showing, isFalse);
      expect(c.read(modSourcesProvider).single, isA<DemoSource>());
    });
  });
}
