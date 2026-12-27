import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/io.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_ui/moe_ui.dart';

void main() {
  setUpAll(loadGamesFromDisk);

  test('readable with every background and accent', () {
    final accents = [
      ...ColorSettings.accents.values,
      0x000000, 0xFFFFFF, 0x808080, 0xFF0000, 0xFFFF00, 0x0000FF, 0x00FF00,
      0x0F172A, //
    ];
    var checks = 0;
    for (final b in Brightness.values) {
      for (final t in BackgroundTint.values) {
        for (final a in accents) {
          final c = MoeColors.from(
            brightness: b,
            tint: t,
            accent: Color(0xFF000000 | a),
          );
          final s = moeTheme(c).colorScheme;
          void ok(String what, Color x, Color on, double min) {
            checks++;
            expect(
              MoeColors.contrast(x, on),
              greaterThanOrEqualTo(min),
              reason: '$what, $b $t ${ThemeChoice.formatRgb(a)}',
            );
          }

          for (final on in [c.bg, c.rail, c.card, c.raised]) {
            ok('text', c.text, on, 4.5);
            ok('sub', c.sub, on, 4.5);
            ok('ok', c.ok, on, 4.5);
            ok('warn', c.warn, on, 4.5);
            ok('info', c.info, on, 4.5);
            ok('error', c.error, on, 4.5);
          }
          ok('accent on card', c.accent, c.card, 3);
          ok('accent on page', c.accent, c.bg, 3);
          ok('outline', s.outline, c.card, 3);
          ok('toast', c.onToast, c.toast, 4.5);
          ok('toast link', c.toastLink, c.toast, 4.5);
          for (final (x, on) in [
            (s.onPrimary, s.primary),
            (s.onSecondary, s.secondary),
            (s.onTertiary, s.tertiary),
            (s.onError, s.error),
            (s.onPrimaryContainer, s.primaryContainer),
            (s.onSecondaryContainer, s.secondaryContainer),
            (s.onTertiaryContainer, s.tertiaryContainer),
            (s.onErrorContainer, s.errorContainer),
          ]) {
            ok('on', x, on, 4.5);
          }
        }
      }
    }
    expect(checks, 2 * 5 * accents.length * 37);
  });

  group('color settings', () {
    late ThemeChoice choice;

    Future<void> pump(WidgetTester tester, {double width = 460}) async {
      tester.view.physicalSize = const Size(1000, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      choice = const ThemeChoice();
      final zzz = BuiltinGames.byId('zzz');
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => MaterialApp(
            themeMode: choice.themeMode,
            theme: choice.theme(Brightness.light, zzz),
            darkTheme: choice.theme(Brightness.dark, zzz),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  child: ColorSettings(
                    choice: choice,
                    onChanged: (c) => setState(() => choice = c),
                    games: BuiltinGames.all,
                    gameId: 'zzz',
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('changes mode, background and each accent on its own', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Accent for Zenless Zone Zero'), findsOneWidget);
      await tester.tap(find.byTooltip('Sky'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('GI'));
      await tester.pumpAndSettle();
      expect(find.text('Accent for Genshin Impact'), findsOneWidget);
      await tester.tap(find.byTooltip('Coral'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forest'));
      await tester.pumpAndSettle();
      expect(
        choice,
        const ThemeChoice(
          shade: ThemeShade.light,
          tint: BackgroundTint.forest,
          accents: {'zzz': 0x3F9BF0, 'genshin': 0xF2715A},
        ),
      );

      final mine = choice;
      await tester.tap(find.text('Use default colors'));
      await tester.pumpAndSettle();
      expect(choice, const ThemeChoice());
      await tester.tap(find.text('Undo: bring my colors back'));
      await tester.pumpAndSettle();
      expect(choice, mine);
      expect(find.text('Use default colors'), findsOneWidget);
    });

    testWidgets('an own color by code; a bad code is refused', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Your own…'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '#12');
      await tester.pumpAndSettle();
      expect(find.text('Six digits or letters A to F'), findsOneWidget);
      await tester.tap(find.text('Use this color'));
      await tester.pumpAndSettle();
      expect(choice, const ThemeChoice());
      await tester.enterText(find.byType(TextField), '123456');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use this color'));
      await tester.pumpAndSettle();
      expect(choice.accents, {'zzz': 0x123456});
      expect(find.textContaining('a little lighter'), findsOneWidget);
    });

    testWidgets('fits a phone, also with large text', (tester) async {
      await pump(tester, width: 328);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('character names in bold', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: moeTheme(MoeColors.from(brightness: Brightness.dark)),
        builder: (_, child) => CharacterNames(
          characters: BuiltinGames.byId('zzz')!.characters,
          child: child!,
        ),
        home: const Column(
          children: [
            NamedText('Remove Ellen Maid?'),
            NamedText('No names here'),
            NamedText('ellen_v2', characterId: 'ellen'),
          ],
        ),
      ),
    );
    List<String> bold(String text) {
      final out = <String>[];
      tester.widget<Text>(find.text(text)).textSpan?.visitChildren((s) {
        if (s is TextSpan && s.style?.fontWeight == FontWeight.w700) {
          out.add(s.text!);
        }
        return true;
      });
      return out;
    }

    expect(bold('Remove Ellen Maid?'), ['Ellen']);
    expect(bold('No names here'), isEmpty);
    expect(bold('ellen_v2'), ['ellen']);
  });
}
