import '../ini/expression.dart';
import '../ini/migoto_ini.dart';

/// Runs the menu a mod draws in the game, without the game.
///
/// Such a menu is ini code: `[Present]` draws pictures (`Draw = 4,0` in a
/// `[CustomShader*]`, placed by `x87`…`w87`), compares the cursor with
/// where they are, and a `[Key*]` section for the mouse button lets a
/// click change variables. This runs that code frame by frame with a
/// cursor and mouse button of our own, and says what was drawn and which
/// values the variables have. `MenuReader` uses it to find out what each
/// button does.
///
/// Unlike `VariantWalker` it keeps the whole state between frames, knows
/// the window, cursor and time, and treats what it cannot know as 0.
final class MenuMachine {
  MenuMachine(this.ini) {
    for (final s in ini.sections) {
      _byName.putIfAbsent(s.nameLower, () => s);
      if (s.nameLower.startsWith('key') && s.valuesOf('key').isNotEmpty) {
        keys.add(MenuKey._(s));
      }
    }
    for (final s in ini.sections) {
      if (_isOverride(s)) _collectFlags(_body(s));
    }
    _flags.removeWhere((name, _) => persistent.contains(name));
  }

  /// The window the menu is laid out in.
  static const windowWidth = 1920.0;
  static const windowHeight = 1080.0;

  final MigotoIni ini;

  /// Every `[Key*]` section, in file order.
  final List<MenuKey> keys = [];

  /// Variables declared `persist` (lower-case, `$` included).
  late final Set<String> persistent = {
    for (final s in ini.sections)
      if (s.nameLower == 'constants')
        for (final l in s.lines)
          if (declared(l.text) case (final name, true)) name,
  };

  final _byName = <String, IniSection>{};
  final _compiled = <IniSection, List<_Op>>{};

  /// What the overrides set while the character is on screen, such as
  /// `$active = 1`.
  final _flags = <String, double>{};

  /// Could this ini have a menu? Cheap: says no to most mods.
  static bool mayHaveMenu(String text) {
    final t = text.toLowerCase();
    return t.contains('cursor_') &&
        t.contains('vk_lbutton') &&
        t.contains('customshader');
  }

  /// The state after `[Constants]`, with [saved] values (as
  /// `d3dx_user.ini` has them) in place of the declared ones.
  MenuState start([Map<String, double> saved = const {}]) {
    final s = MenuState._({});
    final lists = [
      for (final c in ini.sections)
        if (c.nameLower == 'constants') _body(c),
    ];
    final run = _Run(this, s);
    for (final l in lists) {
      run.exec(l, post: false);
    }
    s.vars.addAll(saved);
    for (final l in lists) {
      run.exec(l, post: true);
    }
    return s;
  }

  /// Runs one frame: the character's flags, then `[Present]`.
  MenuFrame frame(MenuState s) {
    s.time += 1 / 60;
    s.vars.addAll(_flags);
    final run = _Run(this, s);
    for (final post in const [false, true]) {
      for (final p in ini.sections) {
        if (p.nameLower == 'present') run.exec(_body(p), post: post);
      }
    }
    return MenuFrame._(run.quads, run.shaders);
  }

  /// Presses [key] if its condition holds. True if it did something.
  bool press(MenuState s, MenuKey key) {
    // Keys are looked at after the character was drawn.
    s.vars.addAll(_flags);
    final condition = key._condition;
    if (condition != null && (condition.eval(s._valueOf) ?? 0) == 0) {
      return false;
    }
    final old = {for (final name in key._values.keys) name: s.vars[name] ?? 0};
    switch (key.type) {
      case 'hold':
        s._held[key] = old;
        key._values.forEach((name, v) => s.set(name, v.first));
      case 'toggle':
        if (s._held.remove(key) case final before?) {
          before.forEach(s.set);
        } else {
          s._held[key] = old;
          key._values.forEach((name, v) => s.set(name, v.first));
        }
      case 'cycle':
        final n = key._values.values.fold(
          0,
          (m, v) => v.length > m ? v.length : m,
        );
        double at(List<double> v, int i) => v[i < v.length ? i : v.length - 1];
        var now = -1;
        for (var i = 0; i < n && now < 0; i++) {
          if (key._values.entries.every((e) => old[e.key] == at(e.value, i))) {
            now = i;
          }
        }
        if (n > 0) {
          key._values.forEach((name, v) => s.set(name, at(v, (now + 1) % n)));
        }
      default:
        key._values.forEach((name, v) => s.set(name, v.first));
    }
    _runKey(s, key, post: false);
    return true;
  }

