import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_desktop/state/download_history.dart';
import 'package:moe_desktop/state/downloads.dart';
import 'package:moe_desktop/state/game_library.dart';
import 'package:moe_desktop/state/master_folders.dart';
import 'package:moe_desktop/state/previews.dart';
import 'package:moe_desktop/state/remote_installs.dart';
import 'package:moe_desktop/state/settings.dart';
import 'package:moe_desktop/state/sources.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sources/moe_sources.dart';
import 'package:path/path.dart' as p;

const _ini = '''
[TextureOverrideCorinBody]
hash = 33334444
''';

/// A source whose "download" is a mod folder made on the spot (the
/// installer takes folders as well as archives).
final class _FakeSource implements ModSource {
  _FakeSource(this.tmp);

  final Directory tmp;
  int downloads = 0;
  bool risky = false;

  /// Downloads running now, and the most at once.
  int active = 0;
  int mostAtOnce = 0;
  Duration downloadTime = Duration.zero;

  /// The next download throws.
  bool failNext = false;

  @override
  String get id => 'gamebanana';
  @override
  String get name => 'Fake';
  @override
  bool get supportsDirectDownload => true;
  @override
  List<SourceSort> get sorts => SourceSort.values;
  @override
  bool supportsGame(String gameId) => gameId == 'zzz';
  @override
  Uri pageUrl(String itemId) => Uri.parse('https://example.com/$itemId');
  @override
  String? itemIdFromUrl(String url) => null;
  @override
  Future<SourcePage> browse(
    String gameId, {
    String query = '',
    SourceSort sort = SourceSort.popular,
    int page = 1,
  }) async => const SourcePage(items: [], page: 1, total: 0, hasMore: false);
  @override
  Future<Map<String, SourceRelease>> releases(List<String> itemIds) async =>
      const {};
  @override
  void close() {}

  @override
  Future<SourceItem> item(String itemId) async => SourceItem(
    sourceId: id,
    id: itemId,
    name: 'Corin Noelle',
    pageUrl: pageUrl(itemId),
    gameId: 'zzz',
    updatedAt: DateTime.utc(2026, 1, 2),
    files: [
      SourceFile(
        id: 'f2',
        name: 'new.zip',
        downloadUrl: Uri.parse('https://example.com/f2'),
        addedAt: DateTime.utc(2026, 1, 2),
      ),
    ],
  );

  @override
  Future<File> download(
    SourceFile file,
    Directory into, {
    void Function(int received, int? total)? onProgress,
    CancelToken? cancel,
    String? baseName,
  }) async {
    downloads++;
    if (failNext) {
      failNext = false;
      throw const SourceException('Server busy');
    }
    active++;
    if (active > mostAtOnce) mostAtOnce = active;
    await Future<void>.delayed(downloadTime);
    active--;
    final dir = Directory(p.join(into.path, 'pkg$downloads', 'noellecorin'));
    await dir.create(recursive: true);
    await File(p.join(dir.path, 'Corin.ini')).writeAsString(_ini);
    if (risky) await File(p.join(dir.path, 'tool.exe')).writeAsString('x');
    onProgress?.call(50, 100);
    onProgress?.call(100, 100);
    return File(dir.path);
  }
}

