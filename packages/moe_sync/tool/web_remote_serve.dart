// Serves the web remote with a made-up library, for trying the page
// without the desktop app (and without a real Mods folder).
//
//   dart run packages/moe_sync/tool/web_remote_serve.dart <web build> [port]
//
// <web build> is `apps/mobile/build/web` after
// `flutter build web --base-href /web/ --no-web-resources-cdn`.
// It prints the link with its key (opening it pairs the browser) and a
// 6-digit code for the bare address (press Enter for a new one), and a
// pre-paired PC as JSON for localStorage `moe.secret.pairedPc`. Mod
// switches change the made-up library only.
import 'dart:convert';
import 'dart:io';

import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/moe_sync.dart';
import 'package:path/path.dart' as p;

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: web_remote_serve.dart <web build> [port]');
    exit(64);
  }
  final port = args.length > 1 ? int.parse(args[1]) : SyncServer.defaultWebPort;
  const deviceId = 'web-check';
  final secret = randomToken(32);
  final config = DesktopSyncConfig(
    pcId: 'web-check-pc',
    identity: ServerIdentity.generate(),
    devices: [
      PairedDevice(
        id: deviceId,
        name: 'Browser (check)',
        secret: secret,
        pairedAt: DateTime.now(),
      ),
    ],
  );

  final mods = <String, ModSummary>{
    for (final (i, (who, name)) in [
      ('ellen', 'Maid Ellen'),
      ('ellen', 'Shark Hoodie'),
      ('miyabi', 'Winter Miyabi'),
      ('jane', 'Detective Jane'),
    ].indexed)
      'm$i': ModSummary(
        id: 'm$i',
        gameId: 'zzz',
        name: name,
        relativePath: 'Characters/$who/$name',
        groupPath: 'Characters/$who',
        characterId: who,
        enabled: i.isEven,
        hasPreview: i == 0, // The web build's icon stands in.
        rev: 1,
      ),
  };

  late SyncServer server;
  void publish() => server.publish({
    'zzz': GameState(gameId: 'zzz', mods: [...mods.values]),
  });

  server = SyncServer(
    config: config,
    saveConfig: (_) async {},
    pcName: 'Web check PC',
    previewPathOf: (_, modId) =>
        modId == 'm0' ? p.join(args[0], 'icons', 'Icon-512.png') : null,
    webMode: WebRemoteMode.http,
    webPort: port,
    webRoot: args[0],
    onCommands: (commands, _) async {
      final results = <CommandResult>[];
      for (final c in commands) {
        final m = c is SetModEnabled ? mods[c.modId] : null;
        if (c is SetModEnabled && m != null) {
          mods[c.modId] = ModSummary.fromJson({
            ...m.toJson(),
            'enabled': c.enabled,
            'active': c.enabled,
            'rev': m.rev + 1,
          });
          results.add(
            CommandResult(cmdId: c.cmdId, status: CommandStatus.applied),
          );
        } else {
          results.add(
            CommandResult(
              cmdId: c.cmdId,
              status: CommandStatus.rejected,
              message: 'Not in this check.',
            ),
          );
        }
      }
      publish();
      return results;
    },
  );
  await server.start();
  publish();
  if (server.webError case final error?) {
    stderr.writeln(error);
    exit(1);
  }

  final hosts = await SyncServer.lanAddresses();
  stdout
    ..writeln(
      'Link: ${(await server.webLinks()).first.replace(host: '127.0.0.1')}',
    )
    ..writeln('Also: ${(await server.webLinks()).join(', ')}')
    ..writeln('Paired PC for localStorage (moe.secret.pairedPc):')
    ..writeln(
      jsonEncode(
        PairedPc(
          pcId: config.pcId,
          pcName: 'Web check PC',
          hosts: ['127.0.0.1', ...hosts],
          port: server.boundWebPort!,
          fingerprint: config.identity.fingerprint,
          deviceId: deviceId,
          secret: secret,
        ).toJson(),
      ),
    );

  void code() => stdout.writeln('Code: ${server.showWebCode().code}');

  code();
  var devices = server.config.devices.length;
  server.changes.listen((_) {
    if (server.config.devices.length != devices) {
      devices = server.config.devices.length;
      stdout.writeln('Paired: ${server.config.devices.last.name}');
    }
  });
  stdin.listen((_) => code());
}
