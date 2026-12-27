import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_mobile/state/outbox.dart';
import 'package:moe_mobile/state/remote.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/moe_sync.dart';

/// "Send to PC" against a real SyncServer: the command arrives whole, the
/// answer comes at once, and the PC's progress reaches the mirror.
void main() {
  late SyncServer server;
  late SyncClient client;
  late RemoteControl remote;
  late DesktopSyncConfig config;
  final got = <InstallFromSource>[];

  GameState state([List<RemoteInstall> installs = const []]) => GameState(
    gameId: 'zzz',
    mods: [
      ModSummary(
        id: 'a',
        gameId: 'zzz',
        name: 'Corin Noelle',
        relativePath: 'Corin/Corin Noelle',
        enabled: true,
        rev: 1,
        source: const SourceLink(sourceId: 'gamebanana', itemId: '534571'),
        hasUpdate: true,
      ),
    ],
    installs: installs,
  );

  setUp(() async {
    got.clear();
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
    server.onCommands = (commands, _) async => [
      for (final c in commands)
        if (c is InstallFromSource)
          (() {
            got.add(c);
            return CommandResult(
              cmdId: c.cmdId,
              status: CommandStatus.applied,
              message: 'Sent.',
            );
          })()
        else
          CommandResult(cmdId: c.cmdId, status: CommandStatus.rejected),
    ];
    await server.start(address: InternetAddress.loopbackIPv4);
    server.publish({'zzz': state()});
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

  test('send to PC, then progress in the mirror', () async {
    final mod = client.mirror!.games['zzz']!.mods.single;
    expect(mod.source?.itemId, '534571');
    expect(mod.hasUpdate, isTrue);

    final error = await remote.sendInstall(
      gameId: 'zzz',
      sourceId: 'gamebanana',
      itemId: '534571',
      fileId: '1339957',
      title: 'Corin Noelle',
    );
    expect(error, isNull);
    expect(got.single.itemId, '534571');
    expect(got.single.fileId, '1339957');

    server.publish({
      'zzz': state([
        RemoteInstall(
          id: got.single.cmdId,
          sourceId: 'gamebanana',
          itemId: '534571',
          title: 'Corin Noelle',
          state: RemoteInstallState.downloading,
          progress: 35,
        ),
      ]),
    });
    await client.changes
        .firstWhere((_) => client.mirror!.games['zzz']!.installs.isNotEmpty)
        .timeout(const Duration(seconds: 5));
    final job = client.mirror!.games['zzz']!.installs.single;
    expect(job.state, RemoteInstallState.downloading);
    expect(job.progress, 35);
  });

  test('offline: says so, sends nothing', () async {
    await server.stop();
    await client.changes
        .firstWhere((_) => client.status != LinkStatus.online)
        .timeout(const Duration(seconds: 10));
    final error = await remote.sendInstall(
      gameId: 'zzz',
      sourceId: 'gamebanana',
      itemId: '1',
    );
    expect(error?.message, contains('offline'));
    expect(got, isEmpty);
  });
}
