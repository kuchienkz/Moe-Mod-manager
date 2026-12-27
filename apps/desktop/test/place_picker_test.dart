import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_desktop/ui/install_dialog.dart';
import 'package:moe_library/moe_library.dart';

LibraryMod _mod(String group, String name) => LibraryMod(
  id: '$group/$name',
  gameId: 'zzz',
  folderName: name,
  relativePath: '$group/$name',
  absolutePath: '/x/$group/$name',
  iniFiles: const ['mod.ini'],
  hashes: const {},
  keyBindings: const [],
  groupRelativePath: group,
);

Future<void> main() async {
  await loadGamesFromDisk();
  final zzz = BuiltinGames.byId('zzz')!;
  final search = find.widgetWithText(
    TextField,
    'Search characters and folders',
  );

  /// Opens the install dialog; the list gets where the mod goes.
  Future<List<String>> open(
    WidgetTester tester, {
    String suggested = '',
    Size size = const Size(1200, 900),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final parents = <String>[];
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
            onPressed: () => showInstallDialog(
              context,
              game: zzz,
              plan: InstallPlan(
                id: 'x',
                source: 'x.zip',
                suggestedName: 'X',
                suggestedParent: suggested,
                mods: const [],
                characterId: null,
                replaces: null,
                riskyFiles: const [],
                unusualRunLines: const [],
                clashesWith: const [],
                fileCount: 1,
                totalBytes: 1,
              ),
              // Ellen's mods are in a folder of the user's own.
              library: [
                _mod('Sharks/Ellen', 'A'),
                _mod('Sharks/Ellen', 'B'),
                _mod('Sharks/Ellen/Summer', 'C'),
                _mod('Interface', 'D'),
              ],
              sharedFolders: MasterFolders.bundled(zzz).paths,
              picture: (id) =>
                  id == 'belle' ? (_) => const Text('belle picture') : null,
              onInstall: (choice, cover, character) async {
                parents.add(choice.parent);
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
    return parents;
  }

  Future<void> pick(WidgetTester tester) async {
    await tester.tap(find.text('Put it in'));
    await tester.pumpAndSettle();
    expect(find.text('Put X in'), findsOneWidget);
  }

  Future<void> install(WidgetTester tester) async {
    await tester.tap(find.text('Install'));
    await tester.pumpAndSettle();
  }

  testWidgets('a character\'s tile is its folder', (tester) async {
    final parents = await open(tester);
    await pick(tester);
    await tester.enterText(search, 'belle');
    await tester.pumpAndSettle();
    expect(find.text('belle picture'), findsOneWidget);
    // Nobody's folder yet.
    expect(find.text('Characters / Belle · new'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Characters / Belle'), findsOneWidget);
    expect(find.text(' new'), findsOneWidget);

    // Where Ellen's mods are, not the shared folder.
    await pick(tester);
    await tester.enterText(search, 'ellen');
    await tester.pumpAndSettle();
    expect(find.text('Sharks / Ellen / Summer'), findsOneWidget);
    expect(find.textContaining('Characters / Ellen'), findsNothing);
    await tester.tap(find.text('Sharks / Ellen'));
    await tester.pumpAndSettle();
    await install(tester);
    expect(parents, ['Sharks/Ellen']);
  });

  testWidgets('other folders, and the top', (tester) async {
    final parents = await open(tester, suggested: 'Interface');
    await pick(tester);
    // It opens there, below all characters.
    expect(find.text('Other folders'), findsOneWidget);
    await tester.tap(find.text('Mods folder (top)'));
    await tester.pumpAndSettle();
    expect(find.text('Mods folder (top)'), findsOneWidget);

    await pick(tester);
    await tester.enterText(search, 'interf');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    // Cancel keeps it.
    await pick(tester);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    await install(tester);
    expect(parents, ['Interface']);
  });

  testWidgets('New folder… starts with what was searched for', (tester) async {
    final parents = await open(tester);
    await pick(tester);
    await tester.enterText(search, 'Maps');
    await tester.pumpAndSettle();
    expect(find.text('No character or folder with that name.'), findsOneWidget);
    await tester.tap(find.text('New folder…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Maps'), findsOneWidget);

    // It stays on offer after another choice.
    await pick(tester);
    await tester.tap(find.text('Mods folder (top)'));
    await tester.pumpAndSettle();
    await pick(tester);
    await tester.enterText(search, 'maps');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await install(tester);
    expect(parents, ['Maps']);
  });

  testWidgets('fits a small window with large text', (tester) async {
    await open(
      tester,
      suggested: 'Interface',
      size: const Size(420, 640),
      textScale: 1.5,
    );
    await tester.ensureVisible(find.text('Put it in'));
    await pick(tester);
    expect(tester.takeException(), isNull);
  });
}
