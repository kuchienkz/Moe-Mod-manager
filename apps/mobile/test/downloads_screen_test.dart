import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_mobile/state/link.dart';
import 'package:moe_mobile/state/outbox.dart';
import 'package:moe_mobile/state/remote.dart';
import 'package:moe_mobile/ui/downloads_screen.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/moe_sync.dart';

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
      final ok = commands.every(
        (c) => c is! RetryDownload || c.downloadId == 'c1',
      );
      return [
        for (final c in commands)
          CommandResult(
            cmdId: c.cmdId,
            status: ok ? CommandStatus.applied : CommandStatus.rejected,
          ),
      ];
    };
    await server.start(address: InternetAddress.loopbackIPv4);
    server.publish({
      'zzz': GameState(
        gameId: 'zzz',
        mods: const [],
        downloads: [
          DownloadInfo(
            id: 'c2',
            origin: DownloadOrigin.phone,
            title: 'Miyabi Coat',
            sourceId: 'gamebanana',
            itemId: '2',
            status: DownloadStatus.downloading,
            at: DateTime.now(),
            progress: 40,
          ),
          DownloadInfo(
            id: 'c1',
            origin: DownloadOrigin.phone,
            title: 'Ellen Maid',
            sourceId: 'gamebanana',
            itemId: '1',
            status: DownloadStatus.failed,
            at: DateTime.now(),
            message: 'Server busy',
          ),
          DownloadInfo(
            id: 'd1',
            origin: DownloadOrigin.pc,
            title: 'Jane Swim',
            sourceId: 'gamebanana',
            itemId: '3',
            status: DownloadStatus.done,
            at: DateTime.now(),
            fileName: 'jane.zip',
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

  testWidgets('lists the PC queue and history; Retry and Clear go to the PC', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          syncClientProvider.overrideWith((_) async => client),
          remoteProvider.overrideWith((_) async => remote),
        ],
        child: MaterialApp(
          home: DownloadsScreen(
            game: BuiltinGames.byId('zzz')!,
            client: client,
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Queue'), findsOneWidget);
    expect(find.text('Miyabi Coat'), findsOneWidget);
    expect(find.textContaining('downloading 40 %'), findsOneWidget);
    expect(find.textContaining('failed: Server busy'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.textContaining('from the PC · jane.zip'), findsOneWidget);

    Future<void> waitFor(bool Function() done) async {
      await tester.runAsync(() async {
        for (var i = 0; i < 100 && !done(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.tap(find.widgetWithText(TextButton, 'Retry'));
    await waitFor(() => sent.whereType<RetryDownload>().isNotEmpty);
    expect(
      sent.whereType<RetryDownload>().map((c) => (c.gameId, c.downloadId)),
      [('zzz', 'c1')],
    );

    await tester.tap(find.widgetWithText(TextButton, 'Clear'));
    await waitFor(() => sent.whereType<ClearDownloads>().isNotEmpty);
    expect(sent.whereType<ClearDownloads>().map((c) => c.gameId), ['zzz']);
  });
}
