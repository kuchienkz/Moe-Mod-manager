import 'dart:io';

import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const _ini = '''
[TextureOverrideCorinBody]
hash = 33334444
''';

Future<void> main() async {
  await loadGamesFromDisk();
  late Directory tmp;
  late String root;
  late String downloads;
  late Installer installer;
  final game = BuiltinGames.byId('zzz')!;
  const link = SourceLink(sourceId: 'gamebanana', itemId: '42');

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('moe_unattended_test_');
    root = p.join(tmp.path, 'Mods');
    downloads = p.join(tmp.path, 'dl');
    await Directory(root).create();
    final ops = await ModOps.open(
      File(p.join(tmp.path, 'j.jsonl')),
      rootOf: (_) => root,
    );
    installer = Installer(modsRoot: root, game: game, ops: ops);
  });

  tearDown(() => tmp.delete(recursive: true));

  Future<void> file(String base, String rel, [String text = '']) async {
    final f = File(p.joinAll([base, ...rel.split('/')]));
    await f.parent.create(recursive: true);
    await f.writeAsString(text);
  }

  Future<List<LibraryMod>> library() async => ModClassifier(game).classify(
    (await const ModScanner().scan(gameId: 'zzz', modsRoot: root)).mods,
  );

  Future<InstallPlan> plan(String folder, {SourceLink? from}) async => installer
      .prepare(p.join(downloads, folder), library: await library(), from: from);

  test('a new mod goes in under its title, off, linked', () async {
    await file(downloads, 'pack/Corin.ini', _ini);
    final d = decideRemoteInstall(
      plan: await plan('pack'),
      title: 'Corin: Maid?',
      link: link,
      library: await library(),
      careful: true,
    );
    final choice = (d as RemoteGo).choice;
    expect(choice.name, 'Corin_ Maid_');
    expect(choice.replace, isFalse);
    // Turning it on is the user's call: it may clash with the mod now on.
    expect(choice.enabled, isFalse);
    expect(choice.source, link);
  });

  test('a taken name gets a number; careful mode waits instead', () async {
    await file(root, 'Corin Maid/Corin.ini', 'other');
    await file(downloads, 'pack/Corin.ini', _ini);
    RemoteDecision decide(InstallPlan pl, List<LibraryMod> lib, bool c) =>
        decideRemoteInstall(
          plan: pl,
          title: 'Corin Maid',
          link: link,
          library: lib,
          careful: c,
        );
    final lib = await library();
    final pl = await plan('pack');
    expect((decide(pl, lib, false) as RemoteGo).choice.name, 'Corin Maid (2)');
    expect(decide(pl, lib, true), isA<RemoteWait>());
  });

  test('replaces only a mod from the same page, keeping its state', () async {
    await file(root, 'DISABLED_Old Name/Corin.ini', 'v1');
    var lib = await library();
    await writeSourceLink(lib.single.absolutePath, link);
    lib = await library();
    await file(downloads, 'New Name/Corin.ini', _ini);
    final d = decideRemoteInstall(
      plan: await plan('New Name', from: link),
      title: 'Corin Noelle',
      link: link,
      library: lib,
      careful: true,
    );
    final choice = (d as RemoteGo).choice;
    expect(choice.replace, isTrue);
    expect(choice.enabled, isFalse);
  });

  test('a guessed version is never replaced; careful waits', () async {
    await file(root, 'Corin Maid v1/Corin.ini', 'v1');
    await file(downloads, 'Corin Maid v2/Corin.ini', _ini);
    final lib = await library();
    final pl = await plan('Corin Maid v2');
    expect(pl.replaces, isNotNull);
    final go = decideRemoteInstall(
      plan: pl,
      title: 'Corin Maid',
      link: link,
      library: lib,
      careful: false,
    );
    expect((go as RemoteGo).choice.replace, isFalse);
    expect(
      decideRemoteInstall(
        plan: pl,
        title: 'Corin Maid',
        link: link,
        library: lib,
        careful: true,
      ),
      isA<RemoteWait>(),
    );
  });

  test('risky files: left out, or wait when careful', () async {
    await file(downloads, 'pack/Corin.ini', _ini);
    await file(downloads, 'pack/fix.exe');
    final pl = await plan('pack');
    final lib = await library();
    final go = decideRemoteInstall(
      plan: pl,
      title: 'Corin',
      link: link,
      library: lib,
      careful: false,
    );
    expect((go as RemoteGo).choice.includeRisky, isFalse);
    expect(
      decideRemoteInstall(
        plan: pl,
        title: 'Corin',
        link: link,
        library: lib,
        careful: true,
      ),
      isA<RemoteWait>(),
    );
  });

  test('the very same files already there: skip and link', () async {
    await file(root, 'Corin Maid/Corin.ini', _ini);
    await file(downloads, 'Corin Maid/Corin.ini', _ini);
    final lib = await library();
    final d = decideRemoteInstall(
      plan: await plan('Corin Maid'),
      title: 'Corin Maid',
      link: link,
      library: lib,
      careful: false,
    );
    expect((d as RemoteSkip).linkTo?.id, lib.single.id);
  });

  test('a folder from the phone is used for a new mod', () async {
    await file(downloads, 'pack/Corin/mod.ini', _ini);
    final d = decideRemoteInstall(
      plan: await plan('pack'),
      title: 'Corin Maid',
      link: link,
      library: await library(),
      careful: true,
      folder: 'Mine/Corin',
    );
    expect((d as RemoteGo).choice.parent, 'Mine/Corin');
  });
}
