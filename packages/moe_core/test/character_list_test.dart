import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:test/test.dart';

Future<void> main() async {
  await loadGamesFromDisk();
  final zzz = BuiltinGames.byId('zzz')!;

  test('shipped lists load and round trip', () {
    for (final g in BuiltinGames.all) {
      expect(g.characters, isNotEmpty);
      final again = CharacterList.parse(
        CharacterList.encode(g.characters, gameId: g.id),
        gameId: g.id,
      );
      expect(
        again.map((c) => (c.id, c.allNames.join('|'))),
        g.characters.map((c) => (c.id, c.allNames.join('|'))),
      );
    }
  });

  test('bad files are refused', () {
    for (final bad in [
      'nonsense',
      '[]',
      '{"format": 2, "game": "zzz", "characters": []}',
      '{"format": 1, "game": "genshin", "characters": []}',
      '{"format": 1, "game": "zzz", "characters": [{"id": "a"}]}',
      '{"format": 1, "game": "zzz", "characters": '
          '[{"id": "a", "name": "A"}, {"id": "a", "name": "B"}]}',
    ]) {
      expect(
        () => CharacterList.parse(bad, gameId: 'zzz'),
        throwsFormatException,
        reason: bad,
      );
    }
  });

  test('own characters are added; same id replaces; known name gives way', () {
    final g = zzz.withCharacters([
      GameCharacter.named('New One'),
      const GameCharacter('ellen', 'Ellen', ['Shark Maid']),
      const GameCharacter('my_jane', 'JaneDoe'),
    ]);
    expect(g.characterById('new_one')?.name, 'New One');
    expect(g.characterNamed('sharkmaid')?.id, 'ellen');
    expect(g.characterById('my_jane'), isNull);
    expect(g.characters.length, zzz.characters.length + 1);
  });

  test('what can be a new character', () {
    expect(zzz.newCharacterProblem('New One'), isNull);
    for (final bad in [
      '',
      '星',
      'a/b',
      r'a\b',
      'what?',
      'DISABLED Foo',
      'jane DOE',
      'Ellen Joe',
    ]) {
      expect(zzz.newCharacterProblem(bad), isNotNull, reason: bad);
    }
  });

  test('unknown ids still get a readable name', () {
    expect(zzz.characterName('ellen'), 'Ellen');
    expect(zzz.characterName('new_one'), 'New One');
  });
}
