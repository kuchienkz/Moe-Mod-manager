import 'package:flutter_test/flutter_test.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_mobile/state/link.dart';
import 'package:moe_protocol/moe_protocol.dart';

Future<void> main() async {
  await loadGamesFromDisk();

  test("the PC's character list wins; without one the app's own is used", () {
    const state = GameState(
      gameId: 'zzz',
      characters: [GameCharacter('new_one', 'New ONE')],
    );
    expect(gameFrom('zzz', state)!.characterName('new_one'), 'New ONE');
    const old = GameState(gameId: 'zzz');
    expect(gameFrom('zzz', old)!.characterById('ellen')?.name, 'Ellen');
    expect(gameFrom('nope', null), isNull);
  });
}
