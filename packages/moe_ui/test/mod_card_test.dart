import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_ui/moe_ui.dart';

void main() {
  test('facts line', () {
    expect(
      modFacts(character: 'Ellen', folderOff: true, keys: 3, folder: 'A/B'),
      'Ellen · folder off · 3 keys',
    );
    expect(modFacts(keys: 1), '1 key');
    expect(modFacts(folder: 'Characters/Ellen'), 'Ellen');
    expect(modFacts(), 'Mods folder');
  });

  final colors = MoeColors.from(
    brightness: Brightness.dark,
    tint: BackgroundTint.values.first,
    accent: const Color(0xFFFF6FA8),
  );

  Future<void> show(
    WidgetTester tester,
    Widget card, {
    double width = 156,
    double textScale = 1,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: moeTheme(colors),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Center(
          child: SizedBox(width: width, height: width / 0.7, child: card),
        ),
      ),
    ),
  );

  Color ring(WidgetTester tester) =>
      (tester.widget<Card>(find.byType(Card)).shape! as RoundedRectangleBorder)
          .side
          .color;

  testWidgets('a tap opens it, only the switch turns it on', (tester) async {
    final log = <String>[];
    await show(
      tester,
      ModCard(
        name: 'Ellen Joe Maid',
        facts: '3 keys',
        enabled: false,
        active: false,
        onOpen: () => log.add('open'),
        onToggle: (v) => log.add('switch $v'),
        onMenu: (_) => log.add('menu'),
      ),
    );
    await tester.tap(find.text('Ellen Joe Maid'));
    await tester.tap(find.byType(Switch));
    await tester.tap(find.text('3 keys'), buttons: kSecondaryButton);
    expect(log, ['open', 'switch true', 'menu']);
  });

  testWidgets('ring: selected, on, off', (tester) async {
    Widget card({bool active = false, bool selected = false}) => ModCard(
      name: 'Mod',
      facts: '',
      enabled: active,
      active: active,
      selected: selected,
      onOpen: () {},
      onToggle: null,
    );
    await show(tester, card());
    expect(ring(tester), colors.line);
    await show(tester, card(active: true));
    expect(ring(tester), colors.accent);
    await show(tester, card(active: true, selected: true));
    expect(ring(tester), colors.text);
  });

  testWidgets('the switch is read out with the name of its mod', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await show(
      tester,
      ModCard(
        name: 'Ellen Joe Maid',
        facts: '3 keys',
        enabled: true,
        active: false,
        folderOff: true,
        onOpen: () {},
        onToggle: (_) {},
      ),
    );
    expect(
      tester.getSemantics(find.byType(Switch)),
      isSemantics(
        label: 'Ellen Joe Maid',
        hasToggledState: true,
        isToggled: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('everything at once fits a small phone with large text', (
    tester,
  ) async {
    await show(
      tester,
      ModCard(
        name: 'A very long mod name with version 2.1 and more',
        facts: 'Alexandrina Sebastiane · folder off · 12 keys',
        enabled: true,
        active: false,
        folderOff: true,
        clash: 'Conflicts with X.',
        hasUpdate: true,
        waiting: true,
        busy: true,
        onOpen: () {},
        onToggle: (_) {},
      ),
      width: 138,
      textScale: 1.6,
    );
    expect(tester.takeException(), isNull);
    for (final t in ['Conflict', 'Waiting', 'Update']) {
      expect(find.text(t), findsOneWidget);
    }
  });
}
