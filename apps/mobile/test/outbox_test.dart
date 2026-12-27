import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moe_mobile/platform/store_io.dart';
import 'package:moe_mobile/state/outbox.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:path/path.dart' as p;

SetModEnabled _set(String id, String mod, bool on) => SetModEnabled(
  cmdId: id,
  createdAt: DateTime.now(),
  gameId: 'zzz',
  modId: mod,
  enabled: on,
);

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('outbox_'));
  tearDown(() => tmp.delete(recursive: true));

  test('saves, loads, coalesces; another PC sees nothing', () async {
    final store = FileStore(tmp);
    final box = await Outbox.load(store, 'outbox.json', 'pc1');
    await box.put(_set('1', 'a', false), pcState: true);
    await box.put(_set('2', 'b', true), pcState: false);
    await box.put(_set('3', 'a', true), pcState: true); // Back: dropped.
    await box.put(_set('4', 'c', false), pcState: true);
    await box.removeIds(['4']);
    expect(box.items.map((i) => i.cmd.cmdId), ['2']);

    final again = await Outbox.load(store, 'outbox.json', 'pc1');
    expect(again.items.single.cmd.modId, 'b');
    expect(again.items.single.cmd.enabled, isTrue);
    expect((await Outbox.load(store, 'outbox.json', 'pc2')).isEmpty, isTrue);
    expect(File(p.join(tmp.path, 'outbox.json')).existsSync(), isTrue);
  });

  test('installs wait too: saved, one per mod page, cancelled', () async {
    InstallFromSource install(String id, String item, {String? file}) =>
        InstallFromSource(
          cmdId: id,
          createdAt: DateTime.now(),
          gameId: 'zzz',
          sourceId: 'gamebanana',
          itemId: item,
          fileId: file,
          title: 'Mod $item',
          folder: 'Characters/Ellen',
          queued: true,
        );
    final store = FileStore(tmp);
    final box = await Outbox.load(store, 'outbox.json', 'pc1');
    await box.put(_set('s', 'a', false), pcState: true);
    await box.putInstall(install('1', '42', file: 'old'));
    await box.putInstall(install('2', '7'));
    await box.putInstall(install('3', '42', file: 'new')); // Same page.
    expect(box.length, 3);
    expect(box.installs.map((i) => i.cmd.cmdId), ['2', '3']);
    expect(box.installFor('zzz', 'gamebanana', '42')?.cmd.fileId, 'new');

    final again = await Outbox.load(store, 'outbox.json', 'pc1');
    expect(again.items.single.cmd.modId, 'a');
    final i = again.installs.last.cmd;
    expect(
      (i.itemId, i.fileId, i.folder, i.queued),
      ('42', 'new', 'Characters/Ellen', true),
    );
    await again.removeIds(['2']);
    expect(again.installs.map((i) => i.cmd.cmdId), ['3']);
    await again.clear();
    expect(again.isEmpty, isTrue);
  });

  test('a broken file loads empty', () async {
    final file = File(p.join(tmp.path, 'outbox.json'));
    await file.writeAsString('{not json');
    final store = FileStore(tmp);
    expect((await Outbox.load(store, 'outbox.json', 'pc1')).isEmpty, isTrue);
  });
}
