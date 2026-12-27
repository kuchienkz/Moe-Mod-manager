import 'migoto_ini.dart';

enum KeyModifier { ctrl, alt, shift, win }

/// One 3DMigoto key spec, e.g. `no_modifiers VK_F10` or `ctrl alt x`:
/// a virtual-key code plus the modifiers to hold. 3DMigoto matches when
/// the key goes down with the required modifiers held; `no_*` words only
/// say which modifiers must *not* be held, so pressing just [modifiers] and
/// the key always matches.
final class KeySpec {
  const KeySpec(this.vk, {this.modifiers = const {}, this.held = const []});

  /// Windows virtual-key code.
  final int vk;

  /// Modifiers to hold while pressing [vk].
  final Set<KeyModifier> modifiers;

  /// Other keys (virtual-key codes) to hold too: the app's own chords, see
  /// `MenuBridge`.
  final List<int> held;

  /// Parses a spec. Returns null for empty or unknown keys.
  static KeySpec? tryParse(String spec) {
    final words = spec
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return null;
    final mods = <KeyModifier>{};
    for (final w in words.take(words.length - 1)) {
      switch (w.toLowerCase()) {
        case 'ctrl' || 'lctrl' || 'rctrl' || 'control':
          mods.add(KeyModifier.ctrl);
        case 'alt' || 'lalt' || 'ralt' || 'menu':
          mods.add(KeyModifier.alt);
        case 'shift' || 'lshift' || 'rshift':
          mods.add(KeyModifier.shift);
        case 'win' || 'lwin' || 'rwin' || 'windows':
          mods.add(KeyModifier.win);
        case final other when other.startsWith('no_'):
          break; // Must not be held: we hold nothing extra.
        default:
          return null;
      }
    }
    final vk = virtualKey(words.last);
    return vk == null ? null : KeySpec(vk, modifiers: mods);
  }

  /// Virtual-key code for a 3DMigoto key name: `VK_F10`, `F10`, `x`, `5`,
  /// `0x79`.
  static int? virtualKey(String name) {
    final n = name.trim().toUpperCase();
    if (n.isEmpty) return null;
    if (n.startsWith('0X')) return int.tryParse(n.substring(2), radix: 16);
    if (n.length == 1) {
      final c = n.codeUnitAt(0);
      final isAlnum = (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A);
      if (isAlnum) return c; // VK codes of A-Z and 0-9 are their ASCII.
      return _punctuation[n];
    }
    final bare = n.startsWith('VK_') ? n.substring(3) : n;
    if (RegExp(r'^F([1-9]|1\d|2[0-4])$').hasMatch(bare)) {
      return 0x6F + int.parse(bare.substring(1)); // F1 = 0x70.
    }
    if (RegExp(r'^NUMPAD\d$').hasMatch(bare)) {
      return 0x60 + int.parse(bare.substring(6));
    }
    if (bare.length == 1) return virtualKey(bare);
    return _named[bare];
  }

  /// Readable label, e.g. `Ctrl+Alt+F5`.
  String get label {
    final parts = [
      for (final m in KeyModifier.values)
        if (modifiers.contains(m))
          switch (m) {
            KeyModifier.ctrl => 'Ctrl',
            KeyModifier.alt => 'Alt',
            KeyModifier.shift => 'Shift',
            KeyModifier.win => 'Win',
          },
      for (final k in held) keyName(k),
      keyName(vk),
    ];
    return parts.join('+');
  }

  static String keyName(int vk) {
    if (vk >= 0x70 && vk <= 0x87) return 'F${vk - 0x6F}';
    if (vk >= 0x60 && vk <= 0x69) return 'Num ${vk - 0x60}';
    if ((vk >= 0x30 && vk <= 0x39) || (vk >= 0x41 && vk <= 0x5A)) {
      return String.fromCharCode(vk);
    }
    for (final e in _punctuation.entries) {
      if (e.value == vk) return e.key;
    }
    for (final e in _named.entries) {
      if (e.value == vk) {
        final s = e.key.toLowerCase();
        return s[0].toUpperCase() + s.substring(1);
      }
    }
    return '0x${vk.toRadixString(16).toUpperCase()}';
  }

  @override
  bool operator ==(Object other) =>
      other is KeySpec &&
      other.vk == vk &&
      other.modifiers.length == modifiers.length &&
      other.modifiers.containsAll(modifiers) &&
      other.held.length == held.length &&
      other.held.toSet().containsAll(held);

  @override
  int get hashCode => Object.hash(
    vk,
    Object.hashAllUnordered(modifiers),
    Object.hashAllUnordered(held),
  );

