import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:test/test.dart';

Future<void> main() async {
  await loadGamesFromDisk();
  test('bundled list: one Characters folder per character', () {
    final m = MasterFolders.bundled(BuiltinGames.byId('zzz')!);
    expect(m.folders.length, BuiltinGames.byId('zzz')!.characters.length);
    expect(m.homes['ellen'], 'Characters/Ellen');
  });

  test('JSON round trip, merge prefers the fetched entry', () {
    final bundled = MasterFolders.bundled(BuiltinGames.byId('zzz')!);
    final fetched = MasterFolders.fromJson({
      'format': 1,
      'game': 'zzz',
      'updated': '2026-12-13',
      'folders': [
        {'id': 'ellen', 'path': 'characters/ellen', 'character': 'ellen'},
        {
          'id': 'new_one',
          'path': r'Characters\New One ',
          'character': 'new_one',
        },
        {'id': 'bangboo', 'path': 'Bangboo'},
      ],
    }, gameId: 'zzz');
    expect(fetched.paths, [
      'characters/ellen',
      'Characters/New One',
      'Bangboo',
    ]);
    final merged = bundled.merge(fetched);
    expect(merged.homes['ellen'], 'characters/ellen');
    expect(merged.homes['new_one'], 'Characters/New One');
    expect(merged.paths, contains('Bangboo'));
    expect(merged.updated, '2026-12-13');
    final again = MasterFolders.fromJson(merged.toJson(), gameId: 'zzz');
    expect(again.paths, merged.paths);
  });

  test('unsafe or foreign lists are refused', () {
    Map<String, Object?> list(String path, {String game = 'zzz'}) => {
      'format': 1,
      'game': game,
      'folders': [
        {'id': 'x', 'path': path},
      ],
    };
    for (final bad in ['../x', 'C:/x', 'a/../b', 'a?b', '', 'x.']) {
      expect(
        () => MasterFolders.fromJson(list(bad), gameId: 'zzz'),
        throwsFormatException,
        reason: bad,
      );
    }
    expect(
      () => MasterFolders.fromJson(list('A', game: 'genshin'), gameId: 'zzz'),
      throwsFormatException,
    );
    expect(
      () => MasterFolders.fromJson({'format': 9, 'game': 'zzz'}, gameId: 'zzz'),
      throwsFormatException,
    );
  });

  test('ids must be there and unique', () {
    for (final folders in [
      [
        {'path': 'A'},
      ],
      [
        {'id': 'a', 'path': 'A'},
        {'id': 'a', 'path': 'B'},
      ],
      [
        {'id': 'a', 'path': 'A'},
        {'id': 'b', 'path': 'a'},
      ],
    ]) {
      expect(
        () => MasterFolders.fromJson({
          'format': 1,
          'game': 'zzz',
          'folders': folders,
        }, gameId: 'zzz'),
        throwsFormatException,
      );
    }
  });

  test('changes since the applied list: renames and removals by id', () {
    const now = MasterFolders(
      gameId: 'zzz',
      folders: [
        MasterFolder('ellen', 'Characters/Ellen Joe'),
        MasterFolder('lycaon', 'Characters/Lycaon'),
        MasterFolder('new', 'Characters/New'),
      ],
    );
    final c = now.changesSince({
      'ellen': 'Characters/Ellen',
      'lycaon': 'Characters/Lycaon',
      'gone': 'Characters/Gone',
    });
    expect(c.renames.single, (
      id: 'ellen',
      from: 'Characters/Ellen',
      to: 'Characters/Ellen Joe',
    ));
    expect(c.removed.single, (id: 'gone', path: 'Characters/Gone'));
    expect(now.changesSince(now.byId).isEmpty, isTrue);
  });
}
