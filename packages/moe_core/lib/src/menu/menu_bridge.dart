import '../ini/key_spec.dart';

/// What [MenuBridge] needs of one active mod with a menu.
final class BridgeMenu {
  const BridgeMenu({
    required this.modId,
    required this.namespace,
    required this.values,
    this.twins = const {},
    this.shaders = const {},
  });

  final String modId;

  /// How 3DMigoto names the ini: its path from the importer folder
  /// (`Mods\x\a.ini`), or its own `namespace =`.
  final String namespace;

  /// The values each variable (`$x`) can be put on.
  final Map<String, List<double>> values;

  /// Variables to set along with one, to the same value.
  final Map<String, List<String>> twins;

  /// The mod's `[CustomShader*]` sections to run after setting one.
  final Map<String, Set<String>> shaders;

  /// 3DMigoto splits names at commas and lines at the first `=`: a mod in
  /// such a folder cannot be reached (nor save its own settings).
  bool get reachable => !namespace.contains(RegExp('[,=;]'));
}

/// The ini file that lets the app set variables of mods in the running
/// game.
///
/// A menu in the game is used with the mouse, so there is no key to press
/// for it. But any ini file can set the variables of another
/// (`$\namespace\name = 1`), so the app puts one of its own at the top of
/// the Mods folder, with a `[Key*]` section for every value a menu can set.
/// The mods themselves stay as they are.
///
/// Its keys are chords of F13 to F24, which no keyboard has: F24 with some
/// of the eleven others held, read as the bits of a number (a *code*).
/// 3DMigoto loads the file when it reloads mods, so after [text] changed
/// the game needs a reload; [stamp] ends up in `d3dx_user.ini` and tells
/// which one it has.
final class MenuBridge {
  MenuBridge._(this.text, this.stamp, this._codes, this.leftOut);

  /// At the top of the Mods folder. The dot hides it from the app's own
  /// scans, not from 3DMigoto.
  static const fileName = '.mmm-menus.ini';

  static const _namespace = 'MoeMenuBridge';

  /// The `d3dx_user.ini` key of the [stamp] of the loaded file.
  static const stampKey = r'$\moemenubridge\stamp';

  static const _trigger = 0x87; // F24
  static const _bits = 11; // F13 to F23
  static const maxCodes = (1 << _bits) - 1;

  final String text;

  /// Changes with [text]. Fits a float exactly.
  final int stamp;

  final Map<(String, String, double), int> _codes;

  /// Mods that did not fit or cannot be reached.
  final Set<String> leftOut;

  bool get isEmpty => _codes.isEmpty;

  /// The chord that sets [variable] of [modId] to [value], if there is one.
  KeySpec? keyFor(String modId, String variable, double value) {
    final code = _codes[(modId, variable, value)];
    return code == null
        ? null
        : KeySpec(
            _trigger,
            held: [
              for (var b = 0; b < _bits; b++)
                if (code & (1 << b) != 0) 0x7C + b,
            ],
          );
  }

  static MenuBridge build(Iterable<BridgeMenu> menus) {
    final body = StringBuffer();
    final codes = <(String, String, double), int>{};
    final leftOut = <String>{};
    var code = 0;
    final sorted = menus.toList()..sort((a, b) => a.modId.compareTo(b.modId));
    for (final m in sorted) {
      final size = m.values.values.fold(0, (n, v) => n + v.length);
      if (!m.reachable || code + size > maxCodes) {
        leftOut.add(m.modId);
        continue;
      }
      final ns = m.namespace;
      body.write('\n; $ns\n');
      for (final MapEntry(key: name, :value) in m.values.entries) {
        for (final v in value) {
          if (codes.containsKey((m.modId, name, v))) continue;
          codes[(m.modId, name, v)] = ++code;
          final keys = [
            'VK_F24',
            for (var b = 0; b < _bits; b++)
              '${code & (1 << b) == 0 ? 'NO_' : ''}VK_F${13 + b}',
          ];
          body
            ..write('[KeySet$code]\nkey = ${keys.join(' ')}\n')
            ..write('run = CommandListSet$code\n[CommandListSet$code]\n');
          for (final n in [name, ...?m.twins[name]]) {
            body.write('\$\\$ns\\${n.substring(1)} = ${_number(v)}\n');
          }
          for (final s in m.shaders[name] ?? const <String>{}) {
            final short = s.substring('customshader'.length);
            body.write('run = CustomShader\\$ns\\$short\n');
          }
        }
      }
    }
    final stamp = _hash(body.toString());
    final text = StringBuffer()
      ..write('; Made by Moe Mod Manager. Do not edit: it is written again.\n')
      ..write('; It lets the app use the menus that mods draw in the game.\n')
      ..write('; It changes no mod; without the app you can delete it.\n')
      ..write('namespace = $_namespace\n\n')
      ..write('[Constants]\nglobal persist \$stamp = 0\n')
      // "post": after the saved value was read.
      ..write('post \$stamp = $stamp\n')
      ..write(body);
    return MenuBridge._(text.toString(), stamp, codes, leftOut);
  }

  static String _number(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// FNV-1a, folded to 24 bits.
  static int _hash(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
    }
    final folded = (h ^ (h >> 24)) & 0xFFFFFF;
    return folded == 0 ? 1 : folded;
  }
}
