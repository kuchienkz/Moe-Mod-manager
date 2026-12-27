import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:test/test.dart';

Future<void> main() async {
  await loadGamesFromDisk();
  final zzz = CharacterMatcher(BuiltinGames.byId('zzz')!.characters);

  test('long names match anywhere, ignoring case and punctuation', () {
    expect(zzz.match('JuFufuMicrobikini'), {'ju_fufu'});
    expect(zzz.match('DISABLED Zhuyuan - Public Use'), {'zhu_yuan'});
    expect(zzz.match('TextureOverrideQianXiaBody'), {'sunna'});
    expect(zzz.match('[LL] Astra Yao Skimpy'), {'astra_yao'});
  });

  test('short names must be whole words, camelCase split', () {
    expect(zzz.match('ZhaoMicrobikini'), {'zhao'});
    expect(zzz.match('ZHAO_lige'), {'zhao'});
    expect(zzz.match('LucyBody'), {'lucy'});
    expect(zzz.match('Katarina'), isEmpty);
    expect(zzz.match('Bench'), isEmpty);
  });

  test('longer match wins over a contained one', () {
    expect(zzz.match('Soldier0AnbyBody'), {'soldier_0_anby'});
    expect(zzz.match('Luciana outfit'), {'lucy'});
    expect(zzz.match('Lucia outfit'), {'lucia'});
  });

  test('several characters can match', () {
    expect(zzz.match('zhaoModcorin'), {'zhao', 'corin'});
  });

  test('a short name of several words matches a folder named just that', () {
    final m = CharacterMatcher([GameCharacter.named('Yi X')]);
    expect(m.match('Yi X'), {'yi_x'});
    expect(m.match('Yi Xuan'), isEmpty);
  });

  test('names in other scripts', () {
    final m = CharacterMatcher([
      const GameCharacter('sunna', 'Sunna', ['千夏']),
      const GameCharacter('star', '星'),
      const GameCharacter('anya', 'Аня'),
      const GameCharacter('ben', 'Ben'),
    ]);
    expect(m.match('【模型】千夏泳装_v2'), {'sunna'});
    expect(m.match('TextureOverride千夏Body'), {'sunna'});
    expect(m.match('星'), {'star'});
    expect(m.match('星空 dress'), isEmpty);
    expect(m.match('Костюм Аня'), {'anya'});
    expect(m.match('Таня'), isEmpty);
    expect(m.match('泳装Ben'), {'ben'});
    expect(GameCharacter.named('千夏').id, '千夏');
    expect(GameCharacter.named('New  One!').id, 'new_one');
  });

  test('folderCharacter: the innermost folder that names one', () {
    expect(zzz.folderCharacter('Characters/Ellen/Summer'), 'ellen');
    expect(zzz.folderCharacter('Ellen/DISABLED_Lucy'), 'lucy');
    expect(zzz.folderCharacter(''), isNull);
    expect(zzz.folderCharacter('Other/Stuff'), isNull);
  });

  test('splitWords', () {
    expect(CharacterMatcher.splitWords('ZhaoMicrobikini_v2'), [
      'zhao',
      'microbikini',
      'v',
      '2',
    ]);
    expect(CharacterMatcher.splitWords('HTMLParser'), ['html', 'parser']);
  });

  test('genshin joined asset-folder names', () {
    final gi = CharacterMatcher(BuiltinGames.byId('genshin')!.characters);
    expect(gi.match('RaidenShogun'), {'raiden'});
    expect(gi.match('HuTaoBody'), {'hu_tao'});
    expect(gi.match('Kamisato Ayaka Maid'), {'ayaka'});
  });

  test('character ids are unique per game', () {
    for (final game in BuiltinGames.all) {
      final ids = game.characters.map((c) => c.id).toList();
      expect(ids.toSet(), hasLength(ids.length), reason: game.id);
    }
  });

  group('find', () {
    List<String> names(String game, String text, {String? known}) => [
      for (final n in CharacterMatcher(
        BuiltinGames.byId(game)!.characters,
      ).find(text, known: known))
        '${n.id}=${text.substring(n.start, n.end)}',
    ];

    test('names in titles, folders and messages', () {
      expect(names('zzz', 'Installed Ellen Joe Maid.'), ['ellen=Ellen Joe']);
      expect(names('zzz', 'Characters/Ju Fufu/Summer'), ['ju_fufu=Ju Fufu']);
      expect(names('zzz', 'JuFufuMicrobikini_v2'), ['ju_fufu=JuFufu']);
      expect(names('zzz', "Turn off Miyabi's coat"), ['miyabi=Miyabi']);
      expect(names('zzz', 'Ellen + Miyabi'), ['ellen=Ellen', 'miyabi=Miyabi']);
      expect(names('genshin', 'HuTao and Raiden Shogun'), [
        'hu_tao=HuTao',
        'raiden=Raiden Shogun',
      ]);
    });

    test('the longest name wins', () {
      expect(names('zzz', 'Soldier 0 Anby outfit'), [
        'soldier_0_anby=Soldier 0 Anby',
      ]);
      expect(names('zzz', 'Anby outfit'), ['anby=Anby']);
    });

    test('not inside other words, not plain words', () {
      expect(names('zzz', 'Nicolette and Katarina'), isEmpty);
      expect(names('zzz', 'the seed pan, a lighter grace'), isEmpty);
      expect(names('zzz', ''), isEmpty);
    });

    test('a known character also in lower case', () {
      expect(names('zzz', 'ellen_bikini'), isEmpty);
      expect(names('zzz', 'ellen_bikini', known: 'ellen'), ['ellen=ellen']);
      expect(names('zzz', 'anby seed', known: 'seed'), ['seed=seed']);
    });
  });
}
