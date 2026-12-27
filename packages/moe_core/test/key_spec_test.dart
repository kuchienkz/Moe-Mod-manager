import 'package:moe_core/moe_core.dart';
import 'package:test/test.dart';

void main() {
  test('parses 3DMigoto key specs', () {
    expect(KeySpec.tryParse('no_modifiers VK_F10'), const KeySpec(0x79));
    expect(KeySpec.tryParse('F10'), const KeySpec(0x79));
    expect(KeySpec.tryParse('x'), const KeySpec(0x58));
    expect(KeySpec.tryParse('VK_NUMPAD3'), const KeySpec(0x63));
    expect(KeySpec.tryParse('0x7A'), const KeySpec(0x7A));
    expect(
      KeySpec.tryParse('no_ctrl alt shift VK_UP'),
      const KeySpec(0x26, modifiers: {KeyModifier.alt, KeyModifier.shift}),
    );
    expect(KeySpec.tryParse(''), isNull);
    expect(KeySpec.tryParse('VK_NOPE'), isNull);
    expect(KeySpec.tryParse('hyper F1'), isNull);
  });

  test('labels', () {
    expect(KeySpec.tryParse('ctrl alt VK_F5')!.label, 'Ctrl+Alt+F5');
    expect(KeySpec.tryParse('VK_NUMPAD0')!.label, 'Num 0');
    expect(KeySpec.tryParse('VK_LEFT')!.label, 'Left');
    expect(KeySpec.tryParse(';')!.label, ';');
  });

  test('reload key from d3dx.ini', () {
    const ini = '''
[Hunting]
hunting = 0
reload_fixes = no_modifiers VK_F10
; reload_config = F9
reload_config = no_modifiers ctrl VK_F11
[Other]
reload_config = F1
''';
    expect(reloadKeyFromD3dx(ini).label, 'Ctrl+F11');
    expect(reloadKeyFromD3dx('[Hunting]\nreload_fixes = F8').label, 'F8');
    expect(reloadKeyFromD3dx('').label, 'F10');
  });

  test('key binding labels and keys for the hotkey pad', () {
    KeyBinding kb(
      String section,
      List<String> keys, [
      List<String> back = const [],
    ]) => KeyBinding(
      section: section,
      keys: keys,
      back: back,
      type: 'cycle',
      variables: const {},
    );
    expect(kb('KeySwapOutfit', ['x']).label, 'Swap outfit');
    expect(kb('KeyMenu.ResetPosition', ['x']).label, 'Menu reset position');
    expect(kb('KeySwap2', ['x']).label, 'Swap 2');
    expect(kb('KeyUI', ['x']).label, 'UI');
    expect(kb('Key', ['x']).label, 'Key');
    final mouse = kb(
      'KeyClick',
      ['no_ctrl VK_LBUTTON', 'ctrl z'],
      ['VK_LBUTTON'],
    );
    expect(mouse.keySpec()!.label, 'Ctrl+Z');
    expect(mouse.hasBack, isFalse);
    expect(kb('KeyMouse', ['VK_RBUTTON']).keySpec(), isNull);
  });
}
