// End-to-end check of live commands against a running desktop app.
//
//   dart run packages/moe_sync/tool/remote_check.dart <link file> [modId]
//
// The link file holds the pairing link ("Copy link" on the Phone page);
// a file because `dart.bat` breaks arguments with `&` in them.
// Pairs as a test device ("Check script"), turns one ZZZ mod off and on
// again, resends a command to see `duplicate`, and asks for a reload.
// Only touches the `zzz` game: point the desktop's ZZZ Mods folder at a
// test copy first. Remove the "Check script" device on the Phone page after.
import 'dart:async';
import 'dart:io';

import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/moe_sync.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: remote_check.dart <link file> [modId]');
    exit(64);
  }
  final link = PairingLink.tryParse(
    (await File(args[0]).readAsString()).trim(),
  );
  if (link == null) {
    stderr.writeln('Not a pairing link.');
    exit(64);
  }
  final pc = await SyncClient.pair(
    link,
    deviceId: 'check-${randomToken(6)}',
    deviceName: 'Check script',
  );
  print('paired with ${pc.pcName} via ${pc.hosts.first}');
  final client = SyncClient(pc)..start();

  Future<void> until(bool Function() test) async {
    if (test()) return;
    await client.changes
        .firstWhere((_) => test())
        .timeout(const Duration(seconds: 15));
  }

  try {
    await until(
      () => client.status == LinkStatus.online && client.mirror != null,
    );
    final zzz = client.mirror!.games['zzz'];
    if (zzz == null || zzz.mods.isEmpty) {
      stderr.writeln('No ZZZ mods on the PC.');
      exit(1);
    }
    final mod = args.length > 1
        ? zzz.mods.firstWhere((m) => m.id == args[1])
        : zzz.mods.firstWhere((m) => m.active);
    print('mod: ${mod.name} (${mod.id}) enabled=${mod.enabled}');

    bool mirrorEnabled() => client.mirror!.games['zzz']!.mods
        .firstWhere((m) => m.id == mod.id)
        .enabled;

    SetModEnabled set(bool on) => SetModEnabled(
      cmdId: randomToken(12),
      createdAt: DateTime.now(),
      baseRev: client.mirror!.rev,
      gameId: 'zzz',
      modId: mod.id,
      enabled: on,
    );

    final watch = Stopwatch()..start();
    final off = set(!mod.enabled);
    final r1 = (await client.send([off])).single;
    print(
      'flip: ${r1.status.name} ${r1.message ?? ''} '
      '(${watch.elapsedMilliseconds} ms)',
    );
    await until(() => mirrorEnabled() == !mod.enabled);
    print('mirror shows it after ${watch.elapsedMilliseconds} ms');

    final r2 = (await client.send([off])).single;
    print('same cmdId again: ${r2.status.name}');

    final back = (await client.send([set(mod.enabled)])).single;
    print('flip back: ${back.status.name} ${back.message ?? ''}');
    await until(() => mirrorEnabled() == mod.enabled);
    print('mirror back to enabled=${mod.enabled}');

    final gone = (await client.send([
      SetModEnabled(
        cmdId: randomToken(12),
        createdAt: DateTime.now(),
        gameId: 'zzz',
        modId: 'no-such-mod',
        enabled: true,
      ),
    ])).single;
    print('unknown mod: ${gone.status.name} ${gone.message ?? ''}');

    final reload = (await client.send([
      ReloadMods(
        cmdId: randomToken(12),
        createdAt: DateTime.now(),
        gameId: 'zzz',
      ),
    ])).single;
    print('reload: ${reload.status.name} ${reload.message ?? ''}');
  } finally {
    await client.dispose();
  }
}