  /// Lets go of [key] (only `hold` keys care).
  void release(MenuState s, MenuKey key) {
    if (key.type != 'hold') return;
    final before = s._held.remove(key);
    if (before == null) return;
    before.forEach(s.set);
    _runKey(s, key, post: true);
  }

  void _runKey(MenuState s, MenuKey key, {required bool post}) {
    final run = _Run(this, s);
    for (final name in key._runs) {
      run.call(name, post: post);
    }
    s.keyShaders.addAll(run.shaders);
  }

  /// Variables read (not only set) by code that is not the menu: the
  /// overrides, the shaders that are not drawing it, and what they run.
  late final Set<String> readByMod = () {
    final names = <String>{};
    final seen = <IniSection>{};
    void walk(List<_Op> body) {
      for (final op in body) {
        switch (op) {
          case _Set(:final expr):
            expr.names(names.add);
          case _If(:final branches):
            for (final b in branches) {
              b.cond.names(names.add);
              walk(b.body);
            }
          case _Call(:final name):
            final s = _byName[name];
            if (s != null && seen.add(s)) walk(_body(s));
          case _Texture() || _Draw():
            break;
        }
      }
    }

    for (final s in ini.sections) {
      final shader =
          s.nameLower.startsWith('customshader') &&
          !_body(s).any((op) => op is _Draw);
      if ((_isOverride(s) || shader) && seen.add(s)) walk(_body(s));
    }
    return names;
  }();

  static bool _isOverride(IniSection s) =>
      s.nameLower.startsWith('textureoverride') ||
      s.nameLower.startsWith('shaderoverride');

  void _collectFlags(List<_Op> body) {
    for (final op in body) {
      switch (op) {
        case _Set(post: false, :final name, expr: NumExpr(:final value))
            when name.startsWith(r'$') && value != 0:
          _flags.putIfAbsent(name, () => value);
        case _If(:final branches):
          for (final b in branches) {
            _collectFlags(b.body);
          }
        default:
      }
    }
  }

  /// The variable a `[Constants]` line declares or sets, and whether it is
  /// saved: `global persist $x = 1` → (`$x`, true).
  static (String, bool)? declared(String line) {
    final eq = line.indexOf('=');
    final words = (eq < 0 ? line : line.substring(0, eq))
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'));
    return words.last.startsWith(r'$')
        ? (words.last, words.contains('persist'))
        : null;
  }

  List<_Op> _body(IniSection s) => _compiled[s] ??= _compile(s);

  static final _param = RegExp(r'^[xyzw]\d{0,3}$');
  static final _slot = RegExp(r'^ps-t\d+$');