  @override
  String toString() => label;

  static const _punctuation = {
    ';': 0xBA,
    '=': 0xBB,
    ',': 0xBC,
    '-': 0xBD,
    '.': 0xBE,
    '/': 0xBF,
    '`': 0xC0,
    '[': 0xDB,
    r'\': 0xDC,
    ']': 0xDD,
    "'": 0xDE,
  };

  static const _named = {
    'BACK': 0x08,
    'BACKSPACE': 0x08,
    'TAB': 0x09,
    'CLEAR': 0x0C,
    'RETURN': 0x0D,
    'ENTER': 0x0D,
    'SHIFT': 0x10,
    'CONTROL': 0x11,
    'MENU': 0x12,
    'PAUSE': 0x13,
    'CAPITAL': 0x14,
    'ESCAPE': 0x1B,
    'SPACE': 0x20,
    'PRIOR': 0x21,
    'PAGEUP': 0x21,
    'NEXT': 0x22,
    'PAGEDOWN': 0x22,
    'END': 0x23,
    'HOME': 0x24,
    'LEFT': 0x25,
    'UP': 0x26,
    'RIGHT': 0x27,
    'DOWN': 0x28,
    'INSERT': 0x2D,
    'DELETE': 0x2E,
    'MULTIPLY': 0x6A,
    'ADD': 0x6B,
    'SEPARATOR': 0x6C,
    'SUBTRACT': 0x6D,
    'DECIMAL': 0x6E,
    'DIVIDE': 0x6F,
    'NUMLOCK': 0x90,
    'SCROLL': 0x91,
    'OEM_1': 0xBA,
    'OEM_PLUS': 0xBB,
    'OEM_COMMA': 0xBC,
    'OEM_MINUS': 0xBD,
    'OEM_PERIOD': 0xBE,
    'OEM_2': 0xBF,
    'OEM_3': 0xC0,
    'OEM_4': 0xDB,
    'OEM_5': 0xDC,
    'OEM_6': 0xDD,
    'OEM_7': 0xDE,
  };
}

/// The key that makes 3DMigoto reload mods, from the importer's
/// `d3dx.ini`: `reload_config` (re-reads every ini), else `reload_fixes`.
/// F10 if neither is set or readable.
KeySpec reloadKeyFromD3dx(String text) {
  final ini = MigotoIni.parse(text);
  for (final key in const ['reload_config', 'reload_fixes']) {
    for (final s in ini.sections) {
      if (s.nameLower != 'hunting') continue;
      final value = s.valueOf(key);
      if (value == null) continue;
      if (KeySpec.tryParse(value) case final spec?) return spec;
    }
  }
  return defaultReloadKey;
}

const defaultReloadKey = KeySpec(0x79); // F10

/// What the hotkey pad needs from a `[Key*]` section.
extension KeyBindingPad on KeyBinding {
  /// The first keyboard key of the section (or of its `back` keys), or
  /// null if it only has mouse or controller keys.
  KeySpec? keySpec({bool reverse = false}) {
    for (final raw in reverse ? back : keys) {
      if (KeySpec.tryParse(raw) case final spec?) return spec;
    }
    return null;
  }

  /// Can go backwards (a `cycle` with `back` keys).
  bool get hasBack => keySpec(reverse: true) != null;

  /// Readable name from the section: `KeySwapOutfit` → `Swap outfit`,
  /// `KeyMenu.ResetPosition` → `Menu reset position`, `KeySwap2` →
  /// `Swap 2`. A merged Previous/Next pair drops those words:
  /// `KeyNextOutfit` → `Outfit`.
  String get label {
    var name = section;
    if (name.length > 3 && name.toLowerCase().startsWith('key')) {
      name = name.substring(3);
    }
    var words = name
        .replaceAll(RegExp(r'[._\-]+'), ' ')
        .replaceAllMapped(
          RegExp(r'([a-z])([A-Z0-9])'),
          (m) => '${m[1]} ${m[2]}',
        )
        .replaceAllMapped(
          RegExp(r'([0-9])([A-Za-z])'),
          (m) => '${m[1]} ${m[2]}',
        )
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (backSection != null) {
      final kept = [
        for (final w in words)
          if (!RegExp(r'^(next|forward)$', caseSensitive: false).hasMatch(w)) w,
      ];
      if (kept.isNotEmpty) words = kept;
    }
    if (words.isEmpty) return section;
    return [
      words.first[0].toUpperCase() + words.first.substring(1),
      for (final w in words.skip(1))
        w.length > 1 && w == w.toUpperCase() ? w : w.toLowerCase(),
    ].join(' ');
  }
}
