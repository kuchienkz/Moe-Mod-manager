import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_desktop/state/game_library.dart';
import 'package:moe_desktop/state/settings.dart';
import 'package:moe_desktop/ui/game_page.dart';
import 'package:moe_desktop/ui/mod_panel.dart';
import 'package:moe_ui/moe_ui.dart';

Future<void> main() async {
  await loadGamesFromDisk();
  final zzz = BuiltinGames.byId('zzz')!;

  /// Lets file work (real clock) and widgets (fake clock) take turns.
  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(done(), isTrue);
  }

  /// Closes the page and lets file work that is under way finish: Windows
  /// deletes no folder with an open file in it.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
    // The clock stands still from here, so no timer starts more of it. Every
    // step of a scan (open, read, close) takes a turn.
    for (var i = 0; i < 150; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
  }

  Finder inPanel(String text) => find.descendant(
    of: find.byType(ModPanel),
    matching: find.text(text),
    matchRoot: true,
  );

  Finder card(String name) =>
      find.byWidgetPredicate((w) => w is ModCard && w.name == name);

  Future<Directory> open(
    WidgetTester tester,
    Size size, {
    String dressHash = '22222222',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tmp = (await tester.runAsync(() async {
      final tmp = await Directory.systemTemp.createTemp('moe_game_page_');
      for (final (name, hash) in [
        ('Coat', '11111111'),
        ('DISABLED_Dress', dressHash),
      ]) {
        final dir = Directory('${tmp.path}/Mods/$name');
        await dir.create(recursive: true);
        await File('${dir.path}/mod.ini').writeAsString(
          '[TextureOverrideBody]\nhash = $hash\nhandling = skip\n'
          '[KeySwap]\nkey = 1\ntype = cycle\n\$a = 0,1,2\n',
        );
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
    addTearDown(() => tester.runAsync(() => tmp.delete(recursive: true)));
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Scaffold(body: GamePage(game: zzz)),
        ),
      ),
    );
    await until(tester, () {
      final lib = c.read(gameLibraryProvider('zzz'));
      return !lib.scanning && lib.mods.length == 2;
    });
    await tester.pump();
    return tmp;
  }

  testWidgets('a card opens its mod in the panel; the switch renames', (
    tester,
  ) async {
    final tmp = await open(tester, const Size(1200, 800));
    // The first mod is open from the start.
    expect(inPanel('Coat'), findsWidgets);

    await tester.tap(
      find.descendant(of: card('Dress'), matching: find.text('Dress')),
    );
    await tester.pump();
    expect(inPanel('Dress'), findsWidgets);
    expect(inPanel('No character, off'), findsOneWidget);
    expect(inPanel('1 of 3'), findsOneWidget);
    expect(tester.widget<ModCard>(card('Dress')).selected, isTrue);
    expect(tester.widget<ModCard>(card('Coat')).selected, isFalse);
    expect(Directory('${tmp.path}/Mods/DISABLED_Dress').existsSync(), isTrue);

    await tester.tap(
      find.descendant(of: find.byType(ModPanel), matching: find.byType(Switch)),
    );
    await until(tester, () => tester.widget<ModCard>(card('Dress')).enabled);
    expect(Directory('${tmp.path}/Mods/Dress').existsSync(), isTrue);
    expect(inPanel('No character, on'), findsOneWidget);
    await close(tester);
  });

  group('the bar after a clash', () {
    final bar = find.textContaining('Turned off Coat', findRichText: true);
    final barUndo = find.descendant(
      of: find.byType(SnackBar),
      matching: find.text('Undo'),
    );
    Finder switchOf(String name) =>
        find.descendant(of: card(name), matching: find.byType(Switch));
    bool on(WidgetTester tester, String name) =>
        tester.widget<ModCard>(card(name)).enabled;

    /// Lets the bar slide in or out.
    Future<void> slide(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    Future<Directory> clash(WidgetTester tester) async {
      final tmp = await open(
        tester,
        const Size(1700, 800),
        dressHash: '11111111',
      );
      await tester.tap(switchOf('Dress'));
      await until(tester, () => barUndo.evaluate().isNotEmpty);
      expect(on(tester, 'Dress'), isTrue);
      expect(on(tester, 'Coat'), isFalse);
      expect(bar, findsWidgets);
      await slide(tester);
      return tmp;
    }

    testWidgets('its Undo puts both back', (tester) async {
      final tmp = await clash(tester);
      await tester.tap(barUndo);
      await until(tester, () => on(tester, 'Coat') && !on(tester, 'Dress'));
      expect(Directory('${tmp.path}/Mods/Coat').existsSync(), isTrue);
      await close(tester);
    });

    testWidgets('it goes away by itself', (tester) async {
      await clash(tester);
      await tester.pump(const Duration(seconds: 8));
      await slide(tester);
      expect(find.byType(SnackBar), findsNothing);
      expect(on(tester, 'Dress'), isTrue);
      await close(tester);
    });

    testWidgets('it goes away with the next change', (tester) async {
      await clash(tester);
      await tester.tap(switchOf('Dress'));
      await until(tester, () => !on(tester, 'Dress'));
      await slide(tester);
      expect(find.byType(SnackBar), findsNothing);
      await close(tester);
    });
  });

  testWidgets('narrow window: the search gets its own row', (tester) async {
    // The smallest window, without the rail. The test font is twice as wide
    // as the real one.
    await open(tester, const Size(560, 800));
    final search = tester.getRect(find.byType(SearchBox));
    final onlyOn = tester.getRect(find.byType(OnlyOnButton));
    expect(search.width, greaterThan(400));
    expect(search.top, greaterThanOrEqualTo(onlyOn.bottom));
    await close(tester);
  });

  testWidgets('no room for the panel: a dialog', (tester) async {
    await open(tester, const Size(760, 800));
    expect(find.byType(ModPanel), findsNothing);
    await tester.tap(
      find.descendant(of: card('Dress'), matching: find.text('Dress')),
    );
    await tester.pumpAndSettle();
    expect(inPanel('Dress'), findsWidgets);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(ModPanel), findsNothing);
    await close(tester);
  });
}
