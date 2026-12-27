import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_mobile/state/outbox.dart';
import 'package:moe_mobile/state/remote.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/moe_sync.dart';

ModSummary _mod(String id, {bool enabled = true}) => ModSummary(
  id: id,
  gameId: 'zzz',
  name: 'Mod $id',
  relativePath: 'Ellen/Mod $id',
  enabled: enabled,
  rev: 1,
);

void main() {
  late SyncServer server;
  late SyncClient client;
  late RemoteControl remote;
  late DesktopSyncConfig config;
  final batches = <List<SetModEnabled>>[];
  final installs = <InstallFromSource>[];

  Future<List<CommandResult>> applyAll(List<Command> commands) async {
    final switches = [...commands.whereType<SetModEnabled>()];
    if (switches.isNotEmpty) batches.add(switches);
    installs.addAll(commands.whereType<InstallFromSource>());
    return [
      for (final c in commands)
        CommandResult(cmdId: c.cmdId, status: CommandStatus.applied),
    ];
  }

  setUp(() async {
    batches.clear();
    installs.clear();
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
    server.onCommands = (commands, _) => applyAll(commands);
    await server.start(address: InternetAddress.loopbackIPv4);
    server.publish({
      'zzz': GameState(
        gameId: 'zzz',
        mods: [_mod('a'), _mod('b'), _mod('c', enabled: false)],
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

  ModSummary mirrorMod(String id) =>
      client.mirror!.games['zzz']!.mods.firstWhere((m) => m.id == id);

  test(
    'a burst of taps goes as one batch; a flip back sends nothing',
    () async {
      final a = remote.setEnabled(mirrorMod('a'), false);
      expect(remote.shownEnabled(mirrorMod('a')), isFalse, reason: 'instant');
      expect(remote.isPending(mirrorMod('a')), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final b1 = remote.setEnabled(mirrorMod('b'), false);
      final c = remote.setEnabled(mirrorMod('c'), true);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final b2 = remote.setEnabled(mirrorMod('b'), true); // Back: cancel.
      expect(remote.isPending(mirrorMod('b')), isFalse);

      expect(await Future.wait([a, b1, c, b2]), [null, null, null, null]);
      expect(batches, hasLength(1));
      expect(
        batches.single.map((x) => (x.modId, x.enabled)),
        unorderedEquals([('a', false), ('c', true)]),
      );
    },
  );

  test('taps further apart than the window are separate batches', () async {
    await remote.setEnabled(mirrorMod('a'), false);
    await Future<void>.delayed(RemoteControl.batchWindow * 1.5);
    await remote.setEnabled(mirrorMod('c'), true);
    expect(batches, hasLength(2));
  });

  test('a refused command reports and drops the pending switch', () async {
    server.onCommands = (commands, _) async => [
      for (final c in commands)
        CommandResult(
          cmdId: c.cmdId,
          status: CommandStatus.failed,
          message: 'File in use.',
          detail: const {'where': 'Rename'},
        ),
    ];
    final error = await remote.setEnabled(mirrorMod('a'), false);
    expect(error?.message, 'File in use.');
    // "Copy detail" holds the command and the PC's own report.
    final data = error!.toJson()['data']! as Map<String, Object?>;
    expect(data['status'], 'failed');
    expect((data['command']! as Map)['kind'], 'mod.setEnabled');
    expect(data['pcReport'], {'where': 'Rename'});
    expect(remote.isPending(mirrorMod('a')), isFalse);
    expect(remote.shownEnabled(mirrorMod('a')), isTrue);
  });

  test('offline changes wait in the outbox and replay on reconnect', () async {
    final port = server.boundPort!;
    await server.stop();
    await client.changes
        .firstWhere((_) => client.status != LinkStatus.online)
        .timeout(const Duration(seconds: 10));

    expect(await remote.setEnabled(mirrorMod('a'), false), isNull);
    await remote.setEnabled(mirrorMod('b'), false);
    await remote.setEnabled(mirrorMod('c'), true);
    await remote.setEnabled(mirrorMod('c'), false); // Back: dropped.
    expect(remote.outbox.items.map((i) => i.cmd.modId), ['a', 'b']);
    expect(remote.shownEnabled(mirrorMod('a')), isFalse);
    expect(remote.isQueued(mirrorMod('a')), isTrue);
    expect(remote.isQueued(mirrorMod('c')), isFalse);
    expect(batches, isEmpty);

    // Meanwhile on the PC: b was turned off there too, a is unchanged.
    server = SyncServer(
      config: config,
      saveConfig: (c) async => config = c,
      pcName: 'Test PC',
      previewPathOf: (_, _) => null,
      port: port,
    )..onCommands = (commands, _) => applyAll(commands);
    await server.start(address: InternetAddress.loopbackIPv4);
    server.publish({
      'zzz': GameState(
        gameId: 'zzz',
        mods: [_mod('a'), _mod('b', enabled: false), _mod('c', enabled: false)],
      ),
    });
    final notice = remote.notices.first.timeout(const Duration(seconds: 15));
    client.retryNow();
    expect((await notice).text, 'Waiting changes: 2 applied.');
    expect(batches.single.map((c) => c.modId), ['a'], reason: 'b was a no-op');
    expect(remote.outbox.isEmpty, isTrue);
  });

  test('installs queued offline go out, marked queued, on reconnect', () async {
    final port = server.boundPort!;
    await server.stop();
    await client.changes
        .firstWhere((_) => client.status != LinkStatus.online)
        .timeout(const Duration(seconds: 10));

    await remote.queueInstall(
      gameId: 'zzz',
      sourceId: 'gamebanana',
      itemId: '42',
      fileId: 'f1',
      title: 'Ellen Maid',
      folder: 'Characters/Ellen',
    );
    await remote.setEnabled(mirrorMod('a'), false);
    expect(remote.outbox.length, 2);

    server = SyncServer(
      config: config,
      saveConfig: (c) async => config = c,
      pcName: 'Test PC',
      previewPathOf: (_, _) => null,
      port: port,
    )..onCommands = (commands, _) => applyAll(commands);
    await server.start(address: InternetAddress.loopbackIPv4);
    server.publish({
      'zzz': GameState(
        gameId: 'zzz',
        mods: [_mod('a'), _mod('b'), _mod('c', enabled: false)],
      ),
    });
    final notice = remote.notices.first.timeout(const Duration(seconds: 15));
    client.retryNow();
    expect(
      (await notice).text,
      'Waiting changes: 1 applied, 1 install sent to the PC.',
    );
    final i = installs.single;
    expect(
      (i.itemId, i.fileId, i.folder, i.queued),
      ('42', 'f1', 'Characters/Ellen', true),
    );
    expect(remote.outbox.isEmpty, isTrue);
  });

  test('a waiting change for a mod gone from the PC is dropped', () async {
    final port = server.boundPort!;
    await server.stop();
    await client.changes
        .firstWhere((_) => client.status != LinkStatus.online)
        .timeout(const Duration(seconds: 10));
    await remote.setEnabled(mirrorMod('a'), false);

    server = SyncServer(
      config: config,
      saveConfig: (c) async => config = c,
      pcName: 'Test PC',
      previewPathOf: (_, _) => null,
      port: port,
    )..onCommands = (commands, _) => applyAll(commands);
    await server.start(address: InternetAddress.loopbackIPv4);
    server.publish({
      'zzz': GameState(gameId: 'zzz', mods: [_mod('b')]),
    });
    final notice = remote.notices.first.timeout(const Duration(seconds: 15));
    client.retryNow();
    expect((await notice).text, 'Waiting changes: 1 mod gone from the PC.');
    expect(batches, isEmpty);
    expect(remote.outbox.isEmpty, isTrue);
  });
}
