import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_ui/moe_ui.dart';

void main() {
  Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: moeTheme(
        MoeColors.from(
          brightness: Brightness.dark,
          tint: BackgroundTint.values.first,
          accent: const Color(0xFFFF6FA8),
        ),
      ),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            child: SingleChildScrollView(child: child),
          ),
        ),
      ),
    ),
  );

  ControlTabs tabs(List<ControlTab> which, [Key? key]) => ControlTabs(
    key: key,
    tabs: {for (final t in which) t: (_) => Text('in ${t.name}')},
  );

  testWidgets('only the open tab has its name; the choice stays', (
    tester,
  ) async {
    await show(tester, tabs(ControlTab.values, const ValueKey(1)));
    expect(find.text('in menu'), findsOneWidget);
    expect(find.text('Menu'), findsOneWidget);
    expect(find.text('Hotkeys'), findsNothing);
    expect(find.byType(MoeIcon), findsNWidgets(3));

    await tester.tap(find.bySemanticsLabel('Hotkeys'));
    await tester.pumpAndSettle();
    expect(find.text('in hotkeys'), findsOneWidget);
    expect(find.text('Hotkeys'), findsOneWidget);
    expect(find.text('Menu'), findsNothing);

    // Another mod: the same tab, or the first it has.
    await show(tester, tabs(ControlTab.values, const ValueKey(2)));
    expect(find.text('in hotkeys'), findsOneWidget);
    await show(tester, tabs([ControlTab.menu], const ValueKey(3)));
    expect(find.text('in menu'), findsOneWidget);
  });

  group('a raw key', () {
    final keys = MigotoIni.parse(r'''
[KeyPrevHat]
key = VK_LEFT
type = cycle
$hat = 2,1,0
[KeyNextHat]
key = VK_RIGHT
type = cycle
$hat = 0,1,2
[KeyScarf]
key = 3
type = cycle
$scarf = 0,1,2
[KeyMouse]
key = VK_LBUTTON
$x = 1
''').keyBindings;

    testWidgets('has its section name; half a pair only a button', (
      tester,
    ) async {
      final log = <String>[];
      await show(
        tester,
        Column(
          children: [
            for (final r in rawKeysOf(keys))
              KeyRow.raw(
                raw: r,
                current: 0,
                enabled: true,
                onPress: ({bool reverse = false}) => log.add(r.key.section),
                onSelect: (i) => log.add('${r.key.section} $i'),
              ),
          ],
        ),
      );
      for (final s in ['KeyPrevHat', 'KeyNextHat', 'KeyScarf', 'KeyMouse']) {
        expect(find.text(s), findsOneWidget);
      }
      expect(find.text('Press'), findsNWidgets(3));
      expect(find.text('1 of 3'), findsOneWidget); // The scarf.
      expect(find.text('Not a keyboard key'), findsOneWidget);
      await tester.tap(find.text('Press').first);
      await tester.tap(find.text('Press').last); // The mouse: cannot.
      await tester.tap(find.byTooltip('Next (3)'));
      expect(log, ['KeyPrevHat', 'KeyScarf']);
    });
  });
}
