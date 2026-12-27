import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const _ini = '''
[TextureOverrideEllenBody]
hash = 11112222

[CommandListEllen]
run = CommandListOther
''';

Future<void> main() async {
  await loadGamesFromDisk();
  group('InstallSafety', () {
    test('safeEntryPath keeps paths inside the folder', () {
      expect(InstallSafety.safeEntryPath(r'Mod\a.ini'), 'Mod/a.ini');
      expect(InstallSafety.safeEntryPath('./Mod//b/'), 'Mod/b');
      for (final bad in [
        '../x.ini',
        'Mod/../../x',
        '/etc/passwd',
        r'\\server\share\x',
        r'C:\Windows\x.dll',
        'C:x.dll',
        'Mod/a.ini:stream',
        'Mod/CON.txt',
        'nul',
        '',
      ]) {
        expect(InstallSafety.safeEntryPath(bad), isNull, reason: bad);
      }
    });

    test('flags run lines that are not command lists or shaders', () {
      final lines = InstallSafety.unusualRunLines('''
[KeyA]
run = CommandListToggle
run=CustomShaderBlur
  RUN = BuiltInCommandListUnbindAllRenderTargets
run = SomethingElse
''');
      expect(lines, ['5: run = SomethingElse']);
    });

    test('folderName makes Windows-safe names', () {
      expect(InstallSafety.folderName('Ellen: Maid?'), 'Ellen_ Maid_');
      expect(InstallSafety.folderName('name. '), 'name');
      expect(InstallSafety.folderName('CON'), 'Mod CON');
    });
  });

  group('Installer', () {
    late Directory tmp;
    late String root;
    late String downloads;
    late ModOps ops;
    late Installer installer;
    final game = BuiltinGames.byId('zzz')!;
    const scanner = ModScanner();

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('moe_install_test_');
      root = p.join(tmp.path, 'Mods');
      downloads = p.join(tmp.path, 'Downloads');
      await Directory(root).create();
      await Directory(downloads).create();
      ops = await ModOps.open(
        File(p.join(tmp.path, 'journal.jsonl')),
        rootOf: (_) => root,
      );
      installer = Installer(modsRoot: root, game: game, ops: ops);
    });

    tearDown(() async {
      await tmp.delete(recursive: true);
    });

    Future<void> file(String base, String rel, [String content = '']) async {
      final f = File(p.joinAll([base, ...rel.split('/')]));
      await f.parent.create(recursive: true);
      await f.writeAsString(content);
    }

    bool exists(String rel) =>
        FileSystemEntity.typeSync(p.joinAll([root, ...rel.split('/')])) !=
        FileSystemEntityType.notFound;

    Future<List<LibraryMod>> library() async =>
        ModClassifier(game)
            .classify((await scanner.scan(gameId: 'zzz', modsRoot: root)).mods);

    test(
      'no folder for the character yet: the shared list says where',
      () async {
        final src = p.join(downloads, 'pack');
        await file(src, 'Ellen Bunny/Ellen.ini', _ini);
        final plan = await installer.prepare(
          src,
          library: await library(),
          homes: {'ellen': 'Characters/Ellen'},
        );
        expect(plan.suggestedParent, 'Characters/Ellen');
        await installer.commit(
          plan,
          InstallChoice(name: plan.suggestedName, parent: plan.suggestedParent),
        );
        expect(exists('Characters/Ellen/Ellen Bunny/Ellen.ini'), isTrue);
        expect(exists('Characters/$groupMarkerFileName'), isTrue);
        expect(exists('Characters/Ellen/$groupMarkerFileName'), isTrue);
        // Seen as a folder of folders of mods, not one mod.
        final mod = (await library()).single;
        expect(mod.relativePath, 'Characters/Ellen/Ellen Bunny');
        expect(mod.groupRelativePath, 'Characters/Ellen');
        final choice = InstallChoice(
          name: 'ellen bunny',
          parent: 'Characters/Ellen',
        );
        expect(
          installedBy(await library(), choice).map((m) => m.relativePath),
          [mod.relativePath],
        );
        expect(
          installedBy(
            await library(),
            const InstallChoice(name: 'Ellen', parent: 'Characters'),
          ),
          hasLength(1),
        );
        expect(
          installedBy(
            await library(),
            const InstallChoice(name: 'Ellen Bun', parent: 'Characters/Ellen'),
          ),
          isEmpty,
        );
      },
    );

    test('installs a folder: strips wrappers, leaves out risky files, '
        'finds the character folder, undo removes it', () async {
      await file(root, 'Ellen/DISABLED_Ellen Old/Ellen.ini', _ini);
      await file(root, 'Ellen/Ellen Maid/Ellen.ini', _ini);
      final src = p.join(downloads, 'pack');
      await file(src, 'Wrapper/Ellen Bunny/Ellen.ini', _ini);
      await file(src, 'Wrapper/Ellen Bunny/readme.txt');
      await file(src, 'Wrapper/Ellen Bunny/tool/fix.exe');
      await file(src, 'Wrapper/Ellen Bunny/.mmm.json', '{"id":"theirs"}');
      await file(src, '__MACOSX/junk');

      final plan = await installer.prepare(src, library: await library());
      expect(plan.suggestedName, 'Ellen Bunny');
      expect(plan.characterId, 'ellen');
      expect(plan.suggestedParent, 'Ellen');
      expect(plan.replaces, isNull);
      expect(plan.riskyFiles, ['tool/fix.exe']);
      expect(plan.mods.single.name, 'Ellen Bunny');
      // Same hash as Ellen Maid, which is on. Ellen Old is off.
      expect(plan.clashesWith, ['Ellen Maid']);
      // Nothing visible in the Mods folder yet.
      expect((await library()).length, 2);

      final op = await installer.commit(
        plan,
        InstallChoice(name: plan.suggestedName, parent: plan.suggestedParent),
      );
      expect(op.label, 'Install Ellen Bunny');
      // Undoing an install throws the new files away.
      expect(ops.undoable(gameId: 'zzz')!.undoDiscards, isTrue);
      expect(exists('Ellen/Ellen Bunny/Ellen.ini'), isTrue);
      expect(exists('Ellen/Ellen Bunny/readme.txt'), isTrue);
      expect(exists('Ellen/Ellen Bunny/tool/fix.exe'), isFalse);
      expect(exists('Ellen/Ellen Bunny/.mmm.json'), isFalse);
      // The source folder is left alone.
      expect(
        File(p.join(src, 'Wrapper/Ellen Bunny/tool/fix.exe')).existsSync(),
        isTrue,
      );
      final names = (await library()).map((m) => m.name).toSet();
      expect(names, {'Ellen Old', 'Ellen Maid', 'Ellen Bunny'});

      await ops.undo(gameId: 'zzz');
      expect(exists('Ellen/Ellen Bunny'), isFalse);
      await installer.cleanWork();
      expect(exists(installWorkDirName), isFalse);
    });

    test(
      'update replaces the old mod, keeps its id, undo brings it back',
      () async {
        await file(root, 'DISABLED_Corin Maid/Corin.ini', 'old');
        final old = (await library()).single;

        final src = p.join(downloads, 'Corin Maid');
        await file(src, 'Corin.ini', _ini.replaceAll('Ellen', 'Corin'));
        final plan = await installer.prepare(src, library: await library());
        expect(plan.replaces?.id, old.id);
        expect(plan.suggestedParent, '');

        await installer.commit(
          plan,
          InstallChoice(name: 'Corin Maid', parent: '', replace: true),
        );
        expect(exists('DISABLED_Corin Maid'), isFalse);
        final now = (await library()).single;
        expect(now.id, old.id);
        expect(now.enabled, isTrue);
        expect(
          File(p.join(now.absolutePath, 'Corin.ini')).readAsStringSync(),
          contains('TextureOverride'),
        );

        await ops.undo(gameId: 'zzz');
        final back = (await library()).single;
        expect(back.folderName, 'DISABLED_Corin Maid');
        expect(
          File(p.join(back.absolutePath, 'Corin.ini')).readAsStringSync(),
          'old',
        );
      },
    );

    test('update in place: same name and state', () async {
      await file(root, 'Corin Maid/Corin.ini', 'old');
      final src = p.join(downloads, 'Corin Maid');
      await file(src, 'Corin.ini', _ini);
      final plan = await installer.prepare(src, library: await library());
      await installer.commit(
        plan,
        const InstallChoice(name: 'Corin Maid', parent: '', replace: true),
      );
      expect(
        File(p.join(root, 'Corin Maid', 'Corin.ini')).readAsStringSync(),
        _ini,
      );
    });

    test('records the source link; an update keeps id and new link', () async {
      final src = p.join(downloads, 'Corin Maid');
      await file(src, 'Corin.ini', _ini);
      final v1 = SourceLink(
        sourceId: 'gamebanana',
        itemId: '527697',
        fileId: '1',
        updatedAt: DateTime.utc(2026, 1, 1),
      );
      var plan = await installer.prepare(src, library: await library());
      await installer.commit(
        plan,
        InstallChoice(name: 'Corin Maid', parent: '', source: v1),
      );
      final first = (await library()).single;
      expect(first.source, v1);

      final v2 = v1.withUpdatedAt(DateTime.utc(2026, 2, 1), fileId: '2');
      // A new archive name, but from the same page: still an update.
      final src2 = p.join(downloads, 'Corin Maid v2');
      await file(src2, 'Corin.ini', _ini);
      plan = await installer.prepare(src2, library: await library(), from: v2);
      expect(plan.replaces?.id, first.id);
      expect(plan.replacesSameSource, isTrue);
      expect(plan.replacesOtherVersion, isFalse);
      await installer.commit(
        plan,
        InstallChoice(
          name: 'Corin Maid',
          parent: '',
          replace: true,
          source: v2,
        ),
      );
      final now = (await library()).single;
      expect(now.id, first.id);
      expect(now.source, v2);

      // Clearing keeps the id.
      await writeSourceLink(now.absolutePath, null);
      final cleared = (await library()).single;
      expect(cleared.id, first.id);
      expect(cleared.source, isNull);
    });

    test(
      'refuses to overwrite without replace, and installs turned off',
      () async {
        await file(root, 'Corin Maid/Corin.ini', 'old');
        final src = p.join(downloads, 'Corin Maid');
        await file(src, 'Corin.ini', _ini);
        final plan = await installer.prepare(src, library: await library());
        await expectLater(
          installer.commit(
            plan,
            const InstallChoice(name: 'Corin Maid', parent: '', enabled: false),
          ),
          throwsA(isA<InstallException>()),
        );
        await installer.commit(
          plan,
          const InstallChoice(name: 'Corin Maid 2', parent: '', enabled: false),
        );
        expect(exists('DISABLED_Corin Maid 2/Corin.ini'), isTrue);
      },
    );

    test('a folder without ini is not a mod', () async {
      final src = p.join(downloads, 'textures');
      await file(src, 'a.dds');
      await expectLater(
        installer.prepare(src, library: const []),
        throwsA(isA<InstallException>()),
      );
      expect(exists('$installWorkDirName/stage'), isTrue);
      expect(
        Directory(p.join(root, installWorkDirName, 'stage')).listSync(),
        isEmpty,
      );
    });

    test('the scanner and 3DMigoto ignore the work folder', () async {
      await file(root, '$installWorkDirName/stage/x/scan/M/m.ini', _ini);
      expect(await library(), isEmpty);
      expect(ModFolderName.isDisabled(installWorkDirName), isTrue);
    });

    group('archives', () {
      ArchiveTool? tool;
      setUpAll(() async => tool = await ArchiveTool.find());

      test(
        'installs a zip with the archive name when files sit at the top',
        () async {
          if (tool == null) return markTestSkipped('no archive tool');
          final zip = p.join(downloads, 'Lucy Swimsuit.zip');
          await File(zip)
              .writeAsBytes(_zip({'Lucy.ini': _ini, 'tex/body.dds': 'x'}));
          final plan = await installer.prepare(zip, library: const []);
          expect(plan.suggestedName, 'Lucy Swimsuit');
          expect(plan.characterId, 'lucy');
          expect(plan.fileCount, 2);
          await installer.commit(
            plan,
            InstallChoice(name: plan.suggestedName, parent: ''),
          );
          expect(exists('Lucy Swimsuit/tex/body.dds'), isTrue);
        },
      );

      test('rejects zip-slip entries before unpacking', () async {
        if (tool == null) return markTestSkipped('no archive tool');
        final zip = p.join(downloads, 'evil.zip');
        await File(zip)
            .writeAsBytes(_zip({'Mod/m.ini': _ini, '../../evil.txt': 'pwned'}));
        await expectLater(
          installer.prepare(zip, library: const []),
          throwsA(
            isA<InstallException>().having(
              (e) => e.message,
              'message',
              contains('outside'),
            ),
          ),
        );
        expect(File(p.join(tmp.path, 'evil.txt')).existsSync(), isFalse);
        expect(File(p.join(root, 'evil.txt')).existsSync(), isFalse);
      });

      test('Windows tar lists and unpacks too', () async {
        final tar = File(r'C:\Windows\System32\tar.exe');
        if (!tar.existsSync()) return markTestSkipped('no tar.exe');
        final zip = p.join(downloads, 'm.zip');
        await File(zip).writeAsBytes(_zip({'M/m.ini': _ini, 'M/t/a.dds': 'x'}));
        final t = BsdTarTool(tar.path);
        final entries = await t.list(zip);
        expect(entries.where((e) => !e.isDir).map((e) => e.path), [
          'M/m.ini',
          'M/t/a.dds',
        ]);
        final out = await Directory(p.join(tmp.path, 'out')).create();
        await t.extract(zip, out.path);
        expect(File(p.join(out.path, 'M', 't', 'a.dds')).existsSync(), isTrue);
      });

      test('a broken archive gives a clear error', () async {
        if (tool == null) return markTestSkipped('no archive tool');
        final zip = p.join(downloads, 'broken.zip');
        await File(zip).writeAsString('not a zip');
        await expectLater(
          installer.prepare(zip, library: const []),
          throwsA(isA<InstallException>()),
        );
      });
    });
  });
}

