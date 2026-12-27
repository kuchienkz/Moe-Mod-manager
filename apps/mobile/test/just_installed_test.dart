import 'package:flutter_test/flutter_test.dart';
import 'package:moe_mobile/state/just_installed.dart';
import 'package:moe_protocol/moe_protocol.dart';

RemoteInstall _job(String id, RemoteInstallState state) => RemoteInstall(
  id: id,
  sourceId: 'gamebanana',
  itemId: id,
  title: 'Mod $id',
  state: state,
  modIds: state == RemoteInstallState.done ? ['m$id'] : const [],
);

LibrarySnapshot _snap(Map<String, List<RemoteInstall>> installs) =>
    LibrarySnapshot(
      rev: 1,
      games: {
        for (final MapEntry(:key, :value) in installs.entries)
          key: GameState(gameId: key, installs: value),
      },
    );

void main() {
  test('installs done before we looked are old news', () {
    final t = JustInstalledTracker();
    expect(
      t.update(
        _snap({
          'zzz': [_job('a', RemoteInstallState.done)],
        }),
      ),
      isEmpty,
    );
  });

  test('an install that finishes while we watch shows once', () {
    final t = JustInstalledTracker();
    t.update(
      _snap({
        'zzz': [_job('a', RemoteInstallState.downloading)],
      }),
    );
    final done = _snap({
      'zzz': [_job('a', RemoteInstallState.done)],
    });
    final fresh = t.update(done);
    expect(fresh.single.jobId, 'a');
    expect(fresh.single.title, 'Mod a');
    expect(fresh.single.modIds, ['ma']);
    expect(t.update(done), isEmpty);
  });

  test('several at once stack oldest first; failures do not show', () {
    final t = JustInstalledTracker();
    t.update(_snap({'zzz': const []}));
    final fresh = t.update(
      _snap({
        'zzz': [
          _job('c', RemoteInstallState.done),
          _job('b', RemoteInstallState.failed),
          _job('a', RemoteInstallState.done),
        ],
      }),
    );
    expect(fresh.map((j) => j.jobId), ['a', 'c']);
  });

  test('a game that shows up later starts from what it has', () {
    final t = JustInstalledTracker();
    t.update(_snap({'zzz': const []}));
    expect(
      t.update(
        _snap({
          'zzz': const [],
          'gi': [_job('a', RemoteInstallState.done)],
        }),
      ),
      isEmpty,
    );
  });
}
