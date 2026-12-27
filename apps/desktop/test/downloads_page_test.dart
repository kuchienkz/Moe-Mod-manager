import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_desktop/state/download_history.dart';
import 'package:moe_desktop/state/remote_installs.dart';
import 'package:moe_desktop/state/settings.dart';
import 'package:moe_desktop/ui/downloads_page.dart';
import 'package:moe_protocol/moe_protocol.dart';

/// Phone installs: one failed; records retries and clears.
class _Phone extends RemoteInstallsController {
  final retried = <String>[];
  final cleared = <String>[];

  @override
  List<RemoteJob> build() => [
    RemoteJob(
      id: 'c1',
      gameId: 'zzz',
      link: const SourceLink(sourceId: 'gamebanana', itemId: '42'),
      title: 'Ellen Maid',
      state: RemoteInstallState.failed,
      at: DateTime.now(),
      message: 'Server busy',
    ),
  ];

  @override
  bool retry(String id, {required String gameId}) {
    retried.add(id);
    return true;
  }

  @override
  void clearDone(String gameId) => cleared.add(gameId);
}

DownloadInfo _done(String id, String title, DownloadOrigin origin) =>
    DownloadInfo(
      id: id,
      origin: origin,
      title: title,
      sourceId: 'gamebanana',
      itemId: id,
      status: DownloadStatus.done,
      at: DateTime.now(),
      message: 'Installed as $title.',
    );

Future<void> main() async {
  await loadGamesFromDisk();
  final zzz = BuiltinGames.byId('zzz')!;

  testWidgets('queue with Retry; completed with Clear', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final tmp = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('moe_downloads_page_'),
    ))!;
    addTearDown(() => tester.runAsync(() => tmp.delete(recursive: true)));
    final phone = _Phone();
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWith((_) async => tmp),
        remoteInstallsProvider.overrideWith(() => phone),
      ],
    );
    addTearDown(c.dispose);
    // File work needs the real clock: load and seed outside fake time.
    await tester.runAsync(() async {
      c.listen(downloadHistoryProvider, (_, _) {});
      final history = c.read(downloadHistoryProvider.notifier);
      await history.loaded;
      history.add('zzz', _done('d1', 'Corin Noelle', DownloadOrigin.pc));
      history.add('zzz', _done('c0', 'Jane Bunny', DownloadOrigin.phone));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(home: DownloadsPage(game: zzz)),
      ),
    );
    await tester.pump();

    // Queue: the failed phone install, with its reason and Retry.
    expect(find.text('Ellen Maid'), findsOneWidget);
    expect(find.textContaining('Server busy'), findsWidgets);
    await tester.tap(find.text('Retry'));
    expect(phone.retried, ['c1']);

    // Completed: newest first, then Clear empties it for both apps.
    expect(find.text('Jane Bunny'), findsOneWidget);
    expect(find.text('Corin Noelle'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Jane Bunny')).dy,
      lessThan(tester.getTopLeft(find.text('Corin Noelle')).dy),
    );
    await tester.tap(find.text('Clear'));
    await tester.pump();
    expect(find.text('Corin Noelle'), findsNothing);
    expect(find.text('No completed downloads.'), findsOneWidget);
    expect(phone.cleared, ['zzz']);
    expect(c.read(downloadHistoryProvider)['zzz'], isEmpty);
    // Let the save finish before the folder goes: its file work runs on the
    // real clock, the steps between on the test's.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  });
}