  List<_Op> _compile(IniSection s) {
    final root = <_Op>[];
    final stack = <(_If, List<_Op>)>[];
    var target = root;
    // `local $x` belongs to its section and keeps its value between runs.
    final locals = <String, String>{};
    Expr parse(String text) =>
        Expr.parse(text, rename: (name) => locals[name] ?? name);

    for (final l in s.lines) {
      final text = l.text;
      final lower = text.toLowerCase();
      if (lower.startsWith('if ') || lower.startsWith('if(')) {
        final op = _If([_Branch(parse(text.substring(2)), [])]);
        target.add(op);
        stack.add((op, target));
        target = op.branches.last.body;
        continue;
      }
      if (stack.isNotEmpty) {
        final open = stack.last.$1;
        final cond = switch (lower) {
          _ when lower.startsWith('else if ') || lower.startsWith('else if(') =>
            text.substring(7),
          _ when lower.startsWith('elif ') || lower.startsWith('elif(') =>
            text.substring(4),
          _ => null,
        };
        if (cond != null || lower == 'else') {
          open.branches.add(
            _Branch(cond == null ? const TrueExpr() : parse(cond), []),
          );
          target = open.branches.last.body;
          continue;
        }
        if (lower == 'endif') {
          target = stack.removeLast().$2;
          continue;
        }
      }

      final eq = text.indexOf('=');
      final words = (eq < 0 ? text : text.substring(0, eq))
          .trim()
          .toLowerCase()
          .split(RegExp(r'\s+'));
      final rhs = eq < 0 ? '' : text.substring(eq + 1).trim();
      var post = false;
      var local = false;
      while (words.length > 1) {
        if (words.first == 'post') {
          post = true;
        } else if (words.first == 'local') {
          local = true;
        } else if (!const {'pre', 'global', 'persist'}.contains(words.first)) {
          break;
        }
        words.removeAt(0);
      }
      final lhs = words.join(' ');

      if (lhs.startsWith(r'$')) {
        // The right side still means the outer variable of that name.
        final expr = parse(rhs);
        if (local) locals[lhs] = '${s.nameLower} $lhs';
        if (rhs.isNotEmpty) {
          target.add(_Set(locals[lhs] ?? lhs, expr, post: post));
        }
      } else if (_param.hasMatch(lhs)) {
        target.add(_Set(lhs, parse(rhs), post: post));
      } else if (lhs == 'run') {
        target.add(_Call(rhs.toLowerCase()));
      } else if (_slot.hasMatch(lhs)) {
        for (final w in rhs.toLowerCase().split(RegExp(r'\s+'))) {
          if (w.startsWith('resource')) target.add(_Texture(w));
        }
      } else if (lhs == 'draw' && s.nameLower.startsWith('customshader')) {
        final count = int.tryParse(rhs.split(',').first.trim()) ?? 0;
        if (count > 0 && count <= 6) target.add(const _Draw());
      }
    }
    return root;
  }
}

/// A `[Key*]` section the menu may use.
final class MenuKey {
  MenuKey._(IniSection s)
    : section = s.name,
      keys = s.valuesOf('key'),
      type = (s.valueOf('type') ?? 'activate').toLowerCase(),
      _condition = switch (s.valueOf('condition')) {
        final c? => Expr.parse(c),
        null => null,
      },
      _runs = [for (final r in s.valuesOf('run')) r.toLowerCase()],
      _values = {
        for (final e in s.entries)
          if (e.key.startsWith(r'$'))
            if ([for (final v in e.value.split(',')) ?double.tryParse(v.trim())]
                case final values when values.isNotEmpty)
              e.key.toLowerCase(): values,
      };

  final String section;

  /// Raw key specs.
  final List<String> keys;
  final String type;
  final Expr? _condition;
  final List<String> _runs;
  final Map<String, List<double>> _values;

  /// Variables it sets, lower-case.
  Iterable<String> get variables => _values.keys;

  bool get isMouse => keys.any((k) => k.toLowerCase().contains('vk_lbutton'));
}

/// Everything that lasts from one frame to the next.
final class MenuState {
  MenuState._(this.vars);

  /// Variable values: lower-case, `$` included; `x87`… too.
  final Map<String, double> vars;

  double time = 1;

  /// The cursor, 0 to 1 across the window.
  double cursorX = 0.5;
  double cursorY = 0.5;

  final _held = <MenuKey, Map<String, double>>{};

  /// Variables whose value changed, in order, since it was last cleared.
  final writes = <String>[];

  /// Shaders run by key presses that do not draw, e.g. one that computes
  /// a shape.
  final keyShaders = <String>[];

  MenuState copy() => MenuState._(Map.of(vars))
    ..time = time
    ..cursorX = cursorX
    ..cursorY = cursorY
    .._held.addAll(_held);

  void set(String name, double value) {
    if (vars[name] == value) return;
    vars[name] = value;
    writes.add(name);
  }

  double? _valueOf(String name) {
    if (name.startsWith(r'$')) return vars[name] ?? 0;
    return switch (name) {
      'window_width' || 'rt_width' || 'res_width' => MenuMachine.windowWidth,
      'window_height' ||
      'rt_height' ||
      'res_height' => MenuMachine.windowHeight,
      'cursor_x' => cursorX,
      'cursor_y' => cursorY,
      'cursor_window_x' ||
      'cursor_screen_x' => cursorX * MenuMachine.windowWidth,
      'cursor_window_y' ||
      'cursor_screen_y' => cursorY * MenuMachine.windowHeight,
      'cursor_showing' => 1,
      'time' => time,
      _ => vars[name],
    };
  }
}

