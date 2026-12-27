import 'dart:convert';

import 'package:moe_core/moe_core.dart';
import 'package:test/test.dart';

const _sample = '''﻿; Example mod
namespace = example

[Constants]
global persist \$swapvar = 0

[KeySwapOutfit]
condition = \$active == 1
key = VK_DOWN
key = x
back = VK_UP
type = cycle
\$swapvar = 0,1, 2

[TextureOverrideBodyIB]
hash = 1A2B3C4D
match_first_index = 0

[textureoverrideHead]
HASH = deadbeef

[ShaderOverrideIgnored]
hash = 0123456789abcdef

[KeyNoKeyLine]
type = toggle
''';

void main() {
  group('MigotoIni', () {
    final ini = MigotoIni.parse(_sample);

    test('reads sections, ignores comments, BOM and global lines', () {
      expect(ini.sections.map((s) => s.name), [
        'Constants',
        'KeySwapOutfit',
        'TextureOverrideBodyIB',
        'textureoverrideHead',
        'ShaderOverrideIgnored',
        'KeyNoKeyLine',
      ]);
    });

    test('collects texture override hashes only, lower-cased', () {
      expect(ini.textureOverrideHashes, {'1a2b3c4d', 'deadbeef'});
    });

    test('collects key bindings with repeated keys and variables', () {
      final bindings = ini.keyBindings;
      expect(bindings, hasLength(1));
      final b = bindings.single;
      expect(b.section, 'KeySwapOutfit');
      expect(b.keys, ['VK_DOWN', 'x']);
      expect(b.back, ['VK_UP']);
      expect(b.type, 'cycle');
      expect(b.variables, {
        r'$swapvar': ['0', '1', '2'],
      });
    });

    test('key binding survives JSON round trip', () {
      final b = ini.keyBindings.single;
      final again = KeyBinding.fromJson(b.toJson());
      expect(again.toJson(), b.toJson());
    });
  });

  group('key comments and Previous/Next pairs', () {
    test('comments go to the section below them', () {
      final ini = MigotoIni.parse('''
[Constants]
global \$hat = 1

; Hat on/off
[KeyHat]
key = h
type = cycle
; second line
\$hat = 0,1
''');
      final k = ini.keyBindings.single;
      expect(k.notes, ['Hat on/off', 'second line']);
      expect(k.isOnOff, isTrue);
      expect(KeyBinding.fromJson(k.toJson()).notes, k.notes);
    });

    test('folds a Previous key into its Next key', () {
      final ini = MigotoIni.parse('''
[KeyPrevOutfit]
key = VK_LEFT
type = cycle
\$swap = 3,2,1,0
[KeyNextOutfit]
key = VK_RIGHT
type = cycle
\$swap = 0,1,2,3
[KeyHat]
key = h
type = cycle
\$hat = 0,1
''');
      final keys = ini.keyBindings;
      expect(keys.map((k) => k.section), ['KeyNextOutfit', 'KeyHat']);
      final k = keys.first;
      expect(k.keys, ['VK_RIGHT']);
      expect(k.back, ['VK_LEFT']);
      expect(k.backSection, 'KeyPrevOutfit');
      expect(k.hasBack, isTrue);
      expect(k.label, 'Outfit');
      expect(KeyBinding.fromJson(k.toJson()).backSection, 'KeyPrevOutfit');
    });

    test('pairs by values alone, any rotation', () {
      final keys = MigotoIni.parse('''
[KeySwapA]
key = 1
type = cycle
\$a = 0,1,2
\$b = 5,6,7
[KeySwapB]
key = 2
type = cycle
\$b = 5,7,6
\$A = 0,2,1
''').keyBindings;
      expect(keys.single.section, 'KeySwapA');
      expect(keys.single.back, ['2']);
    });

    test('keeps keys that do not walk back', () {
      List<String> sections(String text) => [
        for (final k in MigotoIni.parse(text).keyBindings) k.section,
      ];
      // Same order: two Next keys.
      expect(
        sections('''
[KeyA]
key = 1
type = cycle
\$a = 0,1,2
[KeyB]
key = 2
type = cycle
\$a = 0,1,2
'''),
        ['KeyA', 'KeyB'],
      );
      // Two looks and no Prev/Next names: cannot tell.
      expect(
        sections('''
[KeyA]
key = 1
type = cycle
\$a = 0,1
[KeyB]
key = 2
type = cycle
\$a = 1,0
'''),
        ['KeyA', 'KeyB'],
      );
      // Two looks named Prev/Next: a pair.
      expect(
        sections('''
[KeyNext]
key = 1
type = cycle
\$a = 0,1
[KeyPrev]
key = 2
type = cycle
\$a = 1,0
'''),
        ['KeyNext'],
      );
    });
  });

  group('raw keys', () {
    const text = '''
[KeyPrevOutfit]
key = VK_LEFT
type = cycle
\$swap = 3,2,1,0
[KeyNextOutfit]
key = VK_RIGHT
back = VK_DOWN
type = cycle
\$swap = 0,1,2,3
[KeyHat]
key = h
type = cycle
\$hat = 0,1
''';

    test('the PC list splits back into the sections as written', () {
      final ini = MigotoIni.parse(text);
      final merged = [for (final k in ini.keyBindings) k.inFile('a.ini')];
      expect(merged, hasLength(2));
      final raw = rawKeysOf(merged);
      expect(raw.map((r) => r.key.section), [
        'KeyPrevOutfit',
        'KeyNextOutfit',
        'KeyHat',
      ]);
      expect(raw.map((r) => r.key.file).toSet(), {'a.ini'});
      // Each as written: Next keeps its own back key only.
      expect(raw[0].key.keys, ['VK_LEFT']);
      expect(raw[1].key.back, ['VK_DOWN']);
      expect(raw[1].key.backSection, isNull);
      // Previous is pressed as Next going back; the rest as themselves.
      expect(identical(raw[0].pressAs, merged.first), isTrue);
      expect(raw[0].reverse, isTrue);
      expect(raw[1].reverse, isFalse);
      expect(identical(raw[2].pressAs, merged.last), isTrue);
      // As the same list unmerged.
      expect(
        raw.map((r) => (r.key.section, r.key.line)),
        ini.rawKeyBindings.map((k) => (k.section, k.line)),
      );
    });

    test('survive the trip to the phone', () {
      final merged = [
        for (final k in MigotoIni.parse(text).keyBindings) k.inFile('a.ini'),
      ];
      final back = [
        for (final k in merged)
          KeyBinding.fromJson(
            jsonDecode(jsonEncode(k.toJson())) as Map<String, Object?>,
          ),
      ];
      expect(
        rawKeysOf(back).map((r) => (r.key.section, r.key.file, r.reverse)),
        rawKeysOf(merged).map((r) => (r.key.section, r.key.file, r.reverse)),
      );
    });

    test('files keep their order; an older PC sends what it has', () {
      final a = MigotoIni.parse('[KeyB]\nkey = b\n').keyBindings.single;
      final b = MigotoIni.parse('[KeyA]\nkey = a\n').keyBindings.single;
      final raw = rawKeysOf([a.inFile('z.ini'), b.inFile('a.ini')]);
      expect(raw.map((r) => r.key.file), ['z.ini', 'a.ini']);
      final old = KeyBinding(
        section: 'KeyNextX',
        keys: const ['x'],
        back: const ['y'],
        type: 'cycle',
        variables: const {},
        backSection: 'KeyPrevX',
      );
      expect(rawKeysOf([old]).single.key.section, 'KeyNextX');
    });
  });

  group('ModFolderName', () {
    test('detects disabled prefixes case-insensitively', () {
      expect(ModFolderName.isDisabled('DISABLED_Ellen'), isTrue);
      expect(ModFolderName.isDisabled('disabled Ellen'), isTrue);
      expect(ModFolderName.isDisabled('Ellen'), isFalse);
    });

    test('enable strips any prefix variant', () {
      expect(ModFolderName.enabledName('DISABLED_Ellen'), 'Ellen');
      expect(ModFolderName.enabledName('Disabled-Ellen'), 'Ellen');
      expect(ModFolderName.enabledName('disabledEllen'), 'Ellen');
      expect(ModFolderName.enabledName('Ellen'), 'Ellen');
    });

    test('disable normalizes and never double-prefixes', () {
      expect(ModFolderName.disabledName('Ellen'), 'DISABLED_Ellen');
      expect(ModFolderName.disabledName('disabled Ellen'), 'DISABLED_Ellen');
      expect(ModFolderName.disabledName('DISABLED_Ellen'), 'DISABLED_Ellen');
    });
  });

  test('builtin games have unique ids', () {
    final ids = BuiltinGames.all.map((g) => g.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
    expect(BuiltinGames.byId('zzz')?.id, 'zzz');
  });
}
