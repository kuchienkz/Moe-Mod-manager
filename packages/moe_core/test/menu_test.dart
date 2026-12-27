import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:moe_core/moe_core.dart';
import 'package:test/test.dart';

String _fixture() {
  // Run from the package or from the workspace.
  for (final base in ['', 'packages/moe_core/']) {
    final f = File('${base}test/fixtures/garden_menu.ini');
    if (f.existsSync()) return f.readAsStringSync().replaceAll('\r\n', '\n');
  }
  throw StateError('No fixture');
}

void main() {
  final ini = _fixture();
  final script = MenuReader.read(ini, file: 'Garden.ini')!;
  final menu = script.menu;

  group('reading', () {
    test('finds every item, what it is and what it is called', () {
      expect(menu.file, 'Garden.ini');
      expect(menu.openLabel, 'H');
      expect(
        [for (final i in menu.items) (i.label, i.kind)],
        [
          ('Hat', MenuItemKind.button),
          ('Scarf', MenuItemKind.button),
          ('Boots', MenuItemKind.button),
          ('Gloves', MenuItemKind.button),
          ('Glow', MenuItemKind.slider),
          ('Dress up', MenuItemKind.action),
        ],
      );
      expect(menu.sections.map((s) => s.title), ['Outfit', 'Extras']);
    });

    test('knows the values and which are off', () {
      final hat = menu.item('hat')!;
      expect(hat.values, [0, 1]);
      expect(hat.off, [0]);
      expect(hat.isSwitch, isTrue);
      expect(hat.isOn(1), isTrue);
      expect(hat.after(1), 0);
      final boots = menu.item('boots')!;
      expect(boots.values, [0, 1, 2]);
      expect(boots.isSwitch, isFalse);
      expect(boots.isOn(1), isNull);
      expect(boots.after(2), 0);
      final glow = menu.item('glow')!;
      expect(glow.values, hasLength(MenuReader.sliderStops));
      expect((glow.values.first, glow.values.last), (0, 1));
      expect(glow.indexOf(0.52), 10);
    });

    test('finds the pictures', () {
      expect(script.iconFile('hat'), 'icons/hat.png');
      expect(script.iconFile('glow'), isNull);
    });

    test('a slider that only follows the cursor on its line', () {
      final other = ini.replaceFirst(r'if $drag', r'if $drag && $hover == 5');
      expect(other, isNot(ini));
      final glow = MenuReader.read(other, file: 'a.ini')!.menu.item('glow')!;
      expect(glow.kind, MenuItemKind.slider);
      expect(glow.values.first, lessThan(0.05));
      expect(glow.values.last, greaterThan(0.95));
    });

    test('no menu: plain keys, or only a picture to look at', () {
      expect(
        MenuReader.read(
          '[Constants]\nglobal persist \$a = 0\n'
          '[KeyA]\nkey = 1\ntype = cycle\n\$a = 0,1\n',
          file: 'a.ini',
        ),
        isNull,
      );
      final picture = r'''
[Constants]
global $help = 0
global persist $x = 0.2
[KeyHelp]
key = h
type = cycle
$help = 0,1
[KeyMove]
key = VK_LBUTTON
run = CommandListMove
[CommandListMove]
if $help
  $x = cursor_x
endif
[Present]
if $help
  x87 = 0.3
  y87 = 0.3
  z87 = $x
  w87 = 0.2
  ps-t100 = ResourceHelp
  run = CustomShaderHelp
endif
[CustomShaderHelp]
topology = triangle_strip
Draw = 4, 0
[ResourceHelp]
filename = help.png
''';
      expect(MenuReader.read(picture, file: 'a.ini'), isNull);
    });

    test('broken files do not throw', () {
      for (var i = 0; i < ini.length; i += 211) {
        MenuReader.read(ini.substring(0, i), file: 'a.ini');
      }
      final lines = ini.split('\n');
      for (var i = 0; i < lines.length; i += 9) {
        MenuReader.read(([...lines]..removeAt(i)).join('\n'), file: 'a.ini');
      }
    });

    test('can be read in the background', () async {
      final s = await Isolate.run(() => MenuReader.read(ini, file: 'a.ini'));
      expect(s!.items, hasLength(6));
      expect(s.apply('hat', 0, s.defaults), {r'$hat': 0});
    });
  });

  group('using', () {
    test('a button and a slider go to a value', () {
      expect(script.apply('hat', 0, script.defaults), {r'$hat': 0});
      expect(script.apply('boots', 2, script.defaults), {r'$boots': 2});
      expect(script.apply('glow', 0.75, script.defaults), {r'$glow': 0.75});
      // Set again even if it is there: the app may be wrong about that.
      expect(script.apply('hat', 1, script.defaults), {r'$hat': 1});
    });

    test('an action does what the mod does', () {
      final now = {...script.defaults, r'$hat': 0.0};
      final id = menu.items.last.id;
      expect(script.apply(id, null, now), {
        r'$hat': 1,
        r'$scarf': 1,
        r'$boots': 2,
      });
    });

    test('nothing for an item or value it does not have', () {
      expect(script.apply('cape', 1, script.defaults), isNull);
      expect(script.apply('boots', 7, script.defaults), isNull);
    });
  });

  test('says what an item is set to', () {
    String? says(String id, double? v) => menu.item(id)!.stateText(v);
    expect(
      [says('hat', 1), says('hat', 0), says('hat', null)],
      ['On', 'Off', null],
    );
    expect([says('boots', 1), says('boots', null)], ['2 of 3', '3 looks']);
    expect([says('glow', 0.52), says('glow', null)], ['50%', null]);
    expect(menu.items.last.stateText(null), isNull);
  });

  group('as in the game', () {
    test('has every picture and button in its place', () {
      final opacity = {
        for (final MapEntry(:key, :value) in script.shaderFiles.entries)
          key: value == 'draw_off.hlsl' ? 0.2 : 1.0,
      };
      expect(opacity.values, contains(0.2));
      final view = script.view(script.defaults, opacity: opacity)!;
      // From 0.10, 0.20 to 0.45, 0.68 of 1920 by 1080.
      expect(view.width, closeTo(672, 0.2));
      expect(view.height, closeTo(518.4, 0.2));
      final page = view.pages.single;
      expect(
        [for (final q in page.pictures) (q.texture, q.opacity)],
        [
          ('resourcehaticon', 1),
          ('resourcescarficon', 0.2),
          ('resourceboots0icon', 1),
          ('resourceglovesicon', 1),
          ('resourceglowicon', 1),
          ('resourcedressupicon', 1),
        ],
      );
      expect(script.textureFile('resourcescarficon'), 'icons/scarf.png');
      final scarf = page.pictures[1].at;
      expect(
        [scarf.x, scarf.y, scarf.w, scarf.h],
        [
          for (final n in [192, 0, 96, 86.4]) closeTo(n, 0.2),
        ],
      );
      expect(
        page.spots.map((s) => s.item),
        unorderedEquals([for (final i in menu.items) i.id]),
      );
      final spot = page.spots.firstWhere((s) => s.item == 'scarf').at;
      expect(spot.x, closeTo(scarf.x, 6));
      expect(spot.w, closeTo(scarf.w, 12));
    });

    test('follows the values', () {
      final view = script.view({...script.defaults, r'$boots': 2})!;
      expect(view.pages.single.pictures[2].texture, 'resourceboots2icon');
    });

    test('leaves out pictures the app cannot show', () {
      final view = script.view(
        script.defaults,
        hasTexture: (t) => t != 'resourcehaticon',
      )!;
      expect(view.pages.single.pictures, hasLength(5));
      expect(script.view(script.defaults, hasTexture: (_) => false), isNull);
    });

    test('knows where a knob goes, and survives the wire', () {
      final knob = MenuReader.read(
        ini.replaceFirst('ps-t100 = ResourceGlowIcon\n', '''
ps-t100 = ResourceGlowIcon
run = CustomShaderIcon
x87 = 0.02
z87 = 0.09 + 0.3 * \$glow
ps-t100 = ResourceKnob
'''),
        file: 'Garden.ini',
      )!;
      for (final glow in [0.0, 0.5, 1.0]) {
        final view = MenuView.fromJson(
          jsonDecode(
            jsonEncode(
              knob.view({...knob.defaults, r'\$glow': glow})!.toJson(),
            ),
          ) as Map<String, Object?>,
        );
        final page = view.pages.single;
        final q = page.pictures.firstWhere((q) => q.texture == 'resourceknob');
        expect(q.slider, 'glow');
        final left = page.pictures
            .map((p) => p.at.x)
            .reduce((a, b) => a < b ? a : b);
        expect(q.placeAt(1).x - q.placeAt(0).x, closeTo(576, 1));
        expect(q.placeAt(0).x, closeTo(left, 0.2));
        final track = page.spots.firstWhere((s) => s.item == 'glow').at;
        expect(track.w, closeTo(576, 1));
        expect(track.h, greaterThan(80));
      }
    });

    test('reads how see-through a shader is', () {
      double of(String line) => MenuScript.opacityOf('''
void main(out float4 result : SV_Target0) {
  $line
}''');
      expect(of('result.a *= 0.2;'), 0.2);
      expect(of('result.w = result.w * .35f;'), 0.35);
      expect(of('result = tex.Sample(s, uv);'), 1);
      expect(of('// result.a *= 0.2;'), 1);
    });
  });

  group('the bridge file', () {
    BridgeMenu menuOf(String id, [String ns = r'Mods\Garden\a.ini']) =>
        script.forBridge(id, ns);

    test('sets every value the menu can set, each with its own chord', () {
      final bridge = MenuBridge.build([menuOf('m')]);
      expect(bridge.leftOut, isEmpty);
      final chords = <KeySpec>{};
      for (final MapEntry(key: name, value: values) in menuOf(
        'm',
      ).values.entries) {
        for (final v in values) {
          chords.add(bridge.keyFor('m', name, v)!);
        }
      }
      expect(chords, hasLength(2 + 2 + 3 + 2 + 21));
      expect(bridge.text, contains('\$\\Mods\\Garden\\a.ini\\boots = 2\n'));
      expect(bridge.text, contains('post \$stamp = ${bridge.stamp}\n'));
      expect(bridge.keyFor('m', r'$boots', 5), isNull);
      expect(bridge.keyFor('x', r'$boots', 1), isNull);
      // The app reads it with the same rules.
      final parsed = MigotoIni.parse(bridge.text);
      expect(parsed.namespace, 'MoeMenuBridge');
      expect(parsed.keyBindings, hasLength(chords.length));
    });

    test('is the same for the same mods, in any order', () {
      final a = MenuBridge.build([menuOf('a'), menuOf('b', r'Mods\b.ini')]);
      final b = MenuBridge.build([menuOf('b', r'Mods\b.ini'), menuOf('a')]);
      expect(a.text, b.text);
      expect(MenuBridge.build([menuOf('a')]).stamp, isNot(a.stamp));
      expect(MenuBridge.build(const []).isEmpty, isTrue);
    });

    test('leaves out what 3DMigoto cannot name, and what does not fit', () {
      final bad = MenuBridge.build([menuOf('m', r'Mods\Hat, scarf\a.ini')]);
      expect(bad.leftOut, {'m'});
      expect(bad.isEmpty, isTrue);
      final many = MenuBridge.build([
        for (var i = 0; i < 100; i++)
          menuOf('m${'$i'.padLeft(3, '0')}', 'Mods\\$i.ini'),
      ]);
      expect(many.leftOut, hasLength(100 - MenuBridge.maxCodes ~/ 30));
    });
  });

  test('goes over the wire', () {
    final mod = ModSummary(
      id: 'm',
      gameId: 'g',
      name: 'Garden',
      relativePath: 'Garden',
      enabled: true,
      rev: 1,
      menu: menu,
      menuState: const {'hat': 1, 'glow': 0.5},
      menuStamp: 7,
    );
    final back = ModSummary.fromJson(
      jsonDecode(jsonEncode(mod.toJson())) as Map<String, Object?>,
    );
    expect(back.menu!.toJson(), menu.toJson());
    expect(back.menu!.openLabel, 'H');
    expect(back.menuState, {'hat': 1.0, 'glow': 0.5});
    expect(back.menuStamp, 7);
  });

  test('a menu opened with modifiers only', () {
    const m = ModMenu(file: 'a', openKeys: ['CTRL ALT'], items: []);
    expect(m.openLabel, 'Ctrl+Alt');
  });
}
