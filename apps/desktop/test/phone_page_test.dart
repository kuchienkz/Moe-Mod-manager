import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_desktop/state/settings.dart';
import 'package:moe_desktop/state/sync.dart';
import 'package:moe_desktop/ui/phone_page.dart';
import 'package:moe_sync/moe_sync.dart';
import 'package:path/path.dart' as p;

void main() {
  testWidgets('web remote card: key link, code, new link', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final (tmp, server) = (await tester.runAsync(() async {
      final tmp = await Directory.systemTemp.createTemp('moe_phone_page_');
      await File(p.join(tmp.path, 'settings.json'))
          .writeAsString(jsonEncode({'webRemote': true, 'webPort': 0}));
      final server = SyncServer(
        config: DesktopSyncConfig(
          pcId: 'pc1',
          identity: ServerIdentity.generate(),
        ),
        saveConfig: (_) async {},
        pcName: 'Test PC',
        previewPathOf: (_, _) => null,
        port: 0,
        webMode: WebRemoteMode.http,
        webPort: 0,
      );
      await server.start(address: InternetAddress.loopbackIPv4);
      return (tmp, server);
    }))!;
    addTearDown(() async {
      await tester.runAsync(() async {
        await server.stop();
        await tmp.delete(recursive: true);
      });
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDataDirProvider.overrideWith((ref) async => tmp),
          syncServerProvider.overrideWith((ref) async => server),
        ],
        child: const MaterialApp(home: Scaffold(body: PhonePage())),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
    }

    await settle();
    expect(find.text('Web remote'), findsOneWidget);
    expect(find.textContaining('/web/'), findsWidgets);

    expect(
      find.textContaining('#pair=${server.config.webKey}'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.text('Show a code'));
    await tester.tap(find.text('Show a code'));
    await settle();
    expect(server.webCodeExpires, isNotNull);
    expect(find.textContaining('Enter this code'), findsOneWidget);
    await tester.tap(find.text('Hide code'));
    await settle();
    expect(server.webCodeExpires, isNull);

    final old = server.config.webKey;
    await tester.ensureVisible(find.text('New link…'));
    await tester.tap(find.text('New link…'));
    await settle();
    await tester.tap(find.widgetWithText(FilledButton, 'New link'));
    await settle();
    expect(server.config.webKey, isNot(old));
    expect(
      find.textContaining('#pair=${server.config.webKey}'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('web remote card in HTTPS mode: fingerprint, https link', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final (tmp, server) = (await tester.runAsync(() async {
      final tmp = await Directory.systemTemp.createTemp('moe_phone_page_');
      await File(p.join(tmp.path, 'settings.json')).writeAsString(
        jsonEncode({'webRemote': true, 'webHttps': true, 'webPort': 0}),
      );
      final server = SyncServer(
        config: DesktopSyncConfig(
          pcId: 'pc1',
          identity: ServerIdentity.generate(),
        ),
        saveConfig: (_) async {},
        pcName: 'Test PC',
        previewPathOf: (_, _) => null,
        port: 0,
        webMode: WebRemoteMode.https,
        webPort: 0,
      );
      await server.start(address: InternetAddress.loopbackIPv4);
      return (tmp, server);
    }))!;
    addTearDown(() async {
      await tester.runAsync(() async {
        await server.stop();
        await tmp.delete(recursive: true);
      });
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDataDirProvider.overrideWith((ref) async => tmp),
          syncServerProvider.overrideWith((ref) async => server),
        ],
        child: const MaterialApp(home: Scaffold(body: PhonePage())),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }

    final print = server.webCertFingerprint!;
    expect(
      find.textContaining(
        '${print.substring(0, 2)}:${print.substring(2, 4)}'.toUpperCase(),
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(RegExp('^https://.*:${server.boundWebPort}/web/')),
      findsWidgets,
    );
    expect(find.text('Port'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
