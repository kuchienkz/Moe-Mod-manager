import 'dart:io';

import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const _ini = '[TextureOverrideBody]\nhash = 11112222\n';

Future<void> main() async {
  await loadGamesFromDisk();
  test('versionlessName drops version marks, keeps plain numbers', () {
    expect(versionlessName('NormaHarley'), 'normaharley');
    expect(versionlessName('Norma_Harley v1.2 (new)'), 'normaharley');
    expect(versionlessName('DISABLED_NormaHarley_v2'), 'normaharley');
    expect(versionlessName('NormaHarley (2)'), 'normaharley');
    expect(versionlessName('NormaHarley 1.0.3 fixed'), 'normaharley');
    expect(versionlessName('Loli1Mod'), isNot(versionlessName('Loli2Mod')));
    expect(
      versionlessName('Ellen Maid 2'),
      isNot(versionlessName('Ellen Maid')),
    );
  });

  group('findDuplicates', () {
    late Directory tmp;
    late String root;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('moe_dup_test_');
      root = p.join(tmp.path, 'Mods');
    });

    tearDown(() => tmp.delete(recursive: true));

    Future<void> file(String rel, String content) async {
      final f = File(p.joinAll([root, ...rel.split('/')]));
      await f.parent.create(recursive: true);
      await f.writeAsString(content);
    }

    Future<(List<LibraryMod>, List<DuplicateGroup>)> run() async {
      final mods = (await const ModScanner(
        writeSidecars: false,
      ).scan(gameId: 'zzz', modsRoot: root)).mods;
      return (mods, await findDuplicates(mods));
    }

    String names(List<LibraryMod> mods, DuplicateGroup g) =>
        (g.modIds.map((id) => mods.firstWhere((m) => m.id == id).name).toList()
              ..sort())
            .join(',');

    test('finds copies and versions, not recolors or other mods', () async {
      final tex = 'A' * 100000;
      // Copy under another name, one off; a preview does not count.
      await file('Ellen/Maid/m.ini', _ini);
      await file('Ellen/Maid/t.dds', tex);
      await file('Ellen/DISABLED_Maid copy 2/m.ini', _ini);
      await file('Ellen/DISABLED_Maid copy 2/t.dds', tex);
      await file('Ellen/DISABLED_Maid copy 2/preview.png', 'img');
      // Recolor: same ini and texture size, other pixels in the middle.
      await file('Ellen/Maid Pink/m.ini', _ini);
      await file(
        'Ellen/Maid Pink/t.dds',
        '${'A' * 50000}${'B' * 4096}${'A' * 45904}',
      );
      // Two versions.
      await file('Lucy/Swim v1/m.ini', _ini);
      await file('Lucy/Swim v2/m.ini', '$_ini\n; fixed\n');
      // Unrelated.
      await file('Lucy/Party/m.ini', '[TextureOverrideX]\nhash = 9\n');

      final (mods, groups) = await run();
      final exact = groups.where((g) => g.kind == DuplicateKind.exact);
      final versions = groups.where((g) => g.kind == DuplicateKind.version);
      expect(exact.map((g) => names(mods, g)), ['Maid,Maid copy 2']);
      expect(versions.map((g) => names(mods, g)), ['Swim v1,Swim v2']);
    });

    test('same name, same files is only an exact group', () async {
      await file('Lucy/Swim/m.ini', _ini);
      await file('Lucy/DISABLED_Swim/m.ini', _ini);
      final (mods, groups) = await run();
      expect(groups.single.kind, DuplicateKind.exact);
      expect(names(mods, groups.single), 'Swim,Swim');
    });
  });

  test(
    'install flags an exact copy and treats another version as update',
    () async {
      final tmp = await Directory.systemTemp.createTemp('moe_dup_inst_');
      addTearDown(() => tmp.delete(recursive: true));
      final root = p.join(tmp.path, 'Mods');
      Future<void> file(String base, String rel, String c) async {
        final f = File(p.joinAll([base, ...rel.split('/')]));
        await f.parent.create(recursive: true);
        await f.writeAsString(c);
      }

      await file(root, 'Swim v1/m.ini', _ini);
      final game = BuiltinGames.byId('zzz')!;
      final ops = await ModOps.open(
        File(p.join(tmp.path, 'j.jsonl')),
        rootOf: (_) => root,
      );
      final installer = Installer(modsRoot: root, game: game, ops: ops);
      final library = (await const ModScanner().scan(
        gameId: 'zzz',
        modsRoot: root,
      )).mods;

      final same = p.join(tmp.path, 'dl', 'Lucy Swim');
      await file(same, 'm.ini', _ini);
      final a = await installer.prepare(same, library: library);
      expect(a.copyOf.map((m) => m.name), ['Swim v1']);
      await installer.discard(a);

      final newer = p.join(tmp.path, 'dl', 'Swim v2');
      await file(newer, 'm.ini', '$_ini; v2\n');
      final b = await installer.prepare(newer, library: library);
      expect(b.copyOf, isEmpty);
      expect(b.replaces?.name, 'Swim v1');
      expect(b.replacesOtherVersion, isTrue);
      expect(b.suggestedParent, '');

      await installer.remove(library.single);
      expect(Directory(p.join(root, 'Swim v1')).existsSync(), isFalse);
      await ops.undo(gameId: 'zzz');
      expect(Directory(p.join(root, 'Swim v1')).existsSync(), isTrue);
    },
  );
}
