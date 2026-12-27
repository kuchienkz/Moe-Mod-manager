import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_desktop/state/downloads.dart';
import 'package:moe_desktop/state/game_library.dart';
import 'package:moe_desktop/state/master_folders.dart';
import 'package:moe_desktop/state/settings.dart';
import 'package:moe_desktop/state/sources.dart';
import 'package:moe_sources/moe_sources.dart';
import 'package:path/path.dart' as p;

/// A source whose downloads are small files written on the spot. File ids
/// starting with `bad` fail.
final class _FakeSource implements ModSource {
  int downloads = 0;

  @override
  String get id => 'gamebanana';
  @override
  String get name => 'Fake';
  @override
  bool get supportsDirectDownload => true;
  @override
  List<SourceSort> get sorts => SourceSort.values;
  @override
  bool supportsGame(String gameId) => true;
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
  Future<SourceItem> item(String itemId) => throw UnimplementedError();
  @override
  void close() {}

  @override
  Future<File> download(
    SourceFile file,
    Directory into, {
    void Function(int received, int? total)? onProgress,
    CancelToken? cancel,
    String? baseName,
  }) async {
    downloads++;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (file.id.startsWith('bad')) {
      throw const SourceException('Download failed: HTTP 500.');
    }
    await into.create(recursive: true);
    final f = File(p.join(into.path, '${baseName ?? file.id}.zip'));
    await f.writeAsString('zip');
    onProgress?.call(3, 3);
    return f;
  }
}

SourceFile _file(String id) => SourceFile(
  id: id,
  name: '$id.zip',
  downloadUrl: Uri.parse('https://example.com/$id'),
  size: 3,
);

SourceItem _item(String id, List<SourceFile> files) => SourceItem(
  sourceId: 'gamebanana',
  id: id,
  name: 'Mod $id',
  pageUrl: Uri.parse('https://example.com/$id'),
  files: files,
);

