import 'dart:convert';
import 'dart:io';

import 'package:moe_library/moe_library.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const _ini = '''
[TextureOverrideBody]
hash = AABBCCDD

[KeySwap]
key = VK_DOWN
type = cycle
\$v = 0,1
''';

void main() {
  late Directory tmp;
  late String root;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('moe_lib_test_');
    root = p.join(tmp.path, 'Mods');
    await Directory(root).create();
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  Future<void> file(String rel, [String content = '']) async {
    final f = File(p.joinAll([root, ...rel.split('/')]));
    await f.parent.create(recursive: true);
    await f.writeAsString(content);
  }

  bool exists(String rel) =>
      Directory(p.joinAll([root, ...rel.split('/')])).existsSync();

  const scanner = ModScanner();
  Future<ScanResult> scan() => scanner.scan(gameId: 'zzz', modsRoot: root);

  group('ModScanner', () {
    test(
      'finds mods, skips folders without ini, reads hashes and keys',
      () async {
        await file('Ellen/Ellen.ini', _ini);
        await file('Ellen/preview.PNG');
        await file('DISABLED_Anby/sub/Anby.ini', _ini);
        await file('Textures only/tex.dds');
        await file('.hidden/x.ini', _ini);

        final r = await scan();
        expect(r.mods.map((m) => m.name), ['Anby', 'Ellen']);
        expect(r.ignoredFolders, ['Textures only']);

        final ellen = r.mods.firstWhere((m) => m.name == 'Ellen');
        expect(ellen.enabled, isTrue);
        expect(ellen.hashes, {'aabbccdd'});
        expect(ellen.keyBindings.single.section, 'KeySwap');
        expect(p.basename(ellen.previewPath!), 'preview.PNG');
        expect(ellen.iniFiles, ['Ellen.ini']);

        final anby = r.mods.firstWhere((m) => m.name == 'Anby');
        expect(anby.enabled, isFalse);
        expect(anby.iniFiles, ['sub/Anby.ini']);
      },
    );

    test('skips DISABLED ini files and folders inside a mod', () async {
      await file('Mod/main.ini', _ini);
      await file('Mod/desktop.ini', '[.ShellClassInfo]');
      await file(
        'Mod/DISABLED_extra.ini',
        '[TextureOverrideX]\nhash = 11111111',
      );
      await file(
        'Mod/DISABLED_Variant/v.ini',
        '[TextureOverrideY]\nhash = 22222222',
      );

      final mod = (await scan()).mods.single;
      expect(mod.iniFiles, ['main.ini']);
      expect(mod.hashes, {'aabbccdd'});
    });

    test(
      'id is stable across scans and renames; copies get a new id',
      () async {
        await file('Ellen/Ellen.ini', _ini);
        final first = (await scan()).mods.single.id;
        expect(
          File(p.join(root, 'Ellen', sidecarFileName)).existsSync(),
          isTrue,
        );

        await Directory(p.join(root, 'Ellen'))
            .rename(p.join(root, 'DISABLED_Ellen'));
        expect((await scan()).mods.single.id, first);

        // Copy the folder, sidecar included.
        await file('Ellen copy/Ellen.ini', _ini);
        await File(p.join(root, 'DISABLED_Ellen', sidecarFileName))
            .copy(p.join(root, 'Ellen copy', sidecarFileName));
        final ids = (await scan()).mods.map((m) => m.id).toSet();
        expect(ids, hasLength(2));
        expect(ids, contains(first));

        // And the new id was written, so it stays.
        final again = (await scan()).mods.map((m) => m.id).toSet();
        expect(again, ids);
      },
    );

    test('group marker makes child folders the mods', () async {
      await file('Ellen/$groupMarkerFileName');
      await file('Ellen/Maid/m.ini', _ini);
      await file('Ellen/DISABLED_Swim/s.ini', _ini);
      await file('DISABLED_Anby/$groupMarkerFileName');
      await file('DISABLED_Anby/Coat/c.ini', _ini);

      final mods = (await scan()).mods;
      expect(mods.map((m) => m.relativePath), [
        'DISABLED_Anby/Coat',
        'Ellen/Maid',
        'Ellen/DISABLED_Swim',
      ]);
      final coat = mods.first;
      expect(coat.enabled, isTrue);
      expect(coat.groupEnabled, isFalse);
      expect(coat.active, isFalse);
    });

    test('nested manager layout: Mods/<manager>/<character>/<mod>', () async {
      // Like SkinSelectImpact.
      await file('Utility/util.ini', _ini);
      await file('SSI/Belle/DISABLED Bunny/Belle.ini', _ini);
      await file('SSI/Belle/Pajama/Belle.ini', _ini);
      await file('SSI/Zhao/DISABLED Casual/resources/Zhao.ini', _ini);
      await file('SSI/Zhao/Bikini/resources/Zhao.ini', _ini);
      // Only enabled mods: decided by the sibling vote.
      await file('SSI/Miyabi/miyabi/Miyabi.ini', _ini);
      await file('SSI/Pulchra/Raora/P.ini', _ini);
      await file('SSI/Pulchra/Weapon raora/W.ini', _ini);
      await file('SSI/Ellen/readme.txt');

      final r = await scan();
      expect(r.mods.map((m) => m.relativePath), [
        'Utility',
        'SSI/Belle/DISABLED Bunny',
        'SSI/Belle/Pajama',
        'SSI/Miyabi/miyabi',
        'SSI/Pulchra/Raora',
        'SSI/Pulchra/Weapon raora',
        'SSI/Zhao/Bikini',
        'SSI/Zhao/DISABLED Casual',
      ]);
      expect(r.ignoredFolders, ['SSI/Ellen']);
      final bikini = r.mods.firstWhere((m) => m.name == 'Bikini');
      expect(bikini.groupRelativePath, 'SSI/Zhao');
      expect(bikini.iniFiles, ['resources/Zhao.ini']);
    });

    test('mod made of parts stays one mod', () async {
      await file('Char/DISABLED Old/o.ini', _ini);
      await file('Char/Yyzj/body/b.ini', _ini);
      await file('Char/Yyzj/face/f.ini', _ini);
      await file('Char/Yyzj/hair/h.ini', _ini);

      final mods = (await scan()).mods;
      expect(mods.map((m) => m.relativePath), [
        'Char/DISABLED Old',
        'Char/Yyzj',
      ]);
      expect(mods.last.iniFiles, ['body/b.ini', 'face/f.ini', 'hair/h.ini']);
    });

    test('disabled container makes its mods inactive', () async {
      await file('DISABLED Char/A/a.ini', _ini);
      await file('DISABLED Char/DISABLED B/b.ini', _ini);
      final a = (await scan()).mods.firstWhere((m) => m.name == 'A');
      expect(a.enabled, isTrue);
      expect(a.active, isFalse);
    });

    test('dry run writes nothing', () async {
      await file('Ellen/Ellen.ini', _ini);
      await const ModScanner(writeSidecars: false)
          .scan(gameId: 'zzz', modsRoot: root);
      expect(
        File(p.join(root, 'Ellen', sidecarFileName)).existsSync(),
        isFalse,
      );
    });

    test('broken sidecar is replaced', () async {
      await file('Ellen/Ellen.ini', _ini);
      await file('Ellen/$sidecarFileName', '{not json');
      final id = (await scan()).mods.single.id;
      final json = jsonDecode(
        await File(p.join(root, 'Ellen', sidecarFileName)).readAsString(),
      );
      expect(json['id'], id);
    });

    test('missing Mods folder throws', () {
      expect(
        scanner.scan(gameId: 'zzz', modsRoot: p.join(tmp.path, 'nope')),
        throwsA(isA<FileSystemException>()),
      );
    });
  });

  group('ModOps', () {
    late File journal;
    Future<ModOps> open() =>
        ModOps.open(journal, rootOf: (g) => g == 'zzz' ? root : null);

    setUp(() => journal = File(p.join(tmp.path, 'data', 'journal.jsonl')));

    test('enable/disable renames folder and is journaled', () async {
      await file('Ellen/e.ini', _ini);
      final ops = await open();
      var mod = (await scan()).mods.single;

      final op = await ops.setEnabled(
        gameId: 'zzz',
        changes: [(mod: mod, enabled: false)],
      );
      expect(op!.label, 'Disable Ellen');
      expect(exists('DISABLED_Ellen'), isTrue);
      expect(exists('Ellen'), isFalse);

      mod = (await scan()).mods.single;
      expect(
        await ops.setEnabled(
          gameId: 'zzz',
          changes: [(mod: mod, enabled: false)],
        ),
        isNull,
        reason: 'already disabled',
      );

      final reopened = await open();
      expect(reopened.history.single.status, OpStatus.done);
    });

    test('undo reverses the newest op, then the one before', () async {
      await file('A/a.ini', _ini);
      await file('B/b.ini', _ini);
      final ops = await open();
      var mods = (await scan()).mods;

      await ops.setEnabled(
        gameId: 'zzz',
        changes: [(mod: mods[0], enabled: false)],
      );
      mods = (await scan()).mods;
      await ops.setEnabled(
        gameId: 'zzz',
        changes: [(mod: mods[1], enabled: false)],
      );
      expect(exists('DISABLED_A') && exists('DISABLED_B'), isTrue);

      expect(ops.undoable()!.label, 'Disable B');
      await ops.undo();
      expect(exists('B'), isTrue);
      expect(ops.undoable()!.label, 'Disable A');
      await ops.undo();
      expect(exists('A'), isTrue);
      expect(ops.undoable(), isNull);

      // Undo state survives a restart.
      expect((await open()).undoable(), isNull);
    });

    test('waits for a file that is only open for a moment', () async {
      await file('Ellen/e.ini', _ini);
      final ops = await open();
      final mod = (await scan()).mods.single;
      final reader = await File(p.join(root, 'Ellen', 'e.ini')).open();
      final change = ops.setEnabled(
        gameId: 'zzz',
        changes: [(mod: mod, enabled: false)],
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (Platform.isWindows) expect(exists('Ellen'), isTrue);
      await reader.close();
      expect((await change)!.status, OpStatus.done);
      expect(exists('DISABLED_Ellen'), isTrue);
    });

    test('a file that stays open: an error with the name as it is', () async {
      await file('Ellen/e.ini', _ini);
      final ops = await open();
      final mod = (await scan()).mods.single;
      final reader = await File(p.join(root, 'Ellen', 'e.ini')).open();
      addTearDown(reader.close);
      await expectLater(
        ops.setEnabled(gameId: 'zzz', changes: [(mod: mod, enabled: false)]),
        throwsA(
          isA<ModOpException>().having(
            (e) => e.message,
            'message',
            startsWith('Could not disable Ellen: a file in the folder is in'),
          ),
        ),
      );
      expect(exists('Ellen'), isTrue);
      expect(ops.undoable(), isNull);
    }, testOn: 'windows');

    test('batch is all or nothing when a target name is taken', () async {
      await file('A/a.ini', _ini);
      await file('B/b.ini', _ini);
      await file('DISABLED_B/b.ini', _ini); // Blocks disabling B.
      final ops = await open();
      final mods = (await scan()).mods.where((m) => m.enabled).toList();

      await expectLater(
        ops.setEnabled(
          gameId: 'zzz',
          changes: [for (final m in mods) (mod: m, enabled: false)],
        ),
        throwsA(isA<ModOpException>()),
      );
      expect(exists('A'), isTrue, reason: 'nothing renamed');
      expect(ops.history, isEmpty, reason: 'rejected before begin');
    });

    test('interrupted op is rolled back on open', () async {
      await file('DISABLED_A/a.ini', _ini);
      await journal.parent.create(recursive: true);
      // Simulate a crash after the rename A -> DISABLED_A but before `end`.
      await journal.writeAsString(
        '${jsonEncode({
          'e': 'begin',
          'opId': 'x',
          'gameId': 'zzz',
          'label': 'Disable A',
          'at': DateTime.now().toUtc().toIso8601String(),
          'renames': [
            ['A', 'DISABLED_A'],
          ],
        })}\n{"torn',
      );

      final ops = await open();
      expect(exists('A'), isTrue);
      expect(exists('DISABLED_A'), isFalse);
      expect(ops.history.single.status, OpStatus.failed);
      expect(ops.history.single.error, contains('rolled back'));
    });
  });

  test(
    'a preview.png the app saved is marked; a replaced one is not',
    () async {
      await file('Ellen/mod.ini', _ini);
      await file('Ellen/preview.png', 'built');
      final dir = p.join(root, 'Ellen');
      final png = File(p.join(dir, 'preview.png'));
      await updateSidecar(dir, generatedPreviewKey, generatedPreviewMark(png));

      var mod = (await scan()).mods.single;
      expect(mod.previewPath, png.path);
      expect(mod.previewGenerated, isTrue);

      // The user puts their own picture in its place.
      await png.writeAsString('mine, a bit longer');
      mod = (await scan()).mods.single;
      expect(mod.previewGenerated, isFalse);
      // The sidecar kept its id and other entries.
      final side =
          jsonDecode(File(p.join(dir, '.mmm.json')).readAsStringSync()) as Map;
      expect(side['id'], mod.id);
    },
  );
}
