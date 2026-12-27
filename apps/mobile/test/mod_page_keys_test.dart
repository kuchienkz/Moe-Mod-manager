import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_mobile/state/link.dart';
import 'package:moe_mobile/state/outbox.dart';
import 'package:moe_mobile/state/remote.dart';
import 'package:moe_mobile/ui/mod_page.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/moe_sync.dart';
import 'package:moe_ui/moe_ui.dart';

const _ini = r'''
[KeyPrevOutfit]
key = VK_LEFT
type = cycle
$swap = 3,2,1,0
[KeyNextOutfit]
; Outfits
key = VK_RIGHT
type = cycle
$swap = 0,1,2,3
[KeyMouse]
key = VK_LBUTTON
''';

Future<void> main() async {
  await loadGamesFromDisk();
  late SyncServer server;
  late SyncClient client;
  late RemoteControl remote;
  late DesktopSyncConfig config;
  final pressed = <PressModKey>[];
  final set = <SetMenuItem>[];
  final textures = <String>[];
  final characters = <SetCharacter>[];
  var refuse = false;

  setUp(() async {
    // Widget tests fake HTTP; this one talks to a real PC on loopback.
    HttpOverrides.global = null;
    pressed.clear();
    set.clear();
    textures.clear();
    characters.clear();
    refuse = false;
    config = DesktopSyncConfig(
      pcId: 'pc1',
      identity: ServerIdentity.generate(),
    );
    server = SyncServer(
      config: config,
      saveConfig: (c) async => config = c,
      pcName: 'Test PC',
      previewPathOf: (_, _) => null,
      menuTextureOf: (_, _, texture) async {
        textures.add(texture);
        return null;
      },
      menuViewOf: (_, _) => const MenuView(
        width: 200,
        height: 100,
        pages: [
          MenuPage(
            pictures: [
              MenuViewPicture(texture: 'a', at: MenuRect(0, 0, 200, 100)),
            ],
            spots: [MenuSpot(MenuRect(10, 10, 40, 40), item: 'hat')],
          ),
        ],
      ),
      port: 0,
    );
    server.onCommands = (commands, _) async {
      pressed.addAll(commands.whereType<PressModKey>());
      set.addAll(commands.whereType<SetMenuItem>());
      characters.addAll(commands.whereType<SetCharacter>());
      return [
        for (final c in commands)
          CommandResult(
            cmdId: c.cmdId,
            status: refuse ? CommandStatus.rejected : CommandStatus.applied,
            message: refuse ? 'Not today.' : null,
          ),
      ];
    };
    await server.start(address: InternetAddress.loopbackIPv4);
    server.publish({
      'zzz': GameState(
        gameId: 'zzz',
        characters: BuiltinGames.byId('zzz')!.characters,
        mods: [
          ModSummary(
            id: 'm',
            gameId: 'zzz',
            name: 'Ellen Maid',
            relativePath: 'Ellen/Ellen Maid',
            enabled: true,
            rev: 1,
            keyBindings: [
              for (final k in MigotoIni.parse(_ini).keyBindings)
                k.inFile('mod.ini'),
            ],
          ),
          ModSummary(
            id: 'menu',
            gameId: 'zzz',
            name: 'Garden',
            relativePath: 'Garden',
            enabled: true,
            rev: 1,
            menu: const ModMenu(
              file: 'mod.ini',
              openKeys: ['H'],
              items: [
                MenuItem(
                  id: 'hat',
                  label: 'Straw hat',
                  kind: MenuItemKind.button,
                  values: [0, 1],
                  off: [0],
                ),
              ],
            ),
            menuState: const {'hat': 1},
          ),
        ],
      ),
    });
    final l = await server.startPairing();
    final pc = await SyncClient.pair(
      PairingLink(
        hosts: ['127.0.0.1'],
        port: server.boundPort!,
        fingerprint: l.fingerprint,
        token: l.token,
        pcId: l.pcId,
        pcName: l.pcName,
      ),
      deviceId: 'phone1',
      deviceName: 'Pixel',
    );
    client = SyncClient(pc)..start();
    await client.changes
        .firstWhere(
          (_) => client.status == LinkStatus.online && client.mirror != null,
        )
        .timeout(const Duration(seconds: 10));
    remote = RemoteControl(client, Outbox.memory('pc1'));
  });

  tearDown(() async {
    remote.dispose();
    await client.dispose();
    await server.stop();
  });

  testWidgets('the in-game menu is there to use', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          syncClientProvider.overrideWith((_) async => client),
          remoteProvider.overrideWith((_) async => remote),
        ],
        child: MaterialApp(
          home: ModPage(gameId: 'zzz', modId: 'menu', client: client),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.dragUntilVisible(
      find.text('Straw hat'),
      find.byType(ListView).first,
      const Offset(0, -100),
    );
    await tester.ensureVisible(find.text('SH'));
    await tester.pump();
    expect(find.text('Menu'), findsOneWidget);
    expect(find.text('On'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('SH'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    expect(set.single.toJson()['args'], {
      'gameId': 'zzz',
      'modId': 'menu',
      'item': 'hat',
      'value': 0.0,
    });

    // The same as the game shows it.
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('As in the game'));
      await tester.pump();
      expect(find.text('Loading…'), findsOneWidget);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await tester.pump(); // Asks for the pictures.
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    final canvas = find.byType(MenuCanvas);
    expect(canvas, findsOneWidget);
    await tester.ensureVisible(canvas);
    await tester.pump();
    set.clear();
    final area = tester.getRect(
      find.descendant(of: canvas, matching: find.byType(ClipRRect)),
    );
    expect(area.width / area.height, closeTo(2, 0.01));
    await tester.runAsync(() async {
      await tester.tapAt(area.topLeft + Offset(area.width, area.height) * 0.15);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    expect(set.single.item, 'hat');
    await tester.pump();
    // The PC has no such picture: asked once, not with every change.
    expect(textures, ['a']);
    await tester.tap(find.byTooltip('Tiles'));
    await tester.pump();
    expect(canvas, findsNothing);
  });

  testWidgets('Set character… tells the PC', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          syncClientProvider.overrideWith((_) async => client),
          remoteProvider.overrideWith((_) async => remote),
        ],
        child: MaterialApp(
          home: ModPage(gameId: 'zzz', modId: 'm', client: client),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    final search = find.widgetWithText(TextField, 'Search characters');

    Future<void> open() async {
      await tester.tap(find.text('Set character…'));
      await tester.pumpAndSettle();
      expect(find.text('Character for Ellen Maid'), findsOneWidget);
    }

    /// Taps [what] and waits for the PC's answer.
    Future<void> send(Finder what) async {
      final before = characters.length;
      await tester.runAsync(() async {
        await tester.tap(what);
        await tester.pump();
        for (var i = 0; i < 100 && characters.length == before; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
    }

    await open();
    await tester.enterText(search, 'ellen');
    await tester.pumpAndSettle();
    await send(find.text('Ellen'));
    expect(characters.single.modId, 'm');
    expect(characters.single.character, 'ellen');

    await open();
    await send(find.text('No character').last);
    expect(characters.last.character, unassignedOverride);
    await open();
    await send(find.text('Detect automatically'));
    expect(characters.last.character, isNull);
    expect(characters.last.newCharacter, isNull);

    // A new one is one command; a refusal keeps the name.
    await open();
    await tester.enterText(search, 'New One');
    await tester.pumpAndSettle();
    await tester.tap(find.text('New character…'));
    await tester.pumpAndSettle();
    refuse = true;
    await send(find.text('Save'));
    expect(find.text('Not today.'), findsOneWidget);
    refuse = false;
    await send(find.text('Save'));
    expect(find.text('Character for Ellen Maid'), findsNothing);
    expect(characters, hasLength(5));
    expect(characters.last.newCharacter, 'New One');
  });

  testWidgets('Organized merges and filters; Raw has a tile for every key', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          syncClientProvider.overrideWith((_) async => client),
          remoteProvider.overrideWith((_) async => remote),
        ],
        child: MaterialApp(
          home: ModPage(gameId: 'zzz', modId: 'm', client: client),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    // Organized: the Previous/Next pair as one row; no mouse key.
    expect(find.text('Hotkeys'), findsOneWidget);
    expect(find.text('Outfit'), findsOneWidget);
    expect(find.text('KeyPrevOutfit'), findsNothing);
    expect(find.text('Mouse'), findsNothing);

    // The name is only on the open tab.
    expect(find.text('Raw'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Raw'));
    await tester.pumpAndSettle();
    expect(find.text('Raw'), findsOneWidget);
    expect(find.text('Hotkeys'), findsNothing);
    for (final s in ['KeyPrevOutfit', 'KeyNextOutfit', 'KeyMouse']) {
      expect(find.text(s), findsOneWidget);
    }
    expect(find.text('Not a keyboard key'), findsOneWidget);

    // Previous goes to the PC as its Next key going back.
    final prev = find.ancestor(
      of: find.text('KeyPrevOutfit'),
      matching: find.byType(KeyRow),
    );
    await tester.tap(find.descendant(of: prev, matching: find.text('Press')));
    await tester.runAsync(() async {
      for (var i = 0; i < 100 && pressed.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();
    expect(pressed.map((c) => (c.section, c.reverse)), [
      ('KeyNextOutfit', true),
    ]);
  });
}