Future<void> main() async {
  await loadGamesFromDisk();
  MasterFoldersController.fetchEnabled = false;
  late Directory tmp;
  late String root;
  late ProviderContainer c;
  late _FakeSource source;

  Future<void> start(PhoneInstallMode mode) async {
    final app = Directory(p.join(tmp.path, 'app'))..createSync();
    File(p.join(app.path, 'settings.json')).writeAsStringSync(
      jsonEncode({
        'modsRoots': {'zzz': root},
        'phoneInstalls': mode.name,
        'reloadDelayMs': 10000,
      }),
    );
    source = _FakeSource(tmp);
    c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWith((_) async => app),
        modSourcesProvider.overrideWithValue([source]),
      ],
    );
    await c.read(settingsProvider.future);
    c.listen(gameLibraryProvider('zzz'), (_, _) {});
    await _until(() => c.read(gameLibraryProvider('zzz')).scannedAt != null);
  }

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('moe_remote_test_');
    root = p.join(tmp.path, 'Mods');
    for (final (name, hash) in [
      ('Corin Maid', '55556666'),
      ('DISABLED_Corin Bunny', '77778888'),
    ]) {
      final ini = File(p.join(root, 'Corin', name, 'Corin.ini'));
      await ini.create(recursive: true);
      await ini.writeAsString('[TextureOverrideCorinHair]\nhash = $hash\n');
    }
  });

  tearDown(() async {
    c.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await tmp.delete(recursive: true);
  });

  InstallFromSource cmd(String id) => InstallFromSource(
    cmdId: id,
    createdAt: DateTime.now(),
    gameId: 'zzz',
    sourceId: 'gamebanana',
    itemId: '534571',
    title: 'from phone',
  );

  RemoteJob job(String id) =>
      c.read(remoteInstallsProvider).firstWhere((j) => j.id == id);

  test(
    'auto: installs under the title, linked, then updates in place',
    () async {
      await start(PhoneInstallMode.auto);
      final jobs = c.read(remoteInstallsProvider.notifier);
      final r = jobs.start(cmd('c1'));
      expect(r.status, CommandStatus.applied);
      await _until(() => job('c1').state == RemoteInstallState.done);
      expect(job('c1').message, contains('Corin Noelle'));
      await _until(
        () => c
            .read(gameLibraryProvider('zzz'))
            .mods
            .any((m) => m.name == 'Corin Noelle'),
      );
      final mod = c
          .read(gameLibraryProvider('zzz'))
          .mods
          .firstWhere((m) => m.name == 'Corin Noelle');
      expect(mod.groupRelativePath, 'Corin');
      expect(mod.source?.itemId, '534571');
      expect(mod.source?.fileId, 'f2');
      // In, but off until the user applies it; the phone learns its id.
      expect(mod.enabled, isFalse);
      expect(job('c1').message, endsWith('(off).'));
      expect(job('c1').modIds, [mod.id]);
      expect(job('c1').toWire().modIds, [mod.id]);

      // Again from the same page: replaces it, same id.
      jobs.start(cmd('c2'));
      await _until(() => job('c2').state == RemoteInstallState.done);
      expect(job('c2').message, startsWith('Updated'));
      await _until(() {
        final mods = c.read(gameLibraryProvider('zzz')).mods;
        return mods.where((m) => m.name == 'Corin Noelle').length == 1;
      });
      expect(
        c
            .read(gameLibraryProvider('zzz'))
            .mods
            .firstWhere((m) => m.name == 'Corin Noelle')
            .id,
        mod.id,
      );
    },
  );

  test('queued: the file or a newer one already here skips it', () async {
    await start(PhoneInstallMode.auto);
    final jobs = c.read(remoteInstallsProvider.notifier);
    jobs.start(cmd('c1'));
    await _until(() => job('c1').state == RemoteInstallState.done);
    expect(source.downloads, 1);

    // Queued while the PC was off, for the file it has now: no download.
    jobs.start(cmd('c2').asQueued());
    await _until(() => job('c2').state == RemoteInstallState.done);
    expect(job('c2').message, 'Already installed as Corin Noelle.');
    expect(job('c2').modIds, isEmpty);
    expect(source.downloads, 1);

    // Not queued: as before, the PC looks at the files themselves.
    jobs.start(cmd('c3'));
    await _until(() => job('c3').state == RemoteInstallState.done);
    expect(source.downloads, 2);
  });

  test('queued: what the PC has decides', () {
    LibraryMod mod(String name, SourceLink? link) => LibraryMod(
      id: name,
      gameId: 'zzz',
      folderName: name,
      relativePath: name,
      absolutePath: name,
      iniFiles: const [],
      hashes: const {},
      keyBindings: const [],
      source: link,
    );
    SourceLink link(String file, int day, {String item = '9'}) => SourceLink(
      sourceId: 'gamebanana',
      itemId: item,
      fileId: file,
      updatedAt: DateTime.utc(2026, 1, day),
    );
    final have = [mod('Other', null), mod('Mine', link('f2', 5))];
    final check = RemoteInstallsController.alreadyHave;
    expect(check(have, link('f2', 5)), 'Already installed as Mine.');
    expect(check(have, link('f1', 1)), contains('newer version'));
    expect(check(have, link('f3', 9)), isNull, reason: 'an update');
    expect(check(have, link('f2', 5, item: '1')), isNull, reason: 'new');
  });

  test('the phone and the PC download one at a time, in turn', () async {
    await start(PhoneInstallMode.waitForPc);
    source.downloadTime = const Duration(milliseconds: 150);
    final item = await source.item('1');
    final queue = c.read(downloadQueueProvider.notifier);
    c.listen(downloadQueueProvider, (_, _) {});

    final first = queue.add(
      gameId: 'zzz',
      source: source,
      item: item,
      file: item.files.single,
    );
    c.read(remoteInstallsProvider.notifier).start(cmd('c1'));
    final second = queue.add(
      gameId: 'zzz',
      source: source,
      item: item,
      file: SourceFile(
        id: 'f3',
        name: 'other.zip',
        downloadUrl: Uri.parse('https://example.com/f3'),
      ),
    );
    DownloadState of(DownloadJob j) =>
        c.read(downloadQueueProvider).firstWhere((x) => x.id == j.id).state;
    await _until(
      () =>
          of(first) == DownloadState.ready &&
          of(second) == DownloadState.ready &&
          job('c1').state == RemoteInstallState.waiting,
    );
    expect(source.downloads, 3);
    expect(source.mostAtOnce, 1);
  });

  test('history: kept, saved, cleared on both lists; retry', () async {
    await start(PhoneInstallMode.auto);
    final jobs = c.read(remoteInstallsProvider.notifier);
    final history = c.read(downloadHistoryProvider.notifier);
    c.listen(downloadHistoryProvider, (_, _) {});
    await history.loaded;

    // Fails, then a retry from the list runs it again.
    source.failNext = true;
    jobs.start(cmd('c1'));
    await _until(() => job('c1').state == RemoteInstallState.failed);
    List<DownloadInfo> list() => downloadList(
      'zzz',
      queue: c.read(downloadQueueProvider),
      phone: c.read(remoteInstallsProvider),
      history: c.read(downloadHistoryProvider)['zzz'] ?? const [],
    );
    expect(list().single.status, DownloadStatus.failed);
    expect(list().single.message, 'Server busy');
    expect(history.retry('zzz', 'nope'), isFalse);
    expect(history.retry('zzz', 'c1'), isTrue);
    await _until(() => job('c1').state == RemoteInstallState.done);
    expect(list().single.status, DownloadStatus.done);
    expect(list().single.origin, DownloadOrigin.phone);
    expect(history.retry('zzz', 'c1'), isFalse, reason: 'not failed');

    // A PC download, installed: on top of the history.
    final item = await source.item('1');
    final queue = c.read(downloadQueueProvider.notifier);
    c.listen(downloadQueueProvider, (_, _) {});
    final pc = queue.add(
      gameId: 'zzz',
      source: source,
      item: item,
      file: item.files.single,
    );
    await _until(
      () => c.read(downloadQueueProvider).single.state == DownloadState.ready,
    );
    expect(list().first.status, DownloadStatus.ready);
    await queue.installed(pc.id);
    expect(c.read(downloadQueueProvider), isEmpty);
    expect(list().map((d) => (d.id, d.origin)), [
      (pc.id, DownloadOrigin.pc),
      ('c1', DownloadOrigin.phone),
    ]);

    // Saved: a new start reads it back.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final again = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWith(
          (_) async => Directory(p.join(tmp.path, 'app')),
        ),
      ],
    );
    addTearDown(again.dispose);
    again.listen(downloadHistoryProvider, (_, _) {});
    await again.read(downloadHistoryProvider.notifier).loaded;
    expect(again.read(downloadHistoryProvider)['zzz']?.map((d) => d.id), [
      pc.id,
      'c1',
    ]);

    // Clear: the history and the done phone job, for both apps.
    history.clearCompleted('zzz');
    expect(list(), isEmpty);
    expect(c.read(remoteInstallsProvider), isEmpty);
  });

  test('the download slot keeps order and survives a failure', () async {
    final slot = DownloadSlot();
    final order = <int>[];
    final failing = slot.run<void>(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      order.add(1);
      throw const SourceException('broken');
    });
    final next = slot.run(() async {
      order.add(2);
      return 'ok';
    });
    await expectLater(failing, throwsA(isA<SourceException>()));
    expect(await next, 'ok');
    expect(order, [1, 2]);
  });

  test('install if clean: risky files make it wait for the PC', () async {
    await start(PhoneInstallMode.autoIfClean);
    source.risky = true;
    c.read(remoteInstallsProvider.notifier).start(cmd('c1'));
    await _until(() => job('c1').state == RemoteInstallState.waiting);
    expect(job('c1').message, contains('run programs'));
    expect(job('c1').archive, isNotNull);
    expect(c.read(gameLibraryProvider('zzz')).mods.map((m) => m.name).toSet(), {
      'Corin Maid',
      'Corin Bunny',
    });
  });

  test('wait for me: downloads, then waits', () async {
    await start(PhoneInstallMode.waitForPc);
    c.read(remoteInstallsProvider.notifier).start(cmd('c1'));
    await _until(() => job('c1').state == RemoteInstallState.waiting);
    expect(source.downloads, 1);
    await c.read(remoteInstallsProvider.notifier).dismiss('c1');
    expect(c.read(remoteInstallsProvider), isEmpty);
  });

  test('a folder picked on the phone is used, and made', () async {
    await start(PhoneInstallMode.auto);
    final jobs = c.read(remoteInstallsProvider.notifier);
    final r = jobs.start(
      InstallFromSource(
        cmdId: 'c1',
        createdAt: DateTime.now(),
        gameId: 'zzz',
        sourceId: 'gamebanana',
        itemId: '534571',
        folder: r'Mine\New ',
      ),
    );
    expect(r.status, CommandStatus.applied);
    await _until(() => job('c1').state == RemoteInstallState.done);
    expect(job('c1').message, contains('in Mine/New'));
    await _until(
      () => c
          .read(gameLibraryProvider('zzz'))
          .mods
          .any((m) => m.groupRelativePath == 'Mine/New'),
    );
    // Its pictures are built right away (the default setting).
    await _until(() => c.read(previewsProvider('zzz')).done >= 1);
  });

  InstallFromSource withCharacter(String id, String name) => InstallFromSource(
    cmdId: id,
    createdAt: DateTime.now(),
    gameId: 'zzz',
    sourceId: 'gamebanana',
    itemId: '534571',
    folder: 'Characters/$name',
    newCharacter: name,
  );

  test('a character made on the phone is added and given the mod', () async {
    await start(PhoneInstallMode.auto);
    final jobs = c.read(remoteInstallsProvider.notifier);
    expect(
      jobs.start(withCharacter('c1', 'New One')).status,
      CommandStatus.applied,
    );
    await _until(() => job('c1').state == RemoteInstallState.done);
    LibraryMod mod() => c
        .read(gameLibraryProvider('zzz'))
        .mods
        .firstWhere((m) => m.name == 'Corin Noelle');
    // Its files say Corin; the user's word counts more.
    expect(mod().characterId, 'new_one');
    expect(mod().groupRelativePath, 'Characters/New One');
    expect(c.read(gameProvider('zzz')).characterName('new_one'), 'New One');

    // An update stays where it is and adds nobody.
    jobs.start(withCharacter('c2', 'Someone Else'));
    await _until(() => job('c2').state == RemoteInstallState.done);
    expect(mod().characterId, 'new_one');
    expect(mod().groupRelativePath, 'Characters/New One');
    expect(c.read(gameLibraryProvider('zzz')).ownCharacters.map((x) => x.id), [
      'new_one',
    ]);
  });

  test(
    'a waiting install keeps its new character; nothing is added yet',
    () async {
      await start(PhoneInstallMode.waitForPc);
      final jobs = c.read(remoteInstallsProvider.notifier);
      jobs.start(withCharacter('c1', 'New One'));
      await _until(() => job('c1').state == RemoteInstallState.waiting);
      expect(job('c1').newCharacter?.id, 'new_one');
      expect(job('c1').folder, 'Characters/New One');
      expect(c.read(gameLibraryProvider('zzz')).ownCharacters, isEmpty);
      // A name that cannot be used is refused; a known one is just used.
      expect(
        jobs.start(withCharacter('c2', 'DISABLED x')).status,
        CommandStatus.rejected,
      );
      jobs.start(withCharacter('c3', 'ellen joe'));
      expect(job('c3').folder, 'Characters/Ellen');
      await _until(() => job('c3').state == RemoteInstallState.waiting);
    },
  );

  test('a bad folder from the phone is refused at once', () async {
    await start(PhoneInstallMode.auto);
    for (final f in ['../out', 'DISABLED_x', 'a:b']) {
      final r = c
          .read(remoteInstallsProvider.notifier)
          .start(
            InstallFromSource(
              cmdId: f,
              createdAt: DateTime.now(),
              gameId: 'zzz',
              sourceId: 'gamebanana',
              itemId: '534571',
              folder: f,
            ),
          );
      expect(r.status, CommandStatus.rejected, reason: f);
    }
  });

  test('unknown game is refused at once', () async {
    await start(PhoneInstallMode.auto);
    final r = c
        .read(remoteInstallsProvider.notifier)
        .start(
          InstallFromSource(
            cmdId: 'x',
            createdAt: DateTime.now(),
            gameId: 'genshin',
            sourceId: 'gamebanana',
            itemId: '1',
          ),
        );
    expect(r.status, CommandStatus.rejected);
  });
}

Future<void> _until(bool Function() ok) async {
  final end = DateTime.now().add(const Duration(seconds: 15));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) throw StateError('Timed out');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}
