import 'package:moe_core/moe_core.dart';
import 'package:test/test.dart';

KeyBinding key(
  String type,
  Map<String, List<String>> vars, {
  String section = 'KeyToggleX',
  List<String> notes = const [],
}) => KeyBinding(
  section: section,
  keys: const ['x'],
  back: const [],
  type: type,
  variables: vars,
  notes: notes,
);

void main() {
  test('look index from values', () {
    final k = key('cycle', {
      r'$a': ['0', '1', '2'],
      r'$B': ['0', '0', '1'],
    });
    expect(k.lookCount, 3);
    expect(k.lookIndexOf({r'$a': 1, r'$b': 0}), 1);
    expect(k.lookIndexOf({r'$a': 2, r'$b': 1}), 2);
    expect(k.lookIndexOf({r'$a': 0}), 0);
    expect(k.lookIndexOf({r'$a': 5}), -1);
  });

  test('on/off keys', () {
    expect(
      key('toggle', {
        r'$a': ['1'],
      }).isOnOff,
      isTrue,
    );
    expect(
      key('toggle', {
        r'$a': ['1'],
      }).onIndex,
      0,
    );
    final c = key('cycle', {
      r'$a': ['1', '0'],
    });
    expect(c.isOnOff, isTrue);
    expect(c.onIndex, 0);
    expect(
      key('cycle', {
        r'$a': ['0', '1'],
      }).onIndex,
      1,
    );
    expect(
      key('cycle', {
        r'$a': ['1', '2'],
      }).isOnOff,
      isFalse,
    );
    expect(
      key('cycle', {
        r'$a': ['0', '1', '2'],
      }).isOnOff,
      isFalse,
    );
  });

  test('two-look cycle is on/off only when it says so', () {
    final vars = {
      r'$a': ['0', '1'],
    };
    expect(key('cycle', vars, section: 'KeySwapOutfit').isOnOff, isFalse);
    expect(key('cycle', vars, section: 'KeyHatOnOff').isOnOff, isTrue);
    expect(key('cycle', vars, section: 'KeyHat_On_Off').isOnOff, isTrue);
    expect(key('cycle', vars, section: 'KeyToggleHat').isOnOff, isTrue);
    expect(
      key('cycle', vars, section: 'KeyHat', notes: ['Hat On/Off']).isOnOff,
      isTrue,
    );
    expect(
      key('cycle', vars, section: 'KeyHat', notes: ['toggle the hat']).isOnOff,
      isTrue,
    );
    expect(
      key('cycle', vars, section: 'KeyHat', notes: ['Swap hat']).isOnOff,
      isFalse,
    );
  });

  test('next look', () {
    final c = key('cycle', {
      r'$a': ['0', '1', '2'],
    });
    expect(c.nextLook(2), 0);
    expect(c.nextLook(0, reverse: true), 2);
    expect(c.nextLook(-1), 0);
    final t = key('toggle', {
      r'$a': ['1'],
    });
    expect(t.nextLook(-1), 0);
    expect(t.nextLook(0), -1);
  });

  test('persist variables and d3dx_user.ini', () {
    final ini = MigotoIni.parse('''
[Constants]
global persist \$swapvar = 0
global \$active = 0
persist global \$Other = 1
[KeySwap]
key = x
\$swapvar = 0,1
''');
    expect(persistVariables(ini), {r'$swapvar', r'$other'});
    final saved = parseD3dxUser(r'''
; header
[Constants]
$\mods\a b\x.ini\swapvar = 1
$\zzmiv1\first_run = 0
''');
    final k = d3dxUserKey('Mods/A b/x.ini', r'$SwapVar');
    expect(k, r'$\mods\a b\x.ini\swapvar');
    expect(saved[k], 1);
  });

  test('presses to a look', () {
    final c = key('cycle', {
      r'$a': ['0', '1', '2', '3'],
    });
    expect(pressesToLook(c, 0, 2, hasBack: false), (
      presses: 2,
      reverse: false,
    ));
    expect(pressesToLook(c, 0, 3, hasBack: false), (
      presses: 3,
      reverse: false,
    ));
    expect(pressesToLook(c, 0, 3, hasBack: true), (presses: 1, reverse: true));
    expect(pressesToLook(c, 2, 2, hasBack: true), (presses: 0, reverse: false));
    expect(pressesToLook(c, -1, 1, hasBack: false), (
      presses: 2,
      reverse: false,
    ));
    expect(pressesToLook(c, 0, 4, hasBack: false), isNull);
    expect(pressesToLook(c, 0, -1, hasBack: false), isNull);
    final t = key('toggle', {
      r'$a': ['1'],
    });
    expect(pressesToLook(t, -1, 0, hasBack: false), (
      presses: 1,
      reverse: false,
    ));
    expect(pressesToLook(t, 0, -1, hasBack: false), (
      presses: 1,
      reverse: false,
    ));
    expect(pressesToLook(t, 0, 0, hasBack: false), (
      presses: 0,
      reverse: false,
    ));
    expect(
      pressesToLook(
        key('hold', {
          r'$a': ['1'],
        }),
        0,
        0,
        hasBack: false,
      ),
      isNull,
    );
  });
}
