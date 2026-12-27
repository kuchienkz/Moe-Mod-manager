import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/moe_sync.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

ModSummary _mod(String id, {bool enabled = true, String name = 'Mod'}) =>
    ModSummary(
      id: id,
      gameId: 'zzz',
      name: '$name $id',
      relativePath: 'Ellen/$name $id',
      enabled: enabled,
      rev: 1,
      characterId: 'ellen',
      groupPath: 'Ellen',
      hasPreview: id == 'a',
    );

const _view = MenuView(
  width: 100,
  height: 50,
  pages: [
    MenuPage(
      pictures: [
        MenuViewPicture(
          texture: 'resource.1',
          at: MenuRect(0, 0, 100, 50),
          opacity: 0.2,
        ),
      ],
      spots: [MenuSpot(MenuRect(5, 5, 20, 20), item: 'hat')],
    ),
  ],
);

/// Waits until [test] holds, re-checking on every client change.
Future<void> until(SyncClient c, bool Function() test) async {
  if (test()) return;
  await c.changes
      .firstWhere((_) => test())
      .timeout(const Duration(seconds: 10));
}

void main() {
  late Directory tmp;
  late SyncServer server;
  late DesktopSyncConfig saved;
  late String previewFile;
  final clients = <SyncClient>[];

  setUpAll(() {
    // One identity for all tests: generating is the slow part.
    _identity = ServerIdentity.generate();
  });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('moe_sync_test_');
    previewFile = p.join(tmp.path, 'preview.png');
    await File(previewFile).writeAsBytes([1, 2, 3, 4]);
    saved = DesktopSyncConfig(pcId: 'pc1', identity: _identity);
    server = SyncServer(
      config: saved,
      saveConfig: (c) async => saved = c,
      pcName: 'Test PC',
      previewPathOf: (g, m) => g == 'zzz' && m == 'a' ? previewFile : null,
      lookPathOf: (g, m, section, i) =>
          m == 'a' && section == 'Key Swap#1' && i == -1 ? previewFile : null,
      menuPathOf: (g, m, item) =>
          m == 'a' && item == 'action:1' ? previewFile : null,
      menuViewOf: (g, m) => m == 'a' ? _view : null,
      menuTextureOf: (g, m, texture) async =>
          m == 'a' && texture == 'resource.1' ? previewFile : null,
      port: 0,
    );
    await server.start(address: InternetAddress.loopbackIPv4);
    server.publish({
      'zzz': GameState(
        gameId: 'zzz',
        mods: [_mod('a'), _mod('b', enabled: false)],
        conflicts: const [('a', 'b')],
      ),
    });
  });

  tearDown(() async {
    for (final c in clients) {
      await c.dispose();
    }
    clients.clear();
    await server.stop();
    await tmp.delete(recursive: true);
  });

  Future<PairingLink> link() async {
    final l = await server.startPairing();
    // Tests talk over loopback; the real link lists LAN addresses.
    return PairingLink(
      hosts: ['127.0.0.1'],
      port: server.boundPort!,
      fingerprint: l.fingerprint,
      token: l.token,
      pcId: l.pcId,
      pcName: l.pcName,
    );
  }

  SyncClient client(PairedPc pc) {
    final c = SyncClient(pc);
    clients.add(c);
    return c;
  }

  test('pairing link round-trips', () async {
    final l = await server.startPairing();
    final back = PairingLink.tryParse(l.toString())!;
    expect(back.token, l.token);
    expect(back.fingerprint, _identity.fingerprint);
    expect(back.port, server.boundPort);
    expect(back.pcName, 'Test PC');
    expect(PairingLink.tryParse('https://example.com'), isNull);
  });

  test('pairs once, connects, mirrors snapshot and patches', () async {
    final l = await link();
    final pc = await SyncClient.pair(
      l,
      deviceId: 'phone1',
      deviceName: 'Pixel',
    );
    expect(pc.pcName, 'Test PC');
    expect(saved.devices.single.name, 'Pixel');
    expect(server.pairingExpires, isNull, reason: 'single use');

    // The same token again is refused.
    await expectLater(
      SyncClient.pair(l, deviceId: 'phone2', deviceName: 'Other'),
      throwsA(isA<SyncException>()),
    );

    final c = client(pc)..start();
    await until(c, () => c.mirror != null && c.status == LinkStatus.online);
    expect(server.sessions.single.device.id, 'phone1');
    final zzz = c.mirror!.games['zzz']!;
    expect(zzz.mods.map((m) => m.id), ['a', 'b']);
    expect(zzz.conflicts, [('a', 'b')]);

    // A change on the desktop arrives as a patch.
    server.publish({
      'zzz': GameState(
        gameId: 'zzz',
        mods: [_mod('a', enabled: false), _mod('c')],
      ),
    });
    await until(c, () => c.mirror!.rev == server.rev);
    final now = c.mirror!.games['zzz']!;
    expect(now.mods.map((m) => (m.id, m.enabled)), [('a', false), ('c', true)]);
    expect(now.conflicts, isEmpty);

    // Previews need the session; ETag gives 304 on repeat.
    expect(await c.preview('zzz', 'a'), [1, 2, 3, 4]);
    expect(await c.preview('zzz', 'a'), [1, 2, 3, 4]);
    expect(await c.preview('zzz', 'b'), isNull);
    expect(await c.menuPicture('zzz', 'a', 'action:1'), [1, 2, 3, 4]);
    expect(await c.menuPicture('zzz', 'a', 'hat'), isNull);
    final view = await c.menuView('zzz', 'a');
    expect(view!.toJson(), _view.toJson());
    expect(await c.menuView('zzz', 'b'), isNull);
    expect(await c.menuTexture('zzz', 'a', 'resource.1'), [1, 2, 3, 4]);
    expect(await c.menuTexture('zzz', 'a', '../secret'), isNull);
    expect(await c.look('zzz', 'a', 'Key Swap#1', -1), [1, 2, 3, 4]);
    expect(await c.look('zzz', 'a', 'Key Swap#1', 0), isNull);
  });

  test('previews are refused without a session', () async {
    final http = pinnedClient(_identity.fingerprint);
    addTearDown(http.close);
    final req = await http.getUrl(
      Uri.parse('https://127.0.0.1:${server.boundPort}/v1/preview/zzz/a'),
    );
    req.headers.set('Authorization', 'Bearer nope');
    final res = await req.close();
    await res.drain<void>();
    expect(res.statusCode, HttpStatus.unauthorized);
  });

  test('a wrong certificate is refused (pinning)', () async {
    final l = await link();
    final fake = PairingLink(
      hosts: l.hosts,
      port: l.port,
      fingerprint: 'ab' * 32,
      token: l.token,
      pcId: l.pcId,
      pcName: l.pcName,
    );
    await expectLater(
      SyncClient.pair(fake, deviceId: 'x', deviceName: 'x'),
      throwsA(isA<SyncException>()),
    );
    expect(saved.devices, isEmpty);
  });

  test('a wrong secret is unpaired; revoke drops the phone', () async {
    final pc = await SyncClient.pair(
      await link(),
      deviceId: 'phone1',
      deviceName: 'Pixel',
    );
    final bad = client(PairedPc.fromJson({...pc.toJson(), 'secret': 'not it'}))
      ..start();
    await until(bad, () => bad.status == LinkStatus.unpaired);
    expect(server.sessions, isEmpty);

    final good = client(pc)..start();
    await until(good, () => good.status == LinkStatus.online);
    await server.revoke('phone1');
    expect(saved.devices, isEmpty);
    await until(good, () => good.status == LinkStatus.unpaired);
  });

  test('a PC with a new address is found by discovery and saved', () async {
    final paired = await SyncClient.pair(
      await link(),
      deviceId: 'phone1',
      deviceName: 'Pixel',
    );
    // As if the PC's IP changed since pairing.
    final moved = PairedPc.fromJson({
      ...paired.toJson(),
      'hosts': ['old-address.invalid'],
    });
    final asked = <String>[];
    PairedPc? saved;
    final c = SyncClient(
      moved,
      onPcChanged: (pc) => saved = pc,
      findPc: (pcId) async {
        asked.add(pcId);
        return ['127.0.0.1'];
      },
    );
    clients.add(c);
    c.start();
    await until(c, () => c.status == LinkStatus.online);
    expect(asked, ['pc1']);
    expect(c.host, '127.0.0.1');
    expect(saved?.hosts, ['127.0.0.1', 'old-address.invalid']);
  });

  test('reconnects after the server restarts, keeps the mirror', () async {
    final pc = await SyncClient.pair(
      await link(),
      deviceId: 'phone1',
      deviceName: 'Pixel',
    );
    final c = client(pc)..start();
    await until(c, () => c.status == LinkStatus.online && c.mirror != null);
    final port = server.boundPort!;
    await server.stop();
    await until(c, () => c.status != LinkStatus.online);
    expect(c.mirror, isNotNull, reason: 'offline view keeps working');

    server = SyncServer(
      config: saved,
      saveConfig: (cfg) async => saved = cfg,
      pcName: 'Test PC',
      previewPathOf: (_, _) => null,
      port: port,
    );
    await server.start(address: InternetAddress.loopbackIPv4);
    server.publish({
      'zzz': GameState(gameId: 'zzz', mods: [_mod('z')]),
    });
    c.retryNow();
    await until(
      c,
      () =>
          c.status == LinkStatus.online &&
          c.mirror!.games['zzz']!.mods.single.id == 'z',
    );
  });

  SetModEnabled setMod(String cmdId, String modId, bool enabled) =>
      SetModEnabled(
        cmdId: cmdId,
        createdAt: DateTime.now(),
        gameId: 'zzz',
        modId: modId,
        enabled: enabled,
      );

  test('commands run on the PC; repeats are answered duplicate', () async {
    final got = <List<String>>[];
    server.onCommands = (commands, session) async {
      expect(session.device.id, 'phone1');
      got.add([for (final c in commands) c.cmdId]);
      return [
        for (final c in commands)
          switch (c) {
            SetModEnabled(modId: 'gone') => CommandResult(
              cmdId: c.cmdId,
              status: CommandStatus.rejected,
              message: 'No such mod.',
            ),
            SetModEnabled(modId: 'locked') => CommandResult(
              cmdId: c.cmdId,
              status: CommandStatus.failed,
              message: 'File in use.',
            ),
            _ => CommandResult(cmdId: c.cmdId, status: CommandStatus.applied),
          },
      ];
    };
    final pc = await SyncClient.pair(
      await link(),
      deviceId: 'phone1',
      deviceName: 'Pixel',
    );
    final c = client(pc);
    await expectLater(
      c.send([setMod('x0', 'a', true)]),
      throwsA(isA<SyncException>()),
      reason: 'offline',
    );
    c.start();
    await until(c, () => c.status == LinkStatus.online);

    final first = await c.send([
      setMod('c1', 'a', false),
      setMod('c2', 'gone', true),
      setMod('c3', 'locked', true),
      setMod('c1', 'a', false), // Same id twice in one batch.
    ]);
    expect(first.map((r) => (r.cmdId, r.status)), [
      ('c1', CommandStatus.applied),
      ('c2', CommandStatus.rejected),
      ('c3', CommandStatus.failed),
      ('c1', CommandStatus.duplicate),
    ]);
    expect(first[1].message, 'No such mod.');
    expect(got, [
      ['c1', 'c2', 'c3'],
    ]);

    // Resent after a lost answer: c1 is not run again; failed c3 is.
    final again = await c.send([
      setMod('c1', 'a', false),
      setMod('c3', 'locked', true),
    ]);
    expect(again.map((r) => r.status), [
      CommandStatus.duplicate,
      CommandStatus.failed,
    ]);
    expect(got.last, ['c3']);
  });

  test('commands are rejected without a handler or when unknown', () async {
    final pc = await SyncClient.pair(
      await link(),
      deviceId: 'phone1',
      deviceName: 'Pixel',
    );
    final c = client(pc)..start();
    await until(c, () => c.status == LinkStatus.online);
    final results = await c.send([setMod('n1', 'a', true)]);
    expect(results.single.status, CommandStatus.rejected);

    server.onCommands = (commands, _) async => throw StateError('boom');
    final broken = await server.runCommands([
      {
        'cmdId': 'u1',
        'kind': 'future.thing',
        'createdAt': '2026-01-01',
        'args': {},
      },
      {'kind': 'no id'},
      setMod('b1', 'a', true).toJson(),
    ], server.sessions.single);
    expect(broken.map((r) => r.status), [
      CommandStatus.rejected,
      CommandStatus.rejected,
      CommandStatus.failed,
    ]);
  });

  test('raw socket without hello is closed', () async {
    final ws = await WebSocket.connect(
      'wss://127.0.0.1:${server.boundPort}/v1/ws',
      customClient: pinnedClient(_identity.fingerprint),
    );
    final got = <String>[];
    await ws
        .listen((m) => got.add(m as String))
        .asFuture<void>()
        .timeout(
          const Duration(seconds: 15),
        ); // No hello: the server gives up after its timeout.
    expect((jsonDecode(got.first) as Map)['t'], MessageType.challenge);
    expect(ws.closeCode, 4408);
  }, timeout: const Timeout(Duration(seconds: 20)));
}

late ServerIdentity _identity;
