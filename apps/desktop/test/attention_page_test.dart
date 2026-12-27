import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_desktop/state/attention.dart';
import 'package:moe_desktop/state/game_library.dart';
import 'package:moe_desktop/state/phone_commands.dart';
import 'package:moe_desktop/state/settings.dart';
import 'package:moe_desktop/state/viewed_game.dart';
import 'package:moe_desktop/ui/attention_page.dart';
import 'package:moe_protocol/moe_protocol.dart';

final _phone = Provider<Future<List<CommandResult>> Function(List<Command>)>(
  (ref) =>
      (commands) => runPhoneCommands(ref, commands),
);

Future<void> main() async {
  await loadGamesFromDisk();
  final zzz = BuiltinGames.byId('zzz')!;

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(done(), isTrue);
  }

  /// [mods]: folder to the text of its ini.
  Future<(ProviderContainer, Directory)> open(
    WidgetTester tester,
    Map<String, String> mods,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tmp = (await tester.runAsync(() async {
      final tmp = await Directory.systemTemp.createTemp('moe_attention_');
      for (final MapEntry(key: name, value: ini) in mods.entries) {
        final dir = Directory('${tmp.path}/Mods/$name');
        await dir.create(recursive: true);
        await File('${dir.path}/mod.ini').writeAsString(ini);
      }
      await File('${tmp.path}/settings.json').writeAsString(
        jsonEncode({
          'modsRoots': {'zzz': '${tmp.path}/Mods'},
        }),
      );
      return tmp;
    }))!;
    final c = ProviderContainer(
      overrides: [appDataDirProvider.overrideWith((_) async => tmp)],
    );
    // The folder watcher lets go of the folder a moment after dispose.
    addTearDown(
      () => tester.runAsync(() async {
        for (var i = 0; ; i++) {
          try {
            await tmp.delete(recursive: true);
            return;
          } on FileSystemException {
            if (i == 20) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        }
      }),
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(home: AttentionPage(game: zzz)),
      ),
    );
    await until(tester, () => c.read(attentionProvider('zzz')).isNotEmpty);
    await tester.pump();
    return (c, tmp);
  }

  Future<void> close(WidgetTester tester) async {
    // Let file work finish, or its open files keep the folder in use.
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  }

  const clash = {
    'Coat': '[TextureOverrideBody]\nhash = 11111111\nhandling = skip\n',
    'Dress': '[TextureOverrideBody]\nhash = 11111111\nrun = CommandListA\n',
  };
  const copies = {
    'Coat': '[TextureOverrideBody]\nhash = 11111111\n',
    'DISABLED_Other': '[TextureOverrideBody]\nhash = 11111111\n',
  };

  testWidgets('conflict: keeping one turns the other off', (tester) async {
    final (c, tmp) = await open(tester, clash);
    expect(find.text('Conflict'), findsOneWidget);
    await tester.tap(find.text('Keep Coat'));
    await until(tester, () => c.read(attentionProvider('zzz')).isEmpty);
    await tester.pump();
    expect(find.text('All good'), findsOneWidget);
    expect(Directory('${tmp.path}/Mods/Coat').existsSync(), isTrue);
    expect(Directory('${tmp.path}/Mods/Dress').existsSync(), isFalse);
    await close(tester);
  });

  testWidgets('duplicates: Keep both hides them, also after a rescan', (
    tester,
  ) async {
    final (c, tmp) = await open(tester, copies);
    expect(find.text('Duplicate'), findsOneWidget);
    await tester.tap(find.text('Keep both'));
    await until(tester, () => c.read(attentionProvider('zzz')).isEmpty);
    final rescan = c.read(gameLibraryProvider('zzz').notifier).rescan();
    var done = false;
    rescan.whenComplete(() => done = true);
    await until(tester, () => done);
    await tester.pump(const Duration(seconds: 1));
    expect(c.read(gameLibraryProvider('zzz')).mods, hasLength(2));
    expect(c.read(attentionProvider('zzz')), isEmpty);
    expect(Directory('${tmp.path}/Mods').listSync(), hasLength(2));
    await close(tester);
  });

  testWidgets('the phone can allow a conflict, but not for unknown mods', (
    tester,
  ) async {
    final (c, _) = await open(tester, clash);
    KeepMods keep(List<String> ids) => KeepMods(
      cmdId: ids.join(),
      createdAt: DateTime.now(),
      gameId: 'zzz',
      duplicates: false,
      modIds: ids,
    );
    final ids = [for (final m in c.read(gameLibraryProvider('zzz')).mods) m.id];
    List<CommandResult>? results;
    c
        .read(_phone)([
          keep([ids.first, 'nope']),
          keep(ids),
        ])
        .then((r) => results = r);
    await until(tester, () => results != null);
    expect(results!.map((r) => r.status), [
      CommandStatus.rejected,
      CommandStatus.applied,
    ]);
    expect(c.read(attentionProvider('zzz')), isEmpty);
    await close(tester);
  });

  test('starts on the last game, else on the first that is set up', () async {
    final tmp = await Directory.systemTemp.createTemp('moe_last_game_');
    addTearDown(() => tmp.delete(recursive: true));
    Future<String?> first(Map<String, Object?> settings) async {
      await File('${tmp.path}/settings.json')
          .writeAsString(jsonEncode(settings));
      final c = ProviderContainer(
        overrides: [appDataDirProvider.overrideWith((_) async => tmp)],
      );
      addTearDown(c.dispose);
      await c.read(settingsProvider.future);
      return c.read(viewedGameProvider);
    }

    final roots = {'zzz': tmp.path};
    expect(await first({'modsRoots': roots}), 'zzz');
    expect(await first({'modsRoots': roots, 'lastGame': 'genshin'}), 'genshin');
    expect(await first({'modsRoots': roots, 'lastGame': 'gone'}), 'zzz');
  });
}
