import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/io.dart';
import 'package:moe_mobile/platform/store.dart';
import 'package:moe_mobile/state/demo.dart';
import 'package:moe_mobile/state/link.dart';
import 'package:moe_mobile/ui/pair_screen.dart';
import 'package:moe_mobile/ui/privacy_policy.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/moe_sync.dart';
import 'package:qr_code_scanner_plus/qr_code_scanner_plus.dart';

Future<void> main() async {
  await loadGamesFromDisk();
  late SyncServer server;
  late DesktopSyncConfig config;

  setUp(() async {
    // Widget tests fake HTTP; this one talks to a real PC on loopback.
    HttpOverrides.global = null;
    AppStore.instance = MemoryStore();
    FlutterSecureStorage.setMockInitialValues({});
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
  });

  tearDown(() => server.stop());

  void copied(WidgetTester tester, String text) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': text} : null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  }

  Future<void> press(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
  }

  Future<ProviderContainer> show(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(390, 844),
    double textScale = 1,
    Future<bool> Function(Uri url)? openPage,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final c = ProviderContainer(
      overrides: [
        if (openPage != null) webPageOpenerProvider.overrideWithValue(openPage),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(home: page),
      ),
    );
    await tester.pump();
    return c;
  }

  testWidgets('a copied link is filled in, and pairs', (tester) async {
    final link = (await tester.runAsync(server.startPairing))!;
    copied(
      tester,
      PairingLink(
        hosts: ['127.0.0.1'],
        port: server.boundPort!,
        fingerprint: link.fingerprint,
        token: link.token,
        pcId: link.pcId,
        pcName: link.pcName,
      ).toString(),
    );
    final c = await show(tester, const PairScreen());
    expect(find.text('Scan code'), findsOneWidget);
    await press(tester, 'Paste a link instead');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Pixel');
    await press(tester, 'Connect');
    for (var i = 0; i < 200 && config.devices.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(config.devices.single.name, 'Pixel');
    for (var i = 0; i < 100 && c.read(pairedPcProvider).value == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(c.read(pairedPcProvider).value?.pcName, 'Test PC');
  });

  testWidgets('other copied text is left alone; a wrong link says so', (
    tester,
  ) async {
    copied(tester, 'a secret');
    await show(tester, const PairScreen());
    await press(tester, 'Paste a link instead');
    await tester.pumpAndSettle();
    expect(find.text('a secret'), findsNothing);

    await tester.enterText(find.byType(TextField).last, 'nope');
    await press(tester, 'Connect');
    await tester.pumpAndSettle();
    expect(
      find.text('That is not a Moe Mod Manager pairing code.'),
      findsOneWidget,
    );
    await press(tester, 'Scan the code instead');
    await tester.pumpAndSettle();
    expect(
      find.text('That is not a Moe Mod Manager pairing code.'),
      findsNothing,
    );
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('the browser asks for the six digits', (tester) async {
    await show(tester, const BrowserPairScreen(), size: const Size(1200, 800));
    await tester.enterText(find.byType(TextField), '12');
    await press(tester, 'Connect');
    await tester.pumpAndSettle();
    expect(find.text('Type the 6 digits shown on the PC.'), findsOneWidget);
  });

  testWidgets('fits small phones, large text and sideways', (tester) async {
    copied(tester, '');
    for (final (size, scale) in [
      (const Size(320, 568), 1.0),
      (const Size(360, 640), 2.0),
      (const Size(844, 390), 1.0),
    ]) {
      await show(tester, const PairScreen(), size: size, textScale: scale);
      expect(tester.takeException(), isNull);
      await press(tester, 'Paste a link instead');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());

      await tester.pumpWidget(
        MaterialApp(
          home: ScanFrame(problem: size.width > 400 ? 'No camera.' : null),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('scanning', () {
    late String camera;
    late List<String> calls;

    /// Opens the scan page on a pretend camera.
    Future<void> scan(
      WidgetTester tester, {
      bool hasCamera = true,
      bool allowed = true,
    }) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('moe/camera'),
        (_) async => allowed,
      );
      calls = [];
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method != 'create') return null;
        final id = (call.arguments as Map)['id'];
        camera = 'net.touchcapture.qr.flutterqrplus/qrview_$id';
        messenger.setMockMethodCallHandler(MethodChannel(camera), (call) async {
          calls.add(call.method);
          return switch (call.method) {
            'getSystemFeatures' => {
              'hasFrontCamera': false,
              'hasBackCamera': hasCamera,
              'hasFlash': false,
              'activeCamera': 0,
            },
            _ => null,
          };
        });
        return 1;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          SystemChannels.platform_views,
          null,
        ),
      );
      await show(tester, const PairScreen());
      await press(tester, 'Scan code');
      await tester.pumpAndSettle();
    }

    Future<void> fromCamera(
      WidgetTester tester,
      String method,
      Object? args,
    ) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        camera,
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    testWidgets('takes the PC code and no other', (tester) async {
      await scan(tester);
      expect(calls, contains('startScan'));
      Map<String, Object?> code(String text) => {
        'code': text,
        'type': 'QR_CODE',
        'rawBytes': null,
      };
      await fromCamera(tester, 'onRecognizeQR', code('https://example.com'));
      expect(find.text('Point at the code on your PC'), findsOneWidget);
      await fromCamera(tester, 'onRecognizeQR', code('moe://pair?p=1'));
      expect(find.text('Point at the code on your PC'), findsNothing);
      expect(
        find.text('That is not a Moe Mod Manager pairing code.'),
        findsOneWidget,
      );
    });

    testWidgets('no permission: says so and leaves the camera off', (
      tester,
    ) async {
      await scan(tester, allowed: false);
      expect(calls, isEmpty);
      expect(find.textContaining('The camera is not allowed.'), findsOneWidget);
      expect(find.byType(QRView), findsNothing);
      await press(tester, 'Back');
      await tester.pumpAndSettle();
      expect(find.text('Scan code'), findsOneWidget);
    });

    testWidgets('no camera: says so', (tester) async {
      await scan(tester, hasCamera: false);
      expect(find.textContaining('cannot scan codes'), findsOneWidget);
    });

    testWidgets('a camera that fails can be tried again', (tester) async {
      await scan(tester);
      await fromCamera(tester, 'onCameraError', 'busy');
      expect(find.textContaining('The camera did not start.'), findsOneWidget);
      calls.clear();
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(calls, contains('startScan'));
      expect(find.textContaining('The camera did not start.'), findsNothing);
      await press(tester, 'Cancel');
      await tester.pumpAndSettle();
      expect(find.text('Scan code'), findsOneWidget);
    });
  });

  testWidgets('the privacy policy opens before pairing', (tester) async {
    final opened = <Uri>[];
    await show(
      tester,
      const PairScreen(),
      openPage: (url) async {
        opened.add(url);
        return true;
      },
    );
    await press(tester, 'Privacy policy');
    await tester.pumpAndSettle();
    expect(opened, [privacyPolicyUrl]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('without a browser, the policy address is shown', (tester) async {
    await show(
      tester,
      const Scaffold(body: PairScreen()),
      openPage: (_) async => throw PlatformException(code: 'none'),
    );
    await press(tester, 'Privacy policy');
    await tester.pumpAndSettle();
    expect(find.textContaining('$privacyPolicyUrl'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('"Try without a PC" opens the demo', (tester) async {
    final c = await show(tester, const PairScreen());
    await press(tester, 'Try without a PC');
    await tester.pump();
    expect(c.read(demoModeProvider).value, isTrue);
    expect(await AppStore.instance.read('demo.json'), isNotNull);
  });
}
