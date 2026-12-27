import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_ui/moe_ui.dart';

List<KeyBinding> _keys(String ini) => MigotoIni.parse(ini).keyBindings;

Finder findIcon(MoeIconData icon) =>
    find.byWidgetPredicate((w) => w is MoeIcon && w.icon == icon);

void main() {
  final colors = MoeColors.from(
    brightness: Brightness.dark,
    tint: BackgroundTint.values.first,
    accent: const Color(0xFFFF6FA8),
  );
  Future<void> show(WidgetTester tester, Widget child, {double width = 360}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: moeTheme(colors),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width, child: child),
            ),
          ),
        ),
      );

  group('KeyRow', () {
    final looks = _keys('[KeySwap]\nkey = 1\ntype = cycle\n\$a = 0,1,2\n')
        .single;
    final onOff = _keys('[KeyToggleHat]\nkey = 2\ntype = cycle\n\$h = 0,1\n')
        .single;

    Future<List<Object>> row(
      WidgetTester tester,
      KeyBinding key, {
      int? current,
      bool enabled = true,
      VoidCallback? onPick,
    }) async {
      final did = <Object>[];
      await show(
        tester,
        KeyRow(
          binding: key,
          current: current,
          enabled: enabled,
          onPress: ({bool reverse = false}) => did.add('press $reverse'),
          onSelect: did.add,
          onPick: onPick,
        ),
      );
      return did;
    }

    testWidgets('steps through looks and wraps around', (tester) async {
      final did = await row(tester, looks, current: 0);
      expect(find.text('1 of 3'), findsOneWidget);
      await tester.tap(findIcon(MoeIcons.left));
      await tester.tap(findIcon(MoeIcons.right));
      expect(did, [2, 'press false']);
    });

    testWidgets('look not known: no way back without a back key', (
      tester,
    ) async {
      final did = await row(tester, looks);
      expect(find.text('3 looks'), findsOneWidget);
      await tester.tap(findIcon(MoeIcons.left));
      expect(did, isEmpty);
    });

    testWidgets('on/off keys are a switch', (tester) async {
      final did = await row(tester, onOff, current: 1 - onOff.onIndex);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      await tester.tap(find.byType(Switch));
      expect(did, [onOff.onIndex]);
    });

    testWidgets('nothing can be pressed while the game is closed', (
      tester,
    ) async {
      var picked = false;
      final did = await row(
        tester,
        looks,
        current: 0,
        enabled: false,
        onPick: () => picked = true,
      );
      await tester.tap(findIcon(MoeIcons.right));
      await tester.tap(find.text('1 of 3'));
      expect(did, isEmpty);
      expect(picked, isFalse);
    });

    test('main look key: most looks with a picture', () {
      final keys = _keys(
        '[KeyA]\nkey = 1\ntype = cycle\n\$a = 0,1,2\n'
        '[KeyB]\nkey = 2\ntype = cycle\n\$b = 0,1,2,3\n'
        '[KeyC]\nkey = 3\ntype = cycle\n\$c = 0,1\n',
      );
      expect(mainLookKey(keys, (_, _) => true)?.section, 'KeyB');
      expect(mainLookKey(keys, (s, _) => s == 'KeyA')?.section, 'KeyA');
      // One picture is no choice.
      expect(mainLookKey(keys, (_, i) => i == 0), isNull);
    });
  });

  for (final (name, build) in [
    (
      'GroupList',
      (List<ModGroup> g, String? s, ValueChanged<String?> f) => SizedBox(
        height: 300,
        child: GroupList(groups: g, selected: s, onChanged: f, on: 1, total: 5),
      ),
    ),
    (
      'GroupStrip',
      (List<ModGroup> g, String? s, ValueChanged<String?> f) =>
          GroupStrip(groups: g, selected: s, onChanged: f),
    ),
  ]) {
    testWidgets('$name picks a group, or all', (tester) async {
      final handle = tester.ensureSemantics();
      final picked = <String?>[];
      await show(
        tester,
        build(
          const [
            ModGroup(id: 'e', title: 'Ellen', on: 1, total: 4),
            ModGroup(id: 'j', title: 'Jane Doe', on: 0, total: 1),
          ],
          'e',
          picked.add,
        ),
      );
      await tester.tap(find.text('Jane Doe'));
      await tester.tap(find.text('All'));
      expect(picked, ['j', null]);
      expect(
        tester.getSemantics(find.text('Ellen')),
        isSemantics(isSelected: true, isButton: true),
      );
      handle.dispose();
    });
  }

  testWidgets('attention card: words and buttons; null means not now', (
    tester,
  ) async {
    ModSummary mod(String id) => ModSummary(
      id: id,
      gameId: 'g',
      name: 'Mod $id',
      relativePath: id,
      enabled: true,
      rev: 1,
    );
    var kept = 0;
    for (final width in [320.0, 720.0]) {
      await show(
        tester,
        AttentionCard(
          item: ConflictAttention(mod('a'), mod('b'), character: 'Ellen'),
          actions: [
            (label: 'Keep Mod a', run: () => kept++),
            (label: 'Keep Mod b', run: null),
          ],
        ),
        width: width,
      );
      expect(find.text('Conflict'), findsOneWidget);
      await tester.tap(find.text('Keep Mod a'));
      await tester.tap(find.text('Keep Mod b'), warnIfMissed: false);
      expect(tester.takeException(), isNull);
    }
    expect(kept, 2);
    expect(attentionLabel(1), '1 needs attention');
    expect(attentionLabel(3), '3 need attention');
  });
}
