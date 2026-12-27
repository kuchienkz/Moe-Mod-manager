import 'dart:convert';

import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:test/test.dart';

void main() {
  setUpAll(loadGamesFromDisk);

  test('survives JSON', () {
    final a = const ThemeChoice(
      shade: ThemeShade.system,
      tint: BackgroundTint.plum,
    ).withAccent('zzz', 0x00FF0A);
    final json = jsonDecode(jsonEncode(a.toJson())) as Map;
    expect(json['accents'], {'zzz': '#00FF0A'});
    final b = ThemeChoice.fromJson(json);
    expect(b, a);
    expect(b.hashCode, a.hashCode);
    expect(b, isNot(a.withAccent('zzz', 1)));
    expect(b, isNot(a.withAccent('genshin', 1)));
  });

  test('anything unknown falls back to the default', () {
    for (final bad in [null, 3, 'x', <String, Object?>{}]) {
      expect(ThemeChoice.fromJson(bad), const ThemeChoice());
    }
    expect(
      ThemeChoice.fromJson({
        'shade': 'neon',
        'tint': 7,
        'accents': {'zzz': 'pink', 'genshin': '3fb57f', 'x': 5},
      }),
      const ThemeChoice(accents: {'genshin': 0x3FB57F}),
    );
  });

  test('accent: the user, then the game, then the app', () {
    const c = ThemeChoice(accents: {'zzz': 1});
    expect(c.accentFor('zzz', 2), 1);
    expect(c.accentFor('genshin', 2), 2);
    expect(c.accentFor('new', null), ThemeChoice.defaultAccent);
    expect(c.accentFor(null, null), ThemeChoice.defaultAccent);
  });

  test('every shipped game has its own accent', () {
    final accents = [for (final g in BuiltinGames.all) g.accent];
    expect(accents, everyElement(isNotNull));
    expect(accents.toSet(), hasLength(accents.length));
    final g = BuiltinGames.byId('zzz')!;
    expect(g.withCharacters([GameCharacter.named('Someone')]).accent, g.accent);
  });
}