/// A picture drawn on the screen, in window pixels.
final class MenuQuad {
  const MenuQuad(
    this.x,
    this.y,
    this.w,
    this.h,
    this.texture,
    this.shader, {
    this.flipX = false,
    this.flipY = false,
  });

  final double x;
  final double y;
  final double w;
  final double h;

  /// The `[Resource*]` section drawn, lower-case.
  final String texture;

  /// The `[CustomShader*]` section that drew it, lower-case.
  final String shader;

  /// Drawn mirrored.
  final bool flipX;
  final bool flipY;

  double get cx => x + w / 2;
  double get cy => y + h / 2;
  double get area => w * h;

  bool contains(double px, double py) =>
      px >= x && px <= x + w && py >= y && py <= y + h;

  bool sameRect(MenuQuad o) =>
      (x - o.x).abs() < 1 &&
      (y - o.y).abs() < 1 &&
      (w - o.w).abs() < 1 &&
      (h - o.h).abs() < 1;

  @override
  String toString() =>
      '$texture ${x.round()},${y.round()} ${w.round()}x${h.round()} ($shader)';
}

/// What one frame did.
final class MenuFrame {
  const MenuFrame._(this.quads, this.shaders);

  final List<MenuQuad> quads;

  /// Shaders run that do not draw.
  final List<String> shaders;
}

final class _Run {
  _Run(this.machine, this.state);

  final MenuMachine machine;
  final MenuState state;
  final quads = <MenuQuad>[];
  final shaders = <String>[];
  String _texture = '';
  String _shader = '';
  int _depth = 0;

  void call(String name, {required bool post}) {
    final s = machine._byName[name];
    if (s == null || _depth > 32) return;
    _depth++;
    final outer = _shader;
    final body = machine._body(s);
    if (s.nameLower.startsWith('customshader')) {
      _shader = s.nameLower;
      if (!post && !body.any((op) => op is _Draw)) shaders.add(s.nameLower);
    }
    exec(body, post: post);
    _shader = outer;
    _depth--;
  }

  /// 3DMigoto runs a list twice: its normal lines, then the `post` ones.
  void exec(List<_Op> body, {required bool post}) {
    for (final op in body) {
      switch (op) {
        case _Set(:final name, :final expr):
          if (op.post == post) state.set(name, expr.eval(state._valueOf) ?? 0);
        case _If(:final branches):
          for (final b in branches) {
            if ((b.cond.eval(state._valueOf) ?? 0) != 0) {
              exec(b.body, post: post);
              break;
            }
          }
        case _Call(:final name):
          call(name, post: post);
        case _Texture(:final name):
          if (!post) _texture = name;
        case _Draw():
          if (!post) _draw();
      }
    }
  }

  void _draw() {
    double at(String name) => state.vars[name] ?? 0;
    var w = at('x87') * MenuMachine.windowWidth;
    var h = at('y87') * MenuMachine.windowHeight;
    var x = at('z87') * MenuMachine.windowWidth;
    var y = at('w87') * MenuMachine.windowHeight;
    // A negative size mirrors the picture.
    final (flipX, flipY) = (w < 0, h < 0);
    if (w < 0) (x, w) = (x + w, -w);
    if (h < 0) (y, h) = (y + h, -h);
    if (w > 0 && h > 0) {
      quads.add(
        MenuQuad(x, y, w, h, _texture, _shader, flipX: flipX, flipY: flipY),
      );
    }
  }
}

sealed class _Op {
  const _Op();
}

final class _Set extends _Op {
  const _Set(this.name, this.expr, {required this.post});
  final String name;
  final Expr expr;
  final bool post;
}

final class _Branch {
  _Branch(this.cond, this.body);
  final Expr cond;
  final List<_Op> body;
}

final class _If extends _Op {
  _If(this.branches);
  final List<_Branch> branches;
}

final class _Call extends _Op {
  const _Call(this.name);
  final String name;
}

final class _Texture extends _Op {
  const _Texture(this.name);
  final String name;
}

final class _Draw extends _Op {
  const _Draw();
}
