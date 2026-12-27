import 'migoto_ini.dart';

/// Which look a hotkey is on, from variable values.
///
/// A key's looks are positions in its value lists (`$x = 0,1,2` has three).
/// Position `i` sets each variable to its `i`th value (the last one when a
/// list is shorter), as `VariantWalker` reads it.
extension KeyBindingState on KeyBinding {
  /// Number of looks: the longest value list.
  int get lookCount =>
      variables.values.fold(0, (m, v) => v.length > m ? v.length : m);

  /// The values look [index] sets (lower-case names, `$` included), or null
  /// if one is not a number.
  Map<String, double>? valuesAt(int index) {
    final out = <String, double>{};
    for (final MapEntry(:key, :value) in variables.entries) {
      if (value.isEmpty) return null;
      final d = double.tryParse(
        value[index < value.length ? index : value.length - 1],
      );
      if (d == null) return null;
      out[key.toLowerCase()] = d;
    }
    return out;
  }

  /// The look whose values all match [values] (lower-case names; missing
  /// ones count as 0), or -1 when none does.
  int lookIndexOf(Map<String, double> values) {
    for (var i = 0; i < lookCount; i++) {
      final at = valuesAt(i);
      if (at == null) continue;
      if (at.entries.every((e) => (values[e.key] ?? 0) == e.value)) return i;
    }
    return -1;
  }

  /// Shown as an on/off switch: a `toggle`, or a `cycle` of two looks one
  /// of which sets everything to 0 and whose name or comments say it is
  /// one ("toggle", "on/off"). Without that word a two-look cycle is two
  /// variants (outfit A / outfit B), not on and off. On is [onIndex].
  bool get isOnOff {
    if (variables.isEmpty) return false;
    final t = type.toLowerCase();
    if (t == 'toggle') return true;
    if (t != 'cycle' || lookCount != 2 || backSection != null) return false;
    if (_zeroIndex == null) return false;
    return _onOffWords.hasMatch(section) || notes.any(_onOffWords.hasMatch);
  }

  /// The look that means "on" for [isOnOff] keys.
  int get onIndex => type.toLowerCase() == 'toggle' ? 0 : 1 - (_zeroIndex ?? 0);

  int? get _zeroIndex {
    for (var i = 0; i < 2; i++) {
      if (valuesAt(i)?.values.every((v) => v == 0) ?? false) return i;
    }
    return null;
  }

  /// The look after one press from [current] (-1: none matches). A
  /// `toggle` goes back to "off" (-1) when on.
  int nextLook(int current, {bool reverse = false}) {
    final n = lookCount;
    if (n == 0) return current;
    switch (type.toLowerCase()) {
      case 'toggle':
        return current == 0 ? -1 : 0;
      case 'cycle':
        if (current < 0) return reverse ? n - 1 : 0;
        return reverse ? (current - 1 + n) % n : (current + 1) % n;
      case 'hold':
        return current;
      default: // activate
        return 0;
    }
  }
}

final _onOffWords = RegExp(
  r'toggle|on\s*[/\\|_-]?\s*off',
  caseSensitive: false,
);

/// Presses that take a key from look [current] (-1: none) to [target]
/// (-1: off, for an on/off key); backwards when that is shorter and the
/// key has a `back` key ([hasBack]). Null when [target] cannot be reached
/// (a hold key, or no such look).
({int presses, bool reverse})? pressesToLook(
  KeyBinding b,
  int current,
  int target, {
  required bool hasBack,
}) {
  final n = b.lookCount;
  if (target >= n || target < -1 || (target == -1 && !b.isOnOff)) return null;
  switch (b.type.toLowerCase()) {
    case 'toggle':
      return (presses: (current == 0) == (target == 0) ? 0 : 1, reverse: false);
    case 'cycle':
      if (target < 0) target = 1 - b.onIndex;
      if (current == target) return (presses: 0, reverse: false);
      final fwd = current < 0 ? target + 1 : (target - current + n) % n;
      final bwd = current < 0 ? n - target : (current - target + n) % n;
      final back = hasBack && bwd < fwd;
      return (presses: back ? bwd : fwd, reverse: back);
    case 'hold':
      return null;
    default:
      return (presses: current == target ? 0 : 1, reverse: false);
  }
}

/// Variables marked `persist` in `[Constants]` (lower-case, `$` included):
/// 3DMigoto saves those in `d3dx_user.ini`.
Set<String> persistVariables(MigotoIni ini) {
  final out = <String>{};
  for (final s in ini.sections) {
    if (s.nameLower != 'constants') continue;
    for (final l in s.lines) {
      final eq = l.text.indexOf('=');
      final head = (eq < 0 ? l.text : l.text.substring(0, eq)).trim();
      final words = head.toLowerCase().split(RegExp(r'\s+'));
      if (words.length > 1 &&
          words.contains('persist') &&
          words.last.startsWith(r'$')) {
        out.add(words.last);
      }
    }
  }
  return out;
}

/// The saved values of `d3dx_user.ini`: lower-case keys such as
/// `$\mods\folder\mod.ini\swapvar`.
Map<String, double> parseD3dxUser(String text) {
  final out = <String, double>{};
  for (final raw in text.split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (!line.startsWith(r'$')) continue;
    final eq = line.indexOf('=');
    if (eq < 0) continue;
    final v = double.tryParse(line.substring(eq + 1).trim());
    if (v != null) out[line.substring(0, eq).trim().toLowerCase()] = v;
  }
  return out;
}

/// The `d3dx_user.ini` key of [variable] (`$swapvar`) in the ini at
/// [iniFromImporter], its path under the importer folder (`Mods/x/a.ini`).
String d3dxUserKey(String iniFromImporter, String variable) {
  final path = iniFromImporter.replaceAll('/', r'\').toLowerCase();
  final name = variable.toLowerCase().replaceFirst(r'$', '');
  return '\$\\$path\\$name';
}
