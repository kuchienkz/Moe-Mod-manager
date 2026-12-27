import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_ui/moe_ui.dart';

const _menu = ModMenu(
  file: 'a.ini',
  openKeys: ['H'],
  items: [
    MenuItem(
      id: 'hat',
      label: 'Straw hat',
      kind: MenuItemKind.button,
      values: [0, 1],
      off: [0],
      group: 'Outfit',
      hasIcon: true,
    ),
    MenuItem(
      id: 'boots',
      label: 'Boots',
      kind: MenuItemKind.button,
      values: [0, 1, 2],
      group: 'Outfit',
    ),
    MenuItem(
      id: 'glow',
      label: 'Glow',
      kind: MenuItemKind.slider,
      values: [0, 0.25, 0.5, 0.75, 1],
      group: 'Extras',
      section: 1,
    ),
    MenuItem(
      id: 'action:0',
      label: 'Dress up',
      kind: MenuItemKind.action,
      section: 2,
    ),
  ],
);

void main() {
  final log = <(String, double?)>[];
  setUp(log.clear);

  Future<void> show(
    WidgetTester tester, {
    Map<String, double> values = const {'hat': 1, 'boots': 2, 'glow': 0.5},
    bool enabled = true,
    String? busy,
    double width = 320,
    double textScale = 1,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: moeTheme(
        MoeColors.from(
          brightness: Brightness.light,
          tint: BackgroundTint.values.first,
          accent: const Color(0xFFFF6FA8),
        ),
      ),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: SingleChildScrollView(
                child: MenuPad(
                  menu: _menu,
                  values: values,
                  note: 'Works in the game.',
                  busy: busy,
                  onSet: enabled ? (i, v) => log.add((i.id, v)) : null,
                  picture: (i) => Text('picture of ${i.id}'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('shows sections, states and pictures', (tester) async {
    await show(tester);
    for (final text in [
      'H',
      'Works in the game.',
      'Outfit',
      'Extras',
      'Straw hat',
      'On',
      '3 of 3',
      '50%',
      'Dress up',
      'picture of hat',
      'B', // No picture: its first letter.
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await show(tester, values: const {'hat': 0});
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('3 looks'), findsOneWidget);
  });

  testWidgets('a tap goes to the next value, an action has none', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.text('picture of hat'));
    await tester.tap(find.text('B'));
    await tester.tap(find.text('DU'));
    expect(log, [('hat', 0.0), ('boots', 0.0), ('action:0', null)]);
  });

  testWidgets('a slider is sent once, when let go', (tester) async {
    await show(tester);
    final slider = find.byType(Slider);
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(400, 0));
    await tester.pump();
    expect(find.text('100%'), findsOneWidget);
    expect(log, isEmpty);
    await gesture.up();
    await tester.pump();
    expect(log, [('glow', 1.0)]);

    // On its way, then refused: back to what the game has.
    await show(tester, busy: 'glow');
    expect(find.text('100%'), findsOneWidget);
    await show(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('50%'), findsOneWidget);
  });

  testWidgets('nothing can be used when it is off or busy', (tester) async {
    for (final busy in [null, 'boots']) {
      await show(tester, enabled: busy != null, busy: busy);
      await tester.tap(find.text('picture of hat'));
      expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
    }
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(log, isEmpty);
  });

  testWidgets('says what it is to a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await show(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Straw hat')),
      matchesSemantics(
        label: 'Straw hat',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasToggledState: true,
        isToggled: true,
        hasTapAction: true,
      ),
    );
    expect(tester.getSemantics(find.bySemanticsLabel('Boots')).value, '3 of 3');
    expect(find.bySemanticsLabel('Opens with H in the game'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('fits a narrow panel with large text', (tester) async {
    await show(tester, width: 260, textScale: 2);
    expect(tester.takeException(), isNull);
  });
}
