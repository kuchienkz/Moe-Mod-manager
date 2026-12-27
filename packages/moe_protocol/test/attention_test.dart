import 'dart:convert';

import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:test/test.dart';

ModSummary _mod(
  String id, {
  String? character,
  bool on = true,
  bool hasUpdate = false,
}) => ModSummary(
  id: id,
  gameId: 'g',
  name: 'Mod $id',
  relativePath: 'x/$id',
  characterId: character,
  enabled: on,
  hasUpdate: hasUpdate,
  rev: 1,
);

DownloadInfo _download(String id, DownloadStatus status, {String? message}) =>
    DownloadInfo(
      id: id,
      origin: DownloadOrigin.phone,
      title: 'Download $id',
      sourceId: 's',
      itemId: id,
      status: status,
      at: DateTime.utc(2026),
      message: message,
    );

List<Attention> _list(GameState s) =>
    attentionOf(s, characterName: (id) => id.toUpperCase());

void main() {
  test('conflicts, installs, updates, then duplicates', () {
    final items = _list(
      GameState(
        gameId: 'g',
        mods: [
          _mod('a', character: 'ellen'),
          _mod('b', character: 'ellen', hasUpdate: true),
          _mod('c', character: 'jane'),
          _mod('d', on: false),
        ],
        conflicts: const [('a', 'b'), ('b', 'c'), ('a', 'gone')],
        duplicates: const [
          (kind: 'version', modIds: ['c', 'd']),
          (kind: 'exact', modIds: ['a', 'gone']),
        ],
        downloads: [
          _download('1', DownloadStatus.downloading),
          _download('2', DownloadStatus.waiting, message: 'Look at this.'),
          _download('3', DownloadStatus.ready),
          _download('4', DownloadStatus.failed),
          _download('5', DownloadStatus.done),
        ],
      ),
    );
    expect(items.map((i) => i.key), [
      'conflict a b',
      'conflict b c',
      'install 2',
      'install 3',
      'update b',
      'duplicate c d',
    ]);
    expect(items[0].text, startsWith('Both change ELLEN,'));
    expect(items[1].text, startsWith('Both replace the same parts'));
    expect(items[2].text, 'Look at this.');
    expect(items[3].text, startsWith('Sent from your phone.'));
    // Versions: only the user knows which one can go.
    expect((items[5] as DuplicateAttention).spare, isNull);
  });

  test('copies that clash are listed once, as duplicates', () {
    GameState state(String kind) => GameState(
      gameId: 'g',
      mods: [_mod('a'), _mod('b')],
      conflicts: const [('a', 'b')],
      duplicates: [
        (kind: kind, modIds: const ['a', 'b']),
      ],
    );
    expect(_list(state('exact')).single, isA<DuplicateAttention>());
    expect(_list(state('version')).map((i) => i.kind), [
      'Conflict',
      'Duplicate',
    ]);
  });

  test('the spare copy is one that is off, else the last', () {
    DuplicateAttention copies(List<bool> on) => DuplicateAttention([
      for (final (i, v) in on.indexed) _mod('$i', on: v),
    ], exact: true);
    expect(copies([false, true]).spare!.id, '0');
    expect(copies([true, true]).spare!.id, '1');
    expect(copies([true, true]).title, 'Mod 0, twice');
    expect(copies([true, true, true]).title, 'Mod 0, 3 times');
  });

  test('answers travel as commands, and never wait in the outbox', () {
    Command trip(Command c) => Command.fromJson(
      jsonDecode(jsonEncode(c.toJson())) as Map<String, Object?>,
    );
    final keep = trip(
      KeepMods(
        cmdId: 'k',
        createdAt: DateTime.utc(2026),
        gameId: 'g',
        duplicates: true,
        modIds: const ['a', 'b'],
      ),
    ) as KeepMods;
    expect((keep.gameId, keep.duplicates, keep.deferrable), ('g', true, false));
    expect(keep.modIds, ['a', 'b']);
    final discard = trip(
      DiscardInstall(
        cmdId: 'd',
        createdAt: DateTime.utc(2026),
        gameId: 'g',
        downloadId: '2',
      ),
    ) as DiscardInstall;
    expect(
      (discard.gameId, discard.downloadId, discard.deferrable),
      ('g', '2', false),
    );
  });
}
