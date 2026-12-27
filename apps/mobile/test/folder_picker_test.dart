import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_mobile/ui/folder_picker.dart';

ModSummary _mod(String folder, String name, {String? character}) => ModSummary(
  id: name,
  gameId: 'zzz',
  name: name,
  relativePath: '$folder/$name',
  groupPath: folder,
  characterId: character,
  enabled: true,
  rev: 1,
);

Future<void> main() async {
  await loadGamesFromDisk();
  final zzz = BuiltinGames.byId('zzz')!;
  final search = find.widgetWithText(
    TextField,
    'Search characters and folders',
  );

  Future<InstallPlace? Function()> open(
    WidgetTester tester, {
    bool canAdd = true,
    Size size = const Size(400, 800),
    double textScale = 1,
    double keyboard = 0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    InstallPlace? place;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => place = await pickInstallFolder(
                context,
                modName: 'Raincoat',
                mods: [
                  _mod('Sharks/Ellen', 'A', character: 'ellen'),
                  _mod('Interface', 'B'),
                ],
                game: zzz,
                canAddCharacter: canAdd,
                picture: (id) =>
                    id == 'ellen' ? (_) => const Text('picture') : null,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    return () => place;
  }

  testWidgets('a character\'s tile, found by its other name', (tester) async {
    final place = await open(tester);
    expect(find.text('Put Raincoat in'), findsOneWidget);
    await tester.enterText(search, 'ellen joe');
    await tester.pumpAndSettle();
    // Away while searching.
    expect(find.text('Let the PC pick'), findsNothing);
    expect(find.text('picture'), findsOneWidget);
    expect(find.text('Sharks / Ellen'), findsOneWidget);
    await tester.tap(find.text('Ellen'));
    await tester.pumpAndSettle();
    expect(place(), (folder: 'Sharks/Ellen', newCharacter: null));
  });

  testWidgets('the PC\'s pick, the top, another folder', (tester) async {
    var place = await open(tester);
    await tester.tap(find.text('Let the PC pick'));
    await tester.pumpAndSettle();
    expect(place(), (folder: null, newCharacter: null));

    place = await open(tester);
    await tester.tap(find.text('Mods folder (top)'));
    await tester.pumpAndSettle();
    expect(place(), (folder: '', newCharacter: null));

    place = await open(tester);
    await tester.enterText(search, 'interf');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Interface'));
    await tester.pumpAndSettle();
    expect(place(), (folder: 'Interface', newCharacter: null));

    // Swiped away: nothing is sent.
    place = await open(tester);
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(place(), isNull);
  });

  testWidgets('a searched name becomes a new character', (tester) async {
    final place = await open(tester);
    await tester.enterText(search, 'characters/New One');
    await tester.pumpAndSettle();
    await tester.tap(find.text('New character…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(place(), (folder: 'Characters/New One', newCharacter: 'New One'));
  });

  testWidgets('not offered when the PC cannot add one', (tester) async {
    final place = await open(tester, canAdd: false);
    await tester.enterText(search, 'New One');
    await tester.pumpAndSettle();
    expect(find.text('New character…'), findsNothing);
    await tester.tap(find.text('New folder…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(place(), (folder: 'New One', newCharacter: null));
  });

  for (final (what, size, scale, keyboard) in [
    ('small phone, large text', const Size(320, 568), 1.5, 0.0),
    ('small phone, keyboard', const Size(320, 568), 1.0, 260.0),
    ('on its side, keyboard', const Size(800, 360), 1.0, 180.0),
    ('tablet', const Size(1000, 1300), 1.0, 0.0),
  ]) {
    testWidgets('fits: $what', (tester) async {
      await open(tester, size: size, textScale: scale, keyboard: keyboard);
      expect(tester.takeException(), isNull);
      expect(search.hitTestable(), findsOneWidget);
      expect(find.text('Alice'), findsOneWidget);
    });
  }
}