/// A stored (uncompressed) zip. Enough for tests, and lets us write entry
/// names no zip tool would.
List<int> _zip(Map<String, String> files) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  for (final MapEntry(key: name, value: text) in files.entries) {
    final nameBytes = utf8.encode(name);
    final data = utf8.encode(text);
    final crc = _crc32(data);
    final offset = out.length;
    out
      ..add(_u32(0x04034b50))
      ..add(_u16(20))
      ..add(_u16(0x0800)) // UTF-8 names.
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u32(crc))
      ..add(_u32(data.length))
      ..add(_u32(data.length))
      ..add(_u16(nameBytes.length))
      ..add(_u16(0))
      ..add(nameBytes)
      ..add(data);
    central
      ..add(_u32(0x02014b50))
      ..add(_u16(20))
      ..add(_u16(20))
      ..add(_u16(0x0800))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u32(crc))
      ..add(_u32(data.length))
      ..add(_u32(data.length))
      ..add(_u16(nameBytes.length))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u32(0))
      ..add(_u32(offset))
      ..add(nameBytes);
  }
  final cdOffset = out.length;
  final cd = central.takeBytes();
  out
    ..add(cd)
    ..add(_u32(0x06054b50))
    ..add(_u16(0))
    ..add(_u16(0))
    ..add(_u16(files.length))
    ..add(_u16(files.length))
    ..add(_u32(cd.length))
    ..add(_u32(cdOffset))
    ..add(_u16(0));
  return out.takeBytes();
}

List<int> _u16(int v) => [v & 0xff, (v >> 8) & 0xff];
List<int> _u32(int v) => [
  v & 0xff,
  (v >> 8) & 0xff,
  (v >> 16) & 0xff,
  (v >> 24) & 0xff,
];

int _crc32(List<int> data) {
  var crc = 0xffffffff;
  for (final b in data) {
    crc ^= b;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  return crc ^ 0xffffffff;
}
