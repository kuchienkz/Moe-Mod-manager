import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_mobile/platform/store.dart';
import 'package:moe_mobile/state/link.dart';
import 'package:moe_mobile/state/outbox.dart';
import 'package:moe_mobile/state/remote.dart';
import 'package:moe_mobile/state/sources.dart';
import 'package:moe_mobile/ui/phone_shell.dart';
import 'package:moe_mobile/ui/privacy_policy.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/moe_sync.dart';
import 'package:moe_ui/moe_ui.dart';

ModSummary _mod(String id, String name, {String? character, bool on = true}) =>
    ModSummary(
      id: id,
      gameId: 'zzz',
      name: name,
      relativePath: name,
      characterId: character,
      enabled: on,
      rev: 1,
    );

Future<void> main() async {
  await loadGamesFromDisk();
  late SyncServer server;
  late SyncClient client;
  late RemoteControl remote;
  late DesktopSyncConfig config;
  final sent = <Command>[];

  setUp(() async {
    // Widget tests fake HTTP; this one talks to a real PC on loopback.
    HttpOverrides.global = null;
    AppStore.instance = MemoryStore();
    sent.clear();
    config = DesktopSyncConfig(
      pcId: 'pc1',
      identity: ServerIdentity.generate(),
    );
    server = SyncServer(
      config: config,
      saveConfig: (c) async => config = c,
      pcName: 'Test PC',
      previewPathOf: (_, _) => null,
      port: 0,
    );
    server.onCommands = (commands, _) async {
      sent.addAll(commands);
      return [
        for (final c in commands)
          CommandResult(cmdId: c.cmdId, status: CommandStatus.applied),
      ];
    };
    await server.start(address: InternetAddress.loopbackIPv4);
    server.publish({
      'zzz': GameState(
        gameId: 'zzz',
        mods: [
          _mod('a', 'Shark Maid', character: 'ellen'),
          _mod('b', 'Swim Set', character: 'ellen'),
          _mod('c', 'Old Coat', character: 'miyabi', on: false),
        ],
        conflicts: const [('a', 'b')],
        downloads: [
          DownloadInfo(
            id: 'w',
            origin: DownloadOrigin.phone,
            title: 'Beach Dress',
            sourceId: 'gamebanana',
            itemId: '9',
            status: DownloadStatus.waiting,
            at: DateTime.now(),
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

  final opened = <Uri>[];

  Future<void> open(WidgetTester tester, Size size) async {
    opened.clear();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          syncClientProvider.overrideWith((_) async => client),
          remoteProvider.overrideWith((_) async => remote),
          webPageOpenerProvider.overrideWithValue((url) async {
            opened.add(url);
            return true;
          }),
        ],
        child: MaterialApp(home: PhoneShell(client: client)),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  Future<void> untilSent(WidgetTester tester, int n) async {
    // Sending runs on the real clock, the wait before it on the test's.
    for (var i = 0; i < 100 && sent.length < n; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(sent, hasLength(n));
  }

  Finder card(String name) =>
      find.byWidgetPredicate((w) => w is ModCard && w.name == name);

  testWidgets('opens on all characters; one can be picked', (tester) async {
    await open(tester, const Size(390, 1200));
    expect(tester.getCenter(find.text('Downloads')).dy, greaterThan(1100));
    for (final n in ['Shark Maid', 'Swim Set', 'Old Coat']) {
      expect(card(n), findsOneWidget);
    }
    final miyabi = BuiltinGames.byId('zzz')!.characterName('miyabi');
    await tester.tap(
      find.descendant(of: find.byType(GroupStrip), matching: find.text(miyabi)),
    );
    await tester.pumpAndSettle();
    expect(card('Old Coat'), findsOneWidget);
    expect(card('Shark Maid'), findsNothing);

    // A search looks at every character again.
    await tester.enterText(find.byType(TextField), 'shark');
    await tester.pumpAndSettle();
    expect(card('Shark Maid'), findsOneWidget);
    expect(card('Old Coat'), findsNothing);
  });

  testWidgets('needs attention: answers go to the PC', (tester) async {
    await open(tester, const Size(390, 1200));
    await tester.tap(find.text('2 need attention'));
    await tester.pumpAndSettle();
    expect(find.text('Conflict'), findsOneWidget);
    expect(find.text('Waiting to install'), findsOneWidget);

    await tester.tap(find.text('Allow both'));
    await untilSent(tester, 1);
    final keep = sent[0] as KeepMods;
    expect(keep.modIds, ['a', 'b']);
    expect(keep.duplicates, isFalse);

    await tester.tap(find.text('Discard'));
    await untilSent(tester, 2);
    expect((sent[1] as DiscardInstall).downloadId, 'w');

    await tester.tap(find.text('Keep Shark Maid'));
    await untilSent(tester, 3);
    final off = sent[2] as SetModEnabled;
    expect((off.modId, off.enabled), ('b', false));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('More opens the privacy policy', (tester) async {
    await open(tester, const Size(390, 1600));
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Privacy policy'));
    await tester.pumpAndSettle();
    expect(opened, [privacyPolicyUrl]);
  });

  testWidgets('version taps offer the setting without a word', (tester) async {
    await open(tester, const Size(390, 1600));
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    for (var i = 1; i <= matureUnlockTaps; i++) {
      expect(find.text('Hide setting'), findsNothing);
      await tester.tap(find.text('Version'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    }
    expect(find.text('Hide setting'), findsOneWidget);
  });

  testWidgets('a wide screen has the bar at the left', (tester) async {
    await open(tester, const Size(1180, 820));
    expect(find.byType(NavButton), findsNWidgets(4));
    expect(tester.getCenter(find.text('Downloads')).dx, lessThan(140));
  });
}
