import 'package:flutter/gestures.dart' show PointerDeviceKind;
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
    ),
    MenuItem(
      id: 'glow',
      label: 'Glow',
      kind: MenuItemKind.slider,
      values: [0, 0.25, 0.5, 0.75, 1],
    ),
    MenuItem(id: 'action:1', label: 'Dress up', kind: MenuItemKind.action),
  ],
);

const _back = MenuViewPicture(texture: 'back', at: MenuRect(0, 0, 200, 100));

/// Shown twice as large: 400 by 200.
const _view = MenuView(
  width: 200,
  height: 100,
  pages: [
    MenuPage(
      pictures: [
        _back,
        MenuViewPicture(
          texture: 'hat',
          at: MenuRect(10, 10, 30, 30),
          opacity: 0.2,
        ),
        MenuViewPicture(
          texture: 'knob',
          at: MenuRect(40, 60, 20, 20),
          slider: 'glow',
          end: MenuRect(140, 60, 20, 20),
        ),
      ],
      spots: [
        MenuSpot(MenuRect(10, 10, 30, 30), item: 'hat'),
        MenuSpot(MenuRect(50, 60, 100, 20), item: 'glow'),
        MenuSpot(MenuRect(170, 0, 30, 30), page: 1),
      ],
    ),
    MenuPage(
      pictures: [_back],
      spots: [
        MenuSpot(MenuRect(10, 10, 30, 30), item: 'action:1'),
        MenuSpot(MenuRect(170, 0, 30, 30), page: 0),
      ],
    ),
  ],
);

