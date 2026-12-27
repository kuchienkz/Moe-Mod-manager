import 'dart:io';

import 'package:moe_library/moe_library.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

LibraryMod mod(String id, {bool enabled = true}) => LibraryMod(
  id: id,
  gameId: 'zzz',
  folderName: '${enabled ? '' : 'DISABLED_'}$id',
  relativePath: id,
  absolutePath: '/x/$id',
  iniFiles: const ['mod.ini'],
  hashes: const {},
  overrideSections: const [],
  conflictKeys: const {},
  keyBindings: const [],
);

void main() {
  test('capture, then changes for a later library', () {
    final saved = Profile.capture([
      mod('a'),
      mod('b', enabled: false),
      mod('gone'),
    ], name: 'Summer');
    expect(saved.mods, {'a': true, 'b': false, 'gone': true});

    final now = [
      mod('a', enabled: false),
      mod('b', enabled: false),
      mod('new'),
    ];
    final changes = saved.changesFor(now);
    expect(changes.map((c) => (c.mod.id, c.enabled)), [('a', true)]);
  });

  test(
    'profiles are saved with the user data; broken ones are skipped',
    () async {
      final tmp = await Directory.systemTemp.createTemp('profiles_');
      addTearDown(() => tmp.delete(recursive: true));
      final file = File(p.join(tmp.path, 'library-zzz.json'));
      final one = Profile.capture([mod('a')], name: 'One');
      final auto = Profile.capture(
        [mod('a')],
        name: 'Before',
        id: Profile.autoId,
        auto: true,
      );
      var data = const LibraryUserData()
          .withProfile(one)
          .withProfile(auto)
          .withProfile(one.renamed('Uno'));
      expect(data.profiles.map((x) => x.name), ['Uno', 'Before']);
      await data.save(file);

      final back = await LibraryUserData.load(file);
      expect(back.profile(Profile.autoId)!.auto, isTrue);
      expect(back.profile(one.id)!.mods, {'a': true});
      data = back.withoutProfile(one.id);
      expect(data.profiles.single.id, Profile.autoId);

      await file.writeAsString(
        '{"v":1,"profiles":[{"id":"x"},'
        '{"id":"y","name":"Y","mods":{},"savedAt":"2026-12-11T00:00:00Z"}]}',
      );
      expect((await LibraryUserData.load(file)).profiles.single.id, 'y');
    },
  );
}
