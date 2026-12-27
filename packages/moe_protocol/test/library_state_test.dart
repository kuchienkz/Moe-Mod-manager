import 'dart:convert';

import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:test/test.dart';

ModSummary m(String id, {bool on = true}) => ModSummary(
  id: id,
  gameId: 'g',
  name: id,
  relativePath: id,
  enabled: on,
  rev: 1,
);

LibrarySnapshot snap(int rev, Map<String, List<ModSummary>> games) =>
    LibrarySnapshot(
      rev: rev,
      games: {
        for (final e in games.entries)
          e.key: GameState(gameId: e.key, mods: e.value),
      },
    );

void main() {
  test('diff then apply gives the new state, through JSON', () {
    final old = snap(1, {
      'g': [m('a'), m('b'), m('c')],
      'gone': [m('x')],
    });
    final next = snap(2, {
      'g': [m('c'), m('a', on: false), m('d')],
    });
    final patch = next.diffFrom(old)!;
    final wire = LibraryPatch.fromJson(
      jsonDecode(jsonEncode(patch.toJson())) as Map<String, Object?>,
    );
    final applied = old.apply(wire);
    expect(applied.rev, 2);
    expect(applied.games.keys, ['g']);
    expect(applied.games['g']!.mods.map((x) => (x.id, x.enabled)), [
      ('c', true),
      ('a', false),
      ('d', true),
    ]);
    // Only what changed is sent.
    expect(wire.games.single.upsert.map((x) => x.id), ['a', 'd']);
    expect(wire.games.single.remove, ['b']);
  });

  test('no change gives no patch; a gap is refused', () {
    final a = snap(1, {
      'g': [m('a')],
    });
    expect(
      snap(2, {
        'g': [m('a')],
      }).diffFrom(a),
      isNull,
    );
    expect(
      () => a.apply(const LibraryPatch(fromRev: 5, toRev: 6)),
      throwsStateError,
    );
  });

  test('characters travel in snapshots and only change when changed', () {
    LibrarySnapshot at(int rev, List<GameCharacter> characters) =>
        LibrarySnapshot(
          rev: rev,
          games: {'g': GameState(gameId: 'g', characters: characters)},
        );
    const own = GameCharacter('new_one', 'New ONE', ['Neo']);
    final old = at(1, const []);
    final next = at(2, const [own]);
    final wire = LibraryPatch.fromJson(
      jsonDecode(jsonEncode(next.diffFrom(old)!.toJson()))
          as Map<String, Object?>,
    );
    expect(old.apply(wire).games['g']!.characters.single.name, 'New ONE');
    expect(at(3, const [own]).diffFrom(next), isNull);
    // Removing the last one is a change too.
    final gone = at(4, const []).diffFrom(next)!;
    expect(next.apply(gone).games['g']!.characters, isEmpty);

    final round = LibrarySnapshot.fromJson(
      jsonDecode(jsonEncode(next.toJson())) as Map<String, Object?>,
    );
    expect(round.games['g']!.characters.single.aliases, ['Neo']);
    // A PC that does not send the list.
    expect(
      GameState.fromJson(const {'gameId': 'g', 'mods': <Object?>[]}).characters,
      isEmpty,
    );
  });

  test('profiles travel in snapshots and only change when changed', () {
    const p1 = ProfileSummary(id: 'p1', name: 'Summer', modCount: 3);
    final old = LibrarySnapshot(
      rev: 1,
      games: {
        'g': GameState(gameId: 'g', mods: [m('a')]),
      },
    );
    final next = LibrarySnapshot(
      rev: 2,
      games: {
        'g': GameState(gameId: 'g', mods: [m('a')], profiles: [p1]),
      },
    );
    final patch = LibraryPatch.fromJson(
      jsonDecode(jsonEncode(next.diffFrom(old)!.toJson()))
          as Map<String, Object?>,
    );
    expect(patch.games.single.upsert, isEmpty);
    final applied = old.apply(patch);
    expect(applied.games['g']!.profiles.single.name, 'Summer');
    final same = LibrarySnapshot(rev: 3, games: next.games);
    expect(same.diffFrom(next), isNull);
    final round = LibrarySnapshot.fromJson(
      jsonDecode(jsonEncode(next.toJson())) as Map<String, Object?>,
    );
    expect(round.games['g']!.profiles.single.modCount, 3);
  });

  test('installs and mod sources travel and patch', () {
    final linked = ModSummary(
      id: 'a',
      gameId: 'g',
      name: 'a',
      relativePath: 'a',
      enabled: true,
      rev: 1,
      source: const SourceLink(sourceId: 'gamebanana', itemId: '5'),
      hasUpdate: true,
    );
    const job = RemoteInstall(
      id: 'c1',
      sourceId: 'gamebanana',
      itemId: '5',
      title: 'Corin',
      state: RemoteInstallState.downloading,
      progress: 40,
    );
    final old = LibrarySnapshot(
      rev: 1,
      games: {
        'g': GameState(gameId: 'g', mods: [linked]),
      },
    );
    final next = LibrarySnapshot(
      rev: 2,
      games: {
        'g': GameState(gameId: 'g', mods: [linked], installs: const [job]),
      },
    );
    final patch = next.diffFrom(old)!;
    expect(patch.games.single.upsert, isEmpty);
    final wire = LibraryPatch.fromJson(
      jsonDecode(jsonEncode(patch.toJson())) as Map<String, Object?>,
    );
    final g = old.apply(wire).games['g']!;
    expect(g.installs.single.toJson(), job.toJson());
    expect(g.mods.single.source?.itemId, '5');
    expect(g.mods.single.hasUpdate, isTrue);
  });

  test('a finished install carries the ids of the mods it put in', () {
    const done = RemoteInstall(
      id: 'c1',
      sourceId: 'gamebanana',
      itemId: '5',
      title: 'Corin',
      state: RemoteInstallState.done,
      modIds: ['m1', 'm2'],
    );
    final back = RemoteInstall.fromJson(
      jsonDecode(jsonEncode(done.toJson())) as Map<String, Object?>,
    );
    expect(back.modIds, ['m1', 'm2']);
    // An older PC sends none.
    final old = Map.of(done.toJson())..remove('modIds');
    expect(RemoteInstall.fromJson(old).modIds, isEmpty);
  });

  test('a queued install says so; a live one does not', () {
    final live = InstallFromSource(
      cmdId: 'c',
      createdAt: DateTime.utc(2026),
      gameId: 'zzz',
      sourceId: 'gamebanana',
      itemId: '5',
    );
    Command trip(Command c) => Command.fromJson(
      jsonDecode(jsonEncode(c.toJson())) as Map<String, Object?>,
    );
    expect((trip(live) as InstallFromSource).queued, isFalse);
    expect(live.toJson()['args'], isNot(contains('queued')));
    final q = trip(live.asQueued()) as InstallFromSource;
    expect((q.queued, q.cmdId, q.itemId), (true, 'c', '5'));
  });

  test('the download list travels in patches; commands round-trip', () {
    final queued = DownloadInfo(
      id: 'c1',
      origin: DownloadOrigin.phone,
      title: 'Corin',
      sourceId: 'gamebanana',
      itemId: '5',
      status: DownloadStatus.downloading,
      at: DateTime.utc(2026, 12, 18, 10),
      fileName: 'corin.zip',
      progress: 40,
    );
    final done = DownloadInfo(
      id: 'd1',
      origin: DownloadOrigin.pc,
      title: 'Ellen',
      sourceId: 'gamebanana',
      itemId: '6',
      status: DownloadStatus.done,
      at: DateTime.utc(2026, 12, 17),
      message: 'Installed as Ellen.',
    );
    const before = GameState(gameId: 'g');
    final after = GameState(gameId: 'g', downloads: [queued, done]);
    final patch = after.diffFrom(before);
    expect(patch.isEmpty, isFalse);
    final wire = GamePatch.fromJson(
      jsonDecode(jsonEncode(patch.toJson())) as Map<String, Object?>,
    );
    final got = before.apply(wire).downloads;
    expect(got.map((d) => d.toJson()), [queued.toJson(), done.toJson()]);
    expect(got.first.status.active, isTrue);
    expect(got.last.status.active, isFalse);
    expect(after.diffFrom(after).isEmpty, isTrue);
    // A snapshot from an older PC has none.
    expect(GameState.fromJson(before.toJson()).downloads, isEmpty);

    Command trip(Command c) => Command.fromJson(
      jsonDecode(jsonEncode(c.toJson())) as Map<String, Object?>,
    );
    final retry = trip(
      RetryDownload(
        cmdId: 'r',
        createdAt: DateTime.utc(2026),
        gameId: 'g',
        downloadId: 'c1',
      ),
    ) as RetryDownload;
    expect(
      (retry.gameId, retry.downloadId, retry.deferrable),
      ('g', 'c1', false),
    );
    final clear = trip(
      ClearDownloads(cmdId: 'x', createdAt: DateTime.utc(2026), gameId: 'g'),
    ) as ClearDownloads;
    expect(clear.gameId, 'g');
  });

  test('running flag travels in patches', () {
    const off = GameState(gameId: 'g');
    const on = GameState(gameId: 'g', running: true);
    final patch = on.diffFrom(off);
    expect(patch.isEmpty, isFalse);
    final wire = GamePatch.fromJson(
      jsonDecode(jsonEncode(patch.toJson())) as Map<String, Object?>,
    );
    expect(off.apply(wire).running, isTrue);
    expect(on.diffFrom(on).isEmpty, isTrue);
    expect(on.apply(const GamePatch(gameId: 'g')).running, isTrue);
    expect(off.diffFrom(on).running, isFalse);
  });

  test('the colors of the PC travel, alone or with changes', () {
    LibrarySnapshot at(int rev, ThemeChoice? theme) =>
        LibrarySnapshot(rev: rev, games: const {}, theme: theme);
    LibraryPatch wire(LibraryPatch p) => LibraryPatch.fromJson(
      jsonDecode(jsonEncode(p.toJson())) as Map<String, Object?>,
    );
    const plum = ThemeChoice(tint: BackgroundTint.plum, accents: {'g': 5});

    final patch = wire(at(2, plum).diffFrom(at(1, const ThemeChoice()))!);
    expect(at(1, const ThemeChoice()).apply(patch).theme, plum);
    expect(at(3, plum).diffFrom(at(2, plum)), isNull);

    // Another change leaves them alone.
    final other = LibrarySnapshot(
      rev: 3,
      games: const {'g': GameState(gameId: 'g')},
      theme: plum,
    ).diffFrom(at(2, plum));
    expect(other, isNull, reason: 'an empty new game is no change');
    final more = wire(
      snap(3, {
        'g': [m('a')],
      }).diffFrom(at(2, null))!,
    );
    expect(more.theme, isNull);
    expect(at(2, plum).apply(more).theme, plum);

    // Snapshots carry them too; an older PC sends none.
    LibrarySnapshot again(LibrarySnapshot s) => LibrarySnapshot.fromJson(
      jsonDecode(jsonEncode(s.toJson())) as Map<String, Object?>,
    );
    expect(again(at(1, plum)).theme, plum);
    expect(again(at(1, null)).theme, isNull);
  });
}