void main() {
  final log = <(String, double?)>[];
  setUp(log.clear);

  Widget canvas(Map<String, double> values, bool enabled, String? busy) =>
      MenuCanvas(
        view: _view,
        menu: _menu,
        values: values,
        busy: busy,
        onSet: enabled ? (i, v) => log.add((i.id, v)) : null,
        picture: (t, _) => SizedBox.expand(key: ValueKey(t)),
      );

  Future<void> show(
    WidgetTester tester, {
    Map<String, double> values = const {'hat': 1, 'glow': 0.5},
    bool enabled = true,
    String? busy,
    double width = 400,
    bool pad = false,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: moeTheme(
        MoeColors.from(
          brightness: Brightness.dark,
          tint: BackgroundTint.values.first,
          accent: const Color(0xFFFF6FA8),
        ),
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: SingleChildScrollView(
              child: pad
                  ? MenuPad(
                      menu: _menu,
                      values: values,
                      note: '',
                      onSet: (_, _) {},
                      picture: (_) => const SizedBox(),
                      inGame: (_) => canvas(values, enabled, busy),
                    )
                  : canvas(values, enabled, busy),
            ),
          ),
        ),
      ),
    ),
  );

  /// The menu starts below the line with the names.
  Offset top(WidgetTester tester) =>
      tester.getTopLeft(find.byKey(const ValueKey('back')));

  Rect at(WidgetTester tester, String texture) =>
      tester.getRect(find.byKey(ValueKey(texture))).shift(-top(tester));

  Offset on(WidgetTester tester, double x, double y) =>
      top(tester) + Offset(x, y);

  String line(WidgetTester tester) =>
      tester.widget<RichText>(find.byType(RichText).first).text.toPlainText();

  testWidgets('everything has its place, scaled to fit', (tester) async {
    await show(tester);
    expect(at(tester, 'back'), const Rect.fromLTWH(0, 0, 400, 200));
    expect(at(tester, 'hat'), const Rect.fromLTWH(20, 20, 60, 60));
    expect(at(tester, 'knob'), const Rect.fromLTWH(180, 120, 40, 40));
    final faded = tester.widget<Opacity>(
      find.ancestor(
        of: find.byKey(const ValueKey('hat')),
        matching: find.byType(Opacity),
      ),
    );
    expect(faded.opacity, 0.2);
    await show(tester, width: 200);
    expect(at(tester, 'back').size, const Size(200, 100));
  });

  testWidgets('a tap uses what is there, or right beside it', (tester) async {
    await show(tester);
    await tester.tapAt(on(tester, 50, 50));
    await tester.tapAt(on(tester, 88, 50));
    await tester.tapAt(on(tester, 200, 30)); // Nothing near.
    expect(log, [('hat', 0.0), ('hat', 0.0)]);
  });

  testWidgets('pages turn as in the game', (tester) async {
    await show(tester);
    await tester.tapAt(on(tester, 370, 30));
    await tester.pump();
    expect(find.byKey(const ValueKey('hat')), findsNothing);
    await tester.tapAt(on(tester, 50, 50));
    expect(log, [('action:1', null)]);
    await tester.tapAt(on(tester, 370, 30));
    await tester.pump();
    expect(find.byKey(const ValueKey('hat')), findsOneWidget);
  });

  testWidgets('a slider follows the finger, and is sent when let go', (
    tester,
  ) async {
    await show(tester);
    final gesture = await tester.startGesture(on(tester, 200, 140));
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(170, 0));
    await tester.pump();
    expect(at(tester, 'knob').left, 280);
    expect(log, isEmpty);
    await gesture.up();
    await tester.pump();
    expect(log, [('glow', 1.0)]);

    // Refused by the game: it goes back.
    await show(tester, busy: 'glow');
    expect(at(tester, 'knob').left, 280);
    await show(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(at(tester, 'knob').left, 180);

    // A tap on the line works too.
    log.clear();
    await tester.tapAt(on(tester, 152, 140));
    expect(log, [('glow', 0.25)]);
  });

  testWidgets('nothing can be used when it is off or busy', (tester) async {
    for (final busy in [null, 'hat']) {
      await show(tester, enabled: busy != null, busy: busy);
      await tester.tapAt(on(tester, 50, 50));
      await tester.tapAt(on(tester, 152, 140));
      await tester.dragFrom(on(tester, 200, 140), const Offset(80, 0));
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
    expect(tester.getSemantics(find.bySemanticsLabel('Glow')).value, '50%');
    expect(find.bySemanticsLabel('Page 2'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('names what the mouse is on, and moves nothing', (tester) async {
    await show(tester);
    final before = top(tester);
    expect(line(tester), 'Hold an item to see its name');
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: on(tester, 200, 30));
    for (final (x, y, text) in [
      (50.0, 50.0, 'Straw hat  ·  On'),
      (200.0, 140.0, 'Glow  ·  50%'),
      (370.0, 30.0, 'Page 2'),
      (200.0, 30.0, 'Hold an item to see its name'),
    ]) {
      await mouse.moveTo(on(tester, x, y));
      await tester.pump();
      expect(line(tester), text);
      expect(top(tester), before);
    }
    expect(log, isEmpty);
  });

  testWidgets('holding names an item without using it', (tester) async {
    await show(tester);
    await tester.longPressAt(on(tester, 50, 50));
    await tester.pump();
    expect(line(tester), 'Straw hat  ·  On');
    await tester.longPressAt(on(tester, 200, 140));
    await tester.pump();
    expect(line(tester), 'Glow  ·  50%');
    expect(log, isEmpty);

    // Held first, then moved: still a slider.
    final finger = await tester.startGesture(on(tester, 200, 140));
    await tester.pump(const Duration(seconds: 1));
    await finger.moveTo(on(tester, 300, 140));
    await tester.pump();
    expect(line(tester), 'Glow  ·  100%');
    await finger.up();
    expect(log, [('glow', 1.0)]);
  });

  testWidgets('a tap names the item too, also when the mod is off', (
    tester,
  ) async {
    await show(tester);
    await tester.tapAt(on(tester, 50, 50));
    await show(tester, values: const {'hat': 0, 'glow': 0.5});
    expect(line(tester), 'Straw hat  ·  Off');
    log.clear();
    await show(tester, enabled: false);
    await tester.tapAt(on(tester, 200, 140));
    await tester.pump();
    expect(line(tester), 'Glow  ·  50%');
    expect(log, isEmpty);
    // Another page: nothing touched there yet.
    await tester.tapAt(on(tester, 370, 30));
    await tester.pump();
    expect(line(tester), 'Hold an item to see its name');
  });

  testWidgets('the menu tab has both looks and remembers which', (
    tester,
  ) async {
    await show(tester, pad: true);
    expect(find.byType(MenuCanvas), findsNothing);
    await tester.tap(find.byTooltip('As in the game'));
    await tester.pump();
    expect(find.byType(MenuCanvas), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await show(tester, pad: true);
    expect(find.byType(MenuCanvas), findsOneWidget);
    await tester.tap(find.byTooltip('Tiles'));
    await tester.pump();
    expect(find.byType(MenuCanvas), findsNothing);
  });
}