Future<void> main() async {
  await loadGamesFromDisk();
  MasterFoldersController.fetchEnabled = false;
  late Directory tmp;
  late Directory app;
  late String root;
  late ProviderContainer c;
  late _FakeSource source;

  Future<void> start() async {
    File(p.join(app.path, 'settings.json')).writeAsStringSync(
      jsonEncode({
        'modsRoots': {'zzz': root},
      }),
    );
    source = _FakeSource();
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
    tmp = await Directory.systemTemp.createTemp('moe_folders_test_');
    app = Directory(p.join(tmp.path, 'app'))..createSync();
    root = p.join(tmp.path, 'Mods');
    Directory(root).createSync();
  });

  tearDown(() async {
    c.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await tmp.delete(recursive: true);
  });

  bool exists(String rel) =>
      Directory(p.joinAll([root, ...rel.split('/')])).existsSync();

  test('download queue: one at a time, ready files wait, failures '
      'can be retried, remove deletes the file', () async {
    await start();
    final q = c.read(downloadQueueProvider.notifier);
    c.listen(downloadQueueProvider, (_, _) {});
    final a = _item('1', [_file('a1'), _file('a0')]);
    final b = _item('2', [_file('bad')]);
    q.add(gameId: 'zzz', source: source, item: a, file: a.files[0]);
    q.add(gameId: 'zzz', source: source, item: a, file: a.files[1]);
    q.add(gameId: 'zzz', source: source, item: b, file: b.files[0]);
    // The same file again is not queued twice.
    q.add(gameId: 'zzz', source: source, item: a, file: a.files[0]);
    expect(c.read(downloadQueueProvider).length, 3);

    await _until(() => c.read(downloadQueueProvider).every((j) => !j.active));
    final jobs = c.read(downloadQueueProvider);
    expect(source.downloads, 3);
    expect(jobs.map((j) => j.state), [
      DownloadState.ready,
      DownloadState.ready,
      DownloadState.failed,
    ]);
    // Same item name, different folders: both files kept.
    expect(jobs[0].archive!.path, isNot(jobs[1].archive!.path));
    expect(jobs[0].archive!.existsSync(), isTrue);
    expect(jobs[1].archive!.existsSync(), isTrue);
    expect(jobs[0].link.fileId, 'a1');
    expect(jobs[2].error?.message, contains('HTTP 500'));

    q.retry(jobs[2].id);
    await _until(
      () => source.downloads == 4 && !c.read(downloadQueueProvider)[2].active,
    );
    expect(c.read(downloadQueueProvider)[2].state, DownloadState.failed);

    final file = jobs[0].archive!;
    await q.remove(jobs[0].id);
    expect(file.existsSync(), isFalse);
    expect(c.read(downloadQueueProvider).length, 2);
  });

  test('shared folders: renames follow the list, empty dropped folders go, '
      'full ones wait for the user', () async {
    for (final rel in [
      'Characters/Ellen/Ellen Maid/Ellen.ini',
      'Characters/Gone/Some Mod/mod.ini',
      // Installs mark the folders above them as folders of mods.
      'Characters/.mmm-group',
      'Characters/Ellen/.mmm-group',
      'Characters/Gone/.mmm-group',
    ]) {
      final f = File(p.joinAll([root, ...rel.split('/')]));
      await f.create(recursive: true);
      await f.writeAsString('[TextureOverrideX]\nhash = 12345678\n');
    }
    Directory(p.join(root, 'Characters', 'Empty')).createSync();
    const v1 = MasterFolders(
      gameId: 'zzz',
      folders: [
        MasterFolder('ellen', 'Characters/Ellen', characterId: 'ellen'),
        MasterFolder('gone', 'Characters/Gone'),
        MasterFolder('empty', 'Characters/Empty'),
        MasterFolder('case', 'Characters/lowcase'),
      ],
    );
    Directory(p.join(root, 'Characters', 'lowcase')).createSync();
    File(p.join(root, 'Characters', 'lowcase', 'a.txt')).writeAsStringSync('');

    await start();
    c.read(masterFoldersProvider('zzz').notifier).debugSet(v1);
    c.listen(folderSyncProvider('zzz'), (_, _) {});
    final applied = File(p.join(app.path, 'folders-zzz-applied.json'));
    await _until(() {
      if (!applied.existsSync()) return false;
      final json = jsonDecode(applied.readAsStringSync()) as Map;
      return (json['folders'] as Map).length == 4;
    });

    c
        .read(masterFoldersProvider('zzz').notifier)
        .debugSet(
          const MasterFolders(
            gameId: 'zzz',
            folders: [
              MasterFolder(
                'ellen',
                'Characters/Ellen Joe',
                characterId: 'ellen',
              ),
              MasterFolder('case', 'Characters/LowCase'),
            ],
          ),
        );
    await _until(() => c.read(folderSyncProvider('zzz')).isNotEmpty);
    expect(exists('Characters/Ellen Joe/Ellen Maid'), isTrue);
    expect(exists('Characters/Ellen'), isFalse);
    expect(
      Directory(p.join(root, 'Characters'))
          .listSync()
          .map((e) => p.basename(e.path)),
      contains('LowCase'),
    );
    expect(exists('Characters/Empty'), isFalse);
    final dropped = c.read(folderSyncProvider('zzz')).single;
    expect(dropped.path, 'Characters/Gone');
    await _until(() => c.read(folderSyncProvider('zzz')).single.mods == 1);

    // Removing goes to the trash, as one undoable op.
    expect(
      await c.read(folderSyncProvider('zzz').notifier).remove('gone'),
      isNull,
    );
    expect(exists('Characters/Gone'), isFalse);
    expect(c.read(folderSyncProvider('zzz')), isEmpty);
    expect(await c.read(gameLibraryProvider('zzz').notifier).undo(), isNull);
    expect(exists('Characters/Gone/Some Mod'), isTrue);
    // Not asked again: it is the user's folder now.
    final json = jsonDecode(applied.readAsStringSync()) as Map;
    expect((json['folders'] as Map).containsKey('gone'), isFalse);
  });
}

Future<void> _until(bool Function() ok) async {
  final end = DateTime.now().add(const Duration(seconds: 15));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) throw StateError('Timed out');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}
