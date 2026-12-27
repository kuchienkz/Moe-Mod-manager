import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_mobile/state/outbox.dart';
import 'package:moe_mobile/state/remote.dart';
import 'package:moe_mobile/ui/just_installed_toasts.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/moe_sync.dart';

RemoteInstall _job(String id, RemoteInstallState state) => RemoteInstall(
  id: id,
  sourceId: 'gamebanana',
  itemId: id,
  title: 'Mod $id',
  state: state,
  modIds: state == RemoteInstallState.done ? ['m$id'] : const [],
);

void main() {
  late SyncServer server;
  late SyncClient client;
  late RemoteControl remote;
  late DesktopSyncConfig config;

  void publish(List<RemoteInstall> installs) => server.publish({
    'zzz': GameState(
      gameId: 'zzz',
      mods: [
        for (final id in ['ma', 'mb', 'mc'])
          ModSummary(
            id: id,
            gameId: 'zzz',
            name: id,
            relativePath: id,
            enabled: false,
            rev: 1,
          ),
      ],
      installs: installs,
    ),
  });

  setUp(() async {
    // Widget tests fake HTTP; this one talks to a real PC on loopback.
    HttpOverrides.global = null;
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
    await server.start(address: InternetAddress.loopbackIPv4);
    publish([
      for (final id in ['a', 'b', 'c'])
        _job(id, RemoteInstallState.downloading),
    ]);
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

  testWidgets('swiped away either way; the rest still go on their own', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: JustInstalledToasts(client: client, remote: remote),
        ),
      ),
    );

    // All three finish on the PC.
    await tester.runAsync(() async {
      final seen = client.changes.firstWhere(
        (_) => client.mirror!.games['zzz']!.installs.every(
          (j) => j.state == RemoteInstallState.done,
        ),
      );
      publish([
        for (final id in ['c', 'b', 'a']) _job(id, RemoteInstallState.done),
      ]);
      await seen.timeout(const Duration(seconds: 10));
    });
    await tester.pump();
    for (final id in ['a', 'b', 'c']) {
      expect(find.text('Installed Mod $id'), findsOneWidget);
    }
    expect(find.text('Apply now'), findsNWidgets(3));

    await tester.fling(
      find.text('Installed Mod a'),
      const Offset(-500, 0),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.text('Installed Mod a'), findsNothing);

    await tester.fling(
      find.text('Installed Mod b'),
      const Offset(500, 0),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.text('Installed Mod b'), findsNothing);
    expect(find.text('Installed Mod c'), findsOneWidget);

    await tester.pump(JustInstalledToasts.shownFor);
    await tester.pumpAndSettle();
    expect(find.text('Installed Mod c'), findsNothing);
  });
}
