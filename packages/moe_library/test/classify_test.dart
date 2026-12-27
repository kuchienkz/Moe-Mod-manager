import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:test/test.dart';

LibraryMod mod(
  String id, {
  String? folder,
  String? group,
  List<String> sections = const [],
  Set<String> hashes = const {},
  Set<String>? keys,
  bool enabled = true,
  String? character,
}) => LibraryMod(
  id: id,
  gameId: 'zzz',
  folderName: '${enabled ? '' : 'DISABLED_'}${folder ?? id}',
  relativePath: [?group, folder ?? id].join('/'),
  absolutePath: '/x/$id',
  groupRelativePath: group,
  iniFiles: const ['mod.ini'],
  hashes: hashes,
  overrideSections: sections,
  conflictKeys: keys ?? hashes,
  keyBindings: const [],
  characterId: character,
);

Future<void> main() async {
  await loadGamesFromDisk();
  final classifier = ModClassifier(BuiltinGames.byId('zzz')!);
  String? charOf(List<LibraryMod> ms, String id) =>
      ms.firstWhere((m) => m.id == id).characterId;

  group('ModClassifier', () {
    test('container folder beats names inside', () {
      final r = classifier.classify([
        mod('a', group: 'Mods/Zhao', folder: 'zhaoModcorin'),
      ]);
      expect(r.single.characterId, 'zhao');
      expect(r.single.characterSource, CharacterSource.container);
    });

    test('folder and ini names', () {
      final r = classifier.classify([
        mod('a', folder: 'JuFufuMicrobikini'),
        mod('b', folder: 'Black Rock', sections: ['TextureOverrideLucyBody']),
        mod('c', folder: 'Mystery'),
      ]);
      expect(charOf(r, 'a'), 'ju_fufu');
      expect(charOf(r, 'b'), 'lucy');
      expect(charOf(r, 'c'), isNull);
    });

    test('tie between two names stays unassigned', () {
      final r = classifier.classify([mod('a', folder: 'Zhao and Corin')]);
      expect(r.single.characterId, isNull);
    });

    test('hashes learned from confident mods sort the rest', () {
      final r = classifier.classify([
        mod('known1', group: 'Ellen', hashes: {'h1', 'h2', 'h3'}),
        mod('known2', group: 'Lucy', hashes: {'h9'}),
        mod('mystery', folder: 'Maid', hashes: {'h1', 'h2', 'x1', 'x2'}),
        mod(
          'weak',
          folder: 'Other',
          hashes: {
            'h1',
            'y1',
            'y2',
            'y3',
            'y4',
            'y5',
            'y6',
            'y7',
            'y8',
            'y9',
            'y10',
          },
        ),
      ]);
      expect(charOf(r, 'mystery'), 'ellen');
      expect(
        r.firstWhere((m) => m.id == 'mystery').characterSource,
        CharacterSource.hashes,
      );
      expect(charOf(r, 'weak'), isNull, reason: '1 of 11 hashes is too few');
    });

    test('user override wins, and can force unassigned', () {
      final r = classifier.classify(
        [mod('a', group: 'Zhao'), mod('b', group: 'Zhao')],
        overrides: {'a': 'lucy', 'b': unassignedOverride},
      );
      expect(charOf(r, 'a'), 'lucy');
      expect(r.first.characterSource, CharacterSource.user);
      expect(charOf(r, 'b'), isNull);
      // The phone is told that "none" was the user's word too.
      expect(r.last.toSummary().characterPicked, isTrue);
      expect(
        ModSummary.fromJson(r.last.toSummary().toJson()).characterPicked,
        isTrue,
      );
      final auto = classifier.classify([mod('a', group: 'Zhao')]);
      expect(auto.single.toSummary().characterPicked, isFalse);
    });
  });

  group('findConflicts', () {
    test('two active mods of one character sharing keys clash', () {
      final c = findConflicts([
        mod('a', character: 'ellen', keys: {'k1', 'k2', 'k3'}),
        mod('b', character: 'ellen', keys: {'k2', 'k3'}),
        mod('c', character: 'ellen', keys: {'k1'}, enabled: false),
      ]);
      expect(c, hasLength(1));
      expect(c.single.pairKey, 'a|b');
      expect(c.single.shared, 2);
    });

    test('keys used by two characters are shared assets', () {
      final c = findConflicts([
        mod('a', character: 'ellen', keys: {'normalmap'}),
        mod('b', character: 'lucy', keys: {'normalmap'}),
      ]);
      expect(c, isEmpty);
    });

    test('allowed pairs are skipped', () {
      final mods = [
        mod('a', character: 'ellen', keys: {'k'}),
        mod('b', character: 'ellen', keys: {'k'}),
      ];
      expect(findConflicts(mods), hasLength(1));
      expect(
        findConflicts(mods, allowed: {conflictPairKey('b', 'a')}),
        isEmpty,
      );
    });
  });

  group('clashingWith', () {
    final mods = [
      mod('a', character: 'ellen', keys: {'k'}, enabled: false),
      mod('b', character: 'ellen', keys: {'k'}),
      mod('c', character: 'ellen', keys: {'k'}, enabled: false),
      mod('d', character: 'ellen', keys: {'other'}),
      mod('e', character: 'lucy', keys: {'shared'}),
      mod('f', character: 'ellen', keys: {'shared'}),
    ];
    List<String> ids(List<LibraryMod> ms) => [for (final m in ms) m.id];

    test('turning a mod on finds the active mods it clashes with', () {
      expect(ids(clashingWith(mods, {'a': true})), ['b']);
    });

    test('turning off or nothing to clash with finds none', () {
      expect(clashingWith(mods, {'b': false}), isEmpty);
      expect(clashingWith(mods, {'d': true}), isEmpty);
    });

    test('shared assets and allowed pairs are skipped', () {
      expect(clashingWith(mods, {'f': true}), isEmpty);
      expect(
        clashingWith(mods, {'a': true}, allowed: {conflictPairKey('a', 'b')}),
        isEmpty,
      );
    });

    test('mods named in the changes are left as asked', () {
      expect(clashingWith(mods, {'a': true, 'b': true}), isEmpty);
      expect(clashingWith(mods, {'a': true, 'c': true}), hasLength(1));
    });
  });

  test('user data round trip', () {
    final d = const LibraryUserData()
        .withCharacter('m1', 'ellen')
        .withCharacter('m2', unassignedOverride)
        .withAllowed('a|b')
        .withCharacter('m1', null);
    final again = LibraryUserData.fromJson(d.toJson());
    expect(again.characters, {'m2': '-'});
    expect(again.allowedConflicts, {'a|b'});
  });
}
