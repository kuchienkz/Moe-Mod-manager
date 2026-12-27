import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';
import 'package:moe_ui/src/icons/svg_path.dart';

Widget _app(Widget child, {bool still = false}) => MaterialApp(
  theme: moeTheme(MoeColors.from(brightness: Brightness.dark)),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Scaffold(body: Center(child: child)),
  ),
);

ModCard _card({String? clash}) => ModCard(
  name: 'Winter coat',
  facts: '3 keys',
  active: true,
  enabled: true,
  clash: clash,
  onToggle: (_) {},
  onOpen: () {},
);

/// Where [path] really goes. `getBounds` also counts the control points of
/// curves, which lie outside.
Rect _drawn(Path path) => [
  for (final m in path.computeMetrics())
    for (var at = 0.0; at <= m.length; at += 0.1)
      m.getTangentForOffset(at)!.position & Size.zero,
].reduce((a, b) => a.expandToInclude(b));

void main() {
  test('every icon can be read and stays on its grid', () {
    for (final MapEntry(key: name, value: icon) in MoeIcons.byName.entries) {
      for (final part in icon.parts) {
        final box = switch (part.d) {
          final d? => _drawn(parseSvgPath(d)).inflate(0.875),
          null => Rect.fromCircle(
            center: Offset(part.x, part.y),
            radius: part.r,
          ),
        };
        expect(box.left, greaterThanOrEqualTo(0), reason: name);
        expect(box.top, greaterThanOrEqualTo(0), reason: name);
        expect(box.right, lessThanOrEqualTo(24), reason: name);
        expect(box.bottom, lessThanOrEqualTo(24), reason: name);
      }
    }
  });

  testWidgets('an icon keeps its size in a box that forces a larger one', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const SizedBox.square(
          dimension: 200,
          child: MoeIcon(MoeIcons.picture, size: 40),
        ),
      ),
    );
    final paint = find.descendant(
      of: find.byType(MoeIcon),
      matching: find.byType(CustomPaint),
    );
    expect(tester.getSize(paint), const Size.square(40));
    expect(tester.getCenter(paint), tester.getCenter(find.byType(MoeIcon)));
  });

  testWidgets('an icon moves only when told to', (tester) async {
    await tester.pumpWidget(_app(const MoeIcon(MoeIcons.downloads)));
    expect(tester.hasRunningAnimations, isFalse);

    await tester.pumpWidget(
      _app(const MoeIcon(MoeIcons.downloads, loop: true)),
    );
    await tester.pump(const Duration(seconds: 5));
    expect(tester.hasRunningAnimations, isTrue);

    // When the work ends, it plays to its end and stops.
    await tester.pumpWidget(_app(const MoeIcon(MoeIcons.downloads)));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('nothing moves when the system asks for less motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const Column(
          children: [
            MoeLogo(),
            MoeIcon(MoeIcons.waiting, loop: true),
            MoeIcon(MoeIcons.conflict, play: true),
          ],
        ),
        still: true,
      ),
    );
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a button plays its icon once per press', (tester) async {
    var undone = 0;
    await tester.pumpWidget(
      _app(
        PlayOnPress(
          builder: (context, trigger, wrap) => IconButton(
            onPressed: wrap(() => undone++),
            icon: MoeIcon(MoeIcons.undo, trigger: trigger),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(undone, 1);
  });

  testWidgets('the conflict icon plays when the conflict is new', (
    tester,
  ) async {
    bool plays() => tester
        .widget<MoeIcon>(
          find.byWidgetPredicate(
            (w) => w is MoeIcon && w.icon == MoeIcons.conflict,
          ),
        )
        .play;
    Widget grid(ModCard card) =>
        _app(SizedBox(width: 260, height: 300, child: card));

    await tester.pumpWidget(grid(_card()));
    await tester.pumpWidget(grid(_card(clash: 'Same parts as Summer coat')));
    expect(plays(), isTrue);
    await tester.pumpAndSettle();

    // A card that shows up with an old conflict stands still.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(grid(_card(clash: 'Same parts as Summer coat')));
    expect(plays(), isFalse);
  });
}
