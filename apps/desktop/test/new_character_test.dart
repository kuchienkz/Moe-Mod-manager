import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_desktop/state/game_library.dart';
import 'package:moe_desktop/state/master_folders.dart';
import 'package:moe_desktop/state/phone_commands.dart';
import 'package:moe_desktop/state/settings.dart';
import 'package:moe_desktop/ui/install_dialog.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:path/path.dart' as p;

final _phone = Provider<Future<List<CommandResult>> Function(List<Command>)>(
  (ref) =>
      (commands) => runPhoneCommands(ref, commands),
);

Future<void> main() async {
  await loadGamesFromDisk();
  MasterFoldersController.fetchEnabled = false;

  group('install', () {
    late Directory tmp;
    late File list;
    late ProviderContainer c;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('moe_character_test_');
      final app = Directory(p.join(tmp.path, 'app'))..createSync();
      final root = Directory(p.join(tmp.path, 'Mods'))..createSync();
      list = File(p.join(app.path, 'characters-zzz.json'));
      File(p.join(app.path, 'settings.json')).writeAsStringSync(
        jsonEncode({
          'modsRoots': {'zzz': root.path},
        }),
      );
      c = ProviderContainer(
        overrides: [appDataDirProvider.overrideWith((_) async => app)],
      );
      await c.read(settingsProvider.future);
      c.listen(gameLibraryProvider('zzz'), (_, _) {});
      while (c.read(gameLibraryProvider('zzz')).scannedAt == null) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });

    tearDown(() async {
      c.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await tmp.delete(recursive: true);
    });

    GameLibraryController lib() => c.read(gameLibraryProvider('zzz').notifier);

    Future<InstallPlan> plan(String name, String ini) async {
      final dir = Directory(p.join(tmp.path, 'in', name))
        ..createSync(recursive: true);
      File(p.join(dir.path, 'mod.ini')).writeAsStringSync(ini);
      return lib().prepareInstall(dir.path);
    }

    InstallChoice into(String name, {String parent = 'Characters/New One'}) =>
        InstallChoice(
          name: name,
          parent: parent,
          replace: false,
          includeRisky: false,
          enabled: true,
        );

    test(
      'adds the character, gives it the mod, and knows it next time',
      () async {
        // Every file name says Ellen; the user's word counts more.
        final a = await plan(
          'Ellen Maid',
          '[TextureOverrideEllenBody]\nhash = 11112222\n',
        );
        expect(a.characterId, 'ellen');
        final error = await lib().commitInstall(
          a,
          into('Ellen Maid'),
          newCharacter: GameCharacter.named('New One'),
        );
        expect(error, isNull);
        final s = c.read(gameLibraryProvider('zzz'));
        expect(s.mods.single.characterId, 'new_one');
        expect(c.read(gameProvider('zzz')).characterName('new_one'), 'New One');
        expect(
          CharacterList.parse(list.readAsStringSync(), gameId: 'zzz').single.id,
          'new_one',
        );

        final b = await plan(
          'NewOne Dress',
          '[TextureOverrideBody]\nhash = 33334444\n',
        );
        expect(b.characterId, 'new_one');
        expect(b.suggestedParent, 'Characters/New One');
        await lib().discardInstall(b);
      },
    );

    test(
      'edits to the list are picked up; the app\'s own saves are not',
      () async {
        final a = await plan(
          'Foo Dress',
          '[TextureOverrideBody]\nhash = 11112222\n',
        );
        final error = await lib().commitInstall(
          a,
          into('Foo Dress'),
          newCharacter: GameCharacter.named('New One'),
        );
        expect(error, isNull);
        // Let the Mods folder watcher finish its own rescan of the install.
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        DateTime? scanned() => c.read(gameLibraryProvider('zzz')).scannedAt;
        var last = scanned();

        // The app's way of saving, with the text it knows: no scan.
        final text = list.readAsStringSync();
        File('${list.path}.tmp')
          ..writeAsStringSync(text)
          ..renameSync(list.path);
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        expect(scanned(), last);

        Future<void> edited() async {
          final end = DateTime.now().add(const Duration(seconds: 10));
          while (scanned() == last) {
            if (DateTime.now().isAfter(end)) fail('No rescan after the edit.');
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          last = scanned();
        }

        String name() => c.read(gameProvider('zzz')).characterName('new_one');
        // Written in place.
        list.writeAsStringSync(text.replaceAll('New One', 'Renamed'));
        await edited();
        expect(name(), 'Renamed');
        // Renamed onto the file.
        File('${list.path}.edit')
          ..writeAsStringSync(text.replaceAll('New One', 'Again'))
          ..renameSync(list.path);
        await edited();
        expect(name(), 'Again');
        list.deleteSync();
        await edited();
        expect(c.read(gameLibraryProvider('zzz')).ownCharacters, isEmpty);
      },
    );

    test('a character folder picked over the suggestion is final', () async {
      LibraryMod mod(String name) => c
          .read(gameLibraryProvider('zzz'))
          .mods
          .firstWhere((m) => m.name == name);
      Future<void> install(String name, String ini, String? parent) async {
        final a = await plan(name, ini);
        final error = await lib().commitInstall(
          a,
          into(name, parent: parent ?? a.suggestedParent),
        );
        expect(error, isNull);
      }

      const lucy =
          '[TextureOverrideLucyBody]\nhash = 11112222\n'
          '[TextureOverrideLucyHair]\nhash = 33334444\n';
      await install('Lucy Maid', lucy, null);
      expect(mod('Lucy Maid').characterSource, isNot(CharacterSource.user));
      // Name, ini and hashes all say Lucy: 9 points against the folder's 6.
      await install('Lucy Outfit', lucy, 'Characters/Ellen');
      expect(mod('Lucy Outfit').characterId, 'ellen');
      expect(mod('Lucy Outfit').characterSource, CharacterSource.user);
      // A folder that names nobody leaves it to the files.
      await install('Lucy Dress', lucy, 'Stuff');
      expect(mod('Lucy Dress').characterId, 'lucy');

      // The picker says what "Detect automatically" would give.
      expect(lib().hasPickedCharacter(mod('Lucy Dress')), isFalse);
      await lib().setCharacter(mod('Lucy Dress'), unassignedOverride);
      expect(mod('Lucy Dress').characterId, isNull);
      expect(lib().hasPickedCharacter(mod('Lucy Dress')), isTrue);
      expect(lib().detectedCharacter(mod('Lucy Dress')), 'lucy');
      await lib().setCharacter(mod('Lucy Dress'), null);
      expect(mod('Lucy Dress').characterId, 'lucy');
    });

    test('added for a mod that is in already; others follow', () async {
      Future<void> install(String name) async {
        final a = await plan(name, '[TextureOverrideBody]\nhash = 11112222\n');
        expect(await lib().commitInstall(a, into(name, parent: '')), isNull);
      }

      LibraryMod mod(String name) => c
          .read(gameLibraryProvider('zzz'))
          .mods
          .firstWhere((m) => m.name == name);
      await install('Foo Dress');
      await install('NewOne Dress');
      expect(mod('NewOne Dress').characterId, isNull);

      final added = await lib().addCharacter(GameCharacter.named('New One'));
      expect(added.error, isNull);
      expect(c.read(gameProvider('zzz')).characterName('new_one'), 'New One');
      // Its name says so.
      expect(mod('NewOne Dress').characterId, 'new_one');
      expect(mod('Foo Dress').characterId, isNull);
      await lib().setCharacter(mod('Foo Dress'), added.character!.id);
      expect(mod('Foo Dress').characterId, 'new_one');

      // Once is enough.
      final again = await lib().addCharacter(GameCharacter.named('new one'));
      expect(again.character?.name, 'New One');
      List<GameCharacter> saved() =>
          CharacterList.parse(list.readAsStringSync(), gameId: 'zzz');
      expect(saved(), hasLength(1));

      await lib().rescan();
      expect(mod('Foo Dress').characterId, 'new_one');
      expect(mod('NewOne Dress').characterId, 'new_one');
    });

    test('the phone sets a character', () async {
      final a = await plan(
        'Lucy Dress',
        '[TextureOverrideBody]\nhash = 11112222\n',
      );
      await lib().commitInstall(a, into('Lucy Dress', parent: ''));
      LibraryMod mod() => c.read(gameLibraryProvider('zzz')).mods.single;
      Future<CommandResult> set({String? to, String? name, String? id}) async =>
          (await c.read(_phone)([
            SetCharacter(
              cmdId: 'x',
              createdAt: DateTime.now(),
              gameId: 'zzz',
              modId: id ?? mod().id,
              character: to,
              newCharacter: name,
            ),
          ])).single;

      expect((await set(to: 'ellen')).status, CommandStatus.applied);
      expect(mod().characterId, 'ellen');
      expect((await set(to: unassignedOverride)).isDone, isTrue);
      expect(mod().characterId, isNull);
      expect(mod().toSummary().characterPicked, isTrue);
      expect((await set()).isDone, isTrue);
      expect(mod().characterId, 'lucy');
      expect(mod().toSummary().characterPicked, isFalse);

      expect((await set(name: 'New One')).isDone, isTrue);
      expect(mod().characterId, 'new_one');
      expect(c.read(gameProvider('zzz')).characterName('new_one'), 'New One');
      // One the PC has by now.
      expect((await set(name: 'ellen joe')).isDone, isTrue);
      expect(mod().characterId, 'ellen');

      expect((await set(to: 'nobody')).status, CommandStatus.rejected);
      expect((await set(name: 'a/b')).status, CommandStatus.rejected);
      expect((await set(to: 'lucy', id: '?')).status, CommandStatus.rejected);
      expect(mod().characterId, 'ellen');
      list.writeAsStringSync('{oops');
      expect((await set(name: 'Two')).status, CommandStatus.failed);
      expect(list.readAsStringSync(), '{oops');
    });

    test('a broken list is reported and not overwritten', () async {
      list.writeAsStringSync('{oops');
      await lib().rescan();
      expect(
        c.read(gameLibraryProvider('zzz')).issues.single.path,
        endsWith('characters-zzz.json'),
      );
      final a = await plan('X', '[TextureOverrideX]\nhash = 11112222\n');
      final error = await lib().commitInstall(
        a,
        into('X'),
        newCharacter: GameCharacter.named('New One'),
      );
      expect(error, isNotNull);
      expect(list.readAsStringSync(), '{oops');
      await lib().discardInstall(a);

      final added = await lib().addCharacter(GameCharacter.named('New One'));
      expect(added.character, isNull);
      expect(added.error, isNotNull);
      expect(list.readAsStringSync(), '{oops');
    });
  });

  testWidgets('dialog: New character… selects its folder', (tester) async {
    GameCharacter? made;
    InstallChoice? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showInstallDialog(
              context,
              game: BuiltinGames.byId('zzz')!,
              plan: const InstallPlan(
                id: 'x',
                source: 'x.zip',
                suggestedName: 'X',
                suggestedParent: '',
                mods: [],
                characterId: null,
                replaces: null,
                riskyFiles: [],
                unusualRunLines: [],
                clashesWith: [],
                fileCount: 1,
                totalBytes: 1,
              ),
              library: const [],
              onInstall: (choice, cover, character) async {
                chosen = choice;
                made = character;
                return null;
              },
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mods folder (top)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New character…').last);
    await tester.pumpAndSettle();

    final name = find.widgetWithText(TextField, 'Name');
    await tester.enterText(name, 'ellen joe');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Already in the list: Ellen.'), findsOneWidget);

    await tester.enterText(name, 'New One');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Characters / New One'), findsOneWidget);
    await tester.tap(find.text('Install'));
    await tester.pumpAndSettle();
    expect(chosen?.parent, 'Characters/New One');
    expect(made?.id, 'new_one');
  });
}
