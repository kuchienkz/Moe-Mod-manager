import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';

LibraryMod _mod({String? character, CharacterSource? source}) => LibraryMod(
  id: 'm',
  gameId: 'zzz',
  folderName: 'Video Hoodie',
  relativePath: 'Video Hoodie',
  absolutePath: '/x/m',
  iniFiles: const ['mod.ini'],
  hashes: const {},
  overrideSections: const [],
  conflictKeys: const {},
  keyBindings: const [],
  characterId: character,
  characterSource: source,
);

Finder findIcon(MoeIconData icon) =>
    find.byWidgetPredicate((w) => w is MoeIcon && w.icon == icon);

Future<void> main() async {
  await loadGamesFromDisk();
  final zzz = BuiltinGames.byId('zzz')!;

  /// Opens the picker; the list gets its answer.
  Future<List<String?>> open(
    WidgetTester tester,
    LibraryMod mod, {
    bool byUser = false,
    String? detected,
    Size size = const Size(1200, 800),
    double textScale = 1,
    AddCharacter? add,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final answers = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answers.add(
              await showCharacterPicker(
                context,
                game: zzz,
                modName: mod.name,
                current: mod.characterId,
                byUser: byUser,
                add: add ?? (c) async => (character: c, error: null),
                detected: detected,
                picture: (id) =>
                    id == 'belle' ? (_) => const Text('belle picture') : null,
              ),
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    return answers;
  }

  testWidgets('opens at the mod\'s character; a search finds others', (
    tester,
  ) async {
    // Far down the list.
    final answers = await open(
      tester,
      _mod(character: 'zhu_yuan', source: CharacterSource.user),
      byUser: true,
      detected: 'belle',
    );
    expect(find.text('Zhu Yuan'), findsOneWidget);
    expect(find.text('Alice'), findsNothing);
    expect(findIcon(MoeIcons.check), findsOneWidget);
    expect(find.text('From its folder and files: Belle'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'belle');
    await tester.pumpAndSettle();
    expect(find.text('belle picture'), findsOneWidget);
    expect(find.text('Zhu Yuan'), findsNothing);
    await tester.tap(find.text('Belle'));
    await tester.pumpAndSettle();
    expect(answers, ['belle']);
  });

  testWidgets('Enter takes the only match; no match says so', (tester) async {
    final answers = await open(tester, _mod());
    await tester.enterText(find.byType(TextField), 'qqqq');
    await tester.pump();
    expect(find.text('No character with that name.'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(answers, isEmpty);

    await tester.enterText(find.byType(TextField), 'ellen');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(answers, ['ellen']);
  });

  testWidgets('New character… adds it and picks it', (tester) async {
    final added = <String>[];
    var broken = true;
    final answers = await open(
      tester,
      _mod(),
      add: (c) async {
        if (broken) return (character: null, error: ErrorReport('No luck.'));
        added.add(c.name);
        return (character: c, error: null);
      },
    );
    final name = find.widgetWithText(TextField, 'Name');
    String typed() => tester.widget<TextField>(name).controller!.text;

    // A search that finds someone is not the new name.
    await tester.enterText(find.byType(TextField), 'ellen');
    await tester.pump();
    await tester.tap(find.text('New character…'));
    await tester.pumpAndSettle();
    expect(typed(), '');
    await tester.enterText(name, 'ellen joe');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Already in the list: Ellen.'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(answers, isEmpty);

    await tester.enterText(find.byType(TextField), 'New One');
    await tester.pump();
    await tester.tap(find.text('New character…'));
    await tester.pumpAndSettle();
    expect(typed(), 'New One');
    // An error keeps the dialog and the name.
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('No luck.'), findsOneWidget);
    expect(typed(), 'New One');
    expect(answers, isEmpty);

    broken = false;
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(added, ['New One']);
    expect(answers, ['new_one']);
    expect(name, findsNothing);
  });

  testWidgets('automatic, no character, cancel', (tester) async {
    for (final (label, answer) in [
      ('Detect automatically', pickAutomatic),
      ('No character', unassignedOverride),
      ('Cancel', null),
    ]) {
      final answers = await open(tester, _mod());
      expect(
        find.text('From its folder and files: no character found'),
        findsOneWidget,
      );
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(answers, [answer]);
    }
  });

  testWidgets('"No character" is marked when the user chose it', (
    tester,
  ) async {
    await open(tester, _mod(), byUser: true, detected: 'ellen');
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('No character'),
          matching: find.byType(InkWell),
        ),
        matching: findIcon(MoeIcons.check),
      ),
      findsOneWidget,
    );
    expect(findIcon(MoeIcons.check), findsOneWidget);
    expect(find.text('From its folder and files: Ellen'), findsOneWidget);
  });

  testWidgets('fits a small window with large text', (tester) async {
    await open(
      tester,
      _mod(character: 'ellen', source: CharacterSource.container),
      detected: 'ellen',
      size: const Size(420, 640),
      textScale: 1.5,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Ellen'), findsOneWidget);
  });
}
