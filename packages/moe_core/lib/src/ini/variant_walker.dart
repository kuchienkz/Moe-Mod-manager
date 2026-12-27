import 'expression.dart';
import 'migoto_ini.dart';

/// Works out what each hotkey look of a mod draws, without the game.
///
/// It runs a small part of 3DMigoto's command language over one ini:
/// variables, `if`/`else if`/`elif`/`else`/`endif`, `run =` of command
/// lists, `drawindexed`/`draw`, `handling = skip` and resource binds such
/// as `ps-t0 = ResourceX` or `Resource\ZZMI\Diffuse = ref ResourceX`.
/// A "frame" is one pass: start values from `[Constants]`, the key values
/// asked for (and the key's own `run =` lists), per-frame flags, `[Present]`,
/// then every `[TextureOverride*]` section in file order.
///
/// Per-frame flags: a variable reset by `post $x = …` in `[Present]` (like
/// `$active`) is set by an override each frame the character is on screen.
/// The walker takes the character as on screen, so such a flag gets the
/// value the overrides give it.
///
/// Each override runs on its own copy of the variables (see
/// `_Frame.runOverride`).
///
/// What it cannot know (shader registers, `DRAW_TYPE`, `time`, unset
/// variables) is "unknown": an `if` whose test is unknown runs none of its
/// branches, and the frame is marked [ModFrame.hasUnknown].
///
/// [variants] compares the frame of each key value with the default one
/// and lists the draws that appear, go away or change binds: the parts a
/// preview of that look should show.
final class VariantWalker {
  VariantWalker(this.ini) {
    for (final s in ini.sections) {
      _sections.putIfAbsent(s.nameLower, () => s);
    }
  }

  final MigotoIni ini;

  final Map<String, IniSection> _sections = {};
  final Map<String, List<_Stmt>> _compiled = {};

  /// The `[Resource*]` section a name refers to, if any.
  IniSection? resource(String name) {
    final s = _sections[name.toLowerCase()];
    return s != null && s.nameLower.startsWith('resource') ? s : null;
  }

  /// Start values from `[Constants]` (lower-case names, `$` included).
  late final Map<String, double> defaults = () {
    final f = _Frame(this);
    for (final s in ini.sections) {
      if (s.nameLower == 'constants') f.exec(_body(s));
    }
    return Map<String, double>.unmodifiable(f.vars);
  }();

  /// Per-frame flags and the value the overrides set them to.
  late final Map<String, double> _frameFlags = () {
    final flags = <String>{};
    void collect(List<_Stmt> body) {
      for (final st in body) {
        switch (st) {
          case _Assign(post: true, :final name):
            flags.add(name);
          case _If(:final branches):
            for (final b in branches) {
              collect(b.body);
            }
          default:
        }
      }
    }

    for (final s in ini.sections) {
      if (s.nameLower == 'present') collect(_body(s));
    }
    final values = <String, double>{};
    for (final s in ini.sections) {
      if (!s.nameLower.startsWith('textureoverride')) continue;
      for (final st in _body(s)) {
        if (st
            case _Assign(post: false, :final name, expr: NumExpr(:final value))
            when flags.contains(name)) {
          values.putIfAbsent(name, () => value);
        }
      }
    }
    return values;
  }();

  /// Runs one frame with [values] (e.g. `{r'$swapvar': 1}`) put over the
  /// defaults; [runs] are command lists to run right after, as a key does.
  ModFrame frame(
    Map<String, double> values, {
    Iterable<String> runs = const [],
  }) {
    final f = _Frame(this)..vars.addAll(defaults);
    values.forEach((k, v) => f.vars[k.toLowerCase()] = v);
    for (final r in runs) {
      f.exec([_Run(r.toLowerCase())]);
    }
    f.vars.addAll(_frameFlags);
    for (final s in ini.sections) {
      if (s.nameLower == 'present') f.exec(_body(s));
    }
    for (final s in ini.sections) {
      if (!s.nameLower.startsWith('textureoverride')) continue;
      final hash = s.valueOf('hash');
      if (hash == null) continue;
      f.runOverride(s, hash.toLowerCase(), s.valueOf('match_first_index'));
    }
    return ModFrame._(List.unmodifiable(f.draws), f.unknown);
  }

  /// Each look a `[Key*]` section can switch to, with the draws it changes.
  ///
  /// One key at a time; the others stay at their defaults. When that shows
  /// no change (the key only matters with another key's value, like a
  /// part hidden by default), the walker tries each other key value as
  /// [KeyVariant.context] and keeps the first that shows one.
  List<KeyVariant> variants({int maxContexts = 64}) {
    final bindings = ini.keyBindings;
    final keyVars = <String, List<double>>{};
    for (final b in bindings) {
      b.variables.forEach((name, values) {
        final list = keyVars.putIfAbsent(name.toLowerCase(), () => []);
        for (final v in values) {
          final d = double.tryParse(v);
          if (d != null && !list.contains(d)) list.add(d);
        }
      });
    }

    final cache = <String, ModFrame>{};
    ModFrame frameOf(Map<String, double> values, List<String> runs) {
      final id =
          '${(values.entries.map((e) => '${e.key}=${e.value}').toList()..sort()).join(',')}|${runs.join(',')}';
      return cache[id] ??= frame(values, runs: runs);
    }

    final out = <KeyVariant>[];
    for (final b in bindings) {
      final vars = {
        for (final MapEntry(:key, :value) in b.variables.entries)
          key.toLowerCase(): value,
      };
      if (vars.isEmpty) continue;
      final runs = [
        for (final r
            in _sections[b.section.toLowerCase()]?.valuesOf('run') ??
                const <String>[])
          r.toLowerCase(),
      ];
      final count = vars.values.fold(0, (m, v) => v.length > m ? v.length : m);
      final seen = <String>{};
      for (var i = 0; i < count; i++) {
        final sets = <String, double>{};
        var ok = true;
        vars.forEach((name, values) {
          final d = double.tryParse(
            values[i < values.length ? i : values.length - 1],
          );
          if (d == null) {
            ok = false;
          } else {
            sets[name] = d;
          }
        });
        if (!ok) continue;
        final isDefault = sets.entries.every(
          (e) => (defaults[e.key] ?? 0) == e.value,
        );
        if (isDefault || !seen.add(sets.toString())) continue;

        final base = {for (final k in sets.keys) k: defaults[k] ?? 0};
        var context = const <String, double>{};
        var before = frameOf(base, runs);
        var after = frameOf(sets, runs);
        var changes = diffFrames(before, after);
        if (changes.isEmpty) {
          var tried = 0;
          search:
          for (final MapEntry(key: other, value: values) in keyVars.entries) {
            if (sets.containsKey(other)) continue;
            for (final v in values) {
              if (v == (defaults[other] ?? 0)) continue;
              if (tried++ >= maxContexts) break search;
              final ctx = {other: v};
              final b = frameOf({...ctx, ...base}, runs);
              final a = frameOf({...ctx, ...sets}, runs);
              final found = diffFrames(b, a);
              if (found.isNotEmpty) {
                context = ctx;
                (before, after, changes) = (b, a, found);
                break search;
              }
            }
          }
        }
        out.add(
          KeyVariant(
            binding: b,
            index: i,
            sets: sets,
            context: context,
            changes: changes,
            before: before,
            after: after,
          ),
        );
      }
    }
    return out;
  }

  /// Draws that are in [after] but not [before], the other way round, or
  /// in both with different binds.
  static List<DrawChange> diffFrames(ModFrame before, ModFrame after) {
    final a = before._byIdentity;
    final b = after._byIdentity;
    final out = <DrawChange>[];
    for (final MapEntry(:key, value: was) in a.entries) {
      final now = b[key];
      if (now == null) {
        out.add(DrawChange._(DrawChangeKind.hidden, was, null, const {}));
        continue;
      }
      final slots = <String>{
        for (final s in {...was.binds.keys, ...now.binds.keys})
          if (was.binds[s] != now.binds[s]) s,
      };
      if (slots.isNotEmpty) {
        out.add(DrawChange._(DrawChangeKind.changed, was, now, slots));
      }
    }
    for (final MapEntry(:key, value: now) in b.entries) {
      if (!a.containsKey(key)) {
        out.add(DrawChange._(DrawChangeKind.shown, null, now, const {}));
      }
    }
    return out;
  }

  List<_Stmt> _body(IniSection s) => _compiled[s.nameLower] ??= _compile(s);

  List<_Stmt> _compile(IniSection s) {
    final root = <_Stmt>[];
    final stack = <(_If, List<_Stmt>)>[];
    var target = root;
    final isKey = s.nameLower.startsWith('key');

    for (final l in s.lines) {
      final text = l.text;
      final lower = text.toLowerCase();
      if (lower.startsWith('if ') || lower.startsWith('if(')) {
        final st = _If([_Branch(Expr.parse(text.substring(2)), [])]);
        target.add(st);
        stack.add((st, target));
        target = st.branches.last.body;
        continue;
      }
      if (stack.isNotEmpty) {
        final (open, _) = stack.last;
        String? cond;
        if (lower.startsWith('else if ') || lower.startsWith('else if(')) {
          cond = text.substring(7);
        } else if (lower.startsWith('elif ') || lower.startsWith('elif(')) {
          cond = text.substring(4);
        }
        if (cond != null || lower == 'else') {
          open.branches.add(
            _Branch(cond == null ? const TrueExpr() : Expr.parse(cond), []),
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
      if (eq <= 0) continue;
      final words = text.substring(0, eq).trim().split(RegExp(r'\s+'));
      final rhs = text.substring(eq + 1).trim();
      var post = false;
      const prefixes = {'post', 'pre', 'local', 'global', 'persist'};
      while (words.length > 1 && prefixes.contains(words.first.toLowerCase())) {
        if (words.removeAt(0).toLowerCase() == 'post') post = true;
      }
      final lhs = words.join(' ').toLowerCase();

      if (lhs.startsWith(r'$')) {
        if (isKey) continue; // `$x = 0,1,2`: the key's values, not code.
        target.add(_Assign(lhs, Expr.parse(rhs), post: post));
        continue;
      }
      switch (lhs) {
        case 'run':
          target.add(_Run(rhs.toLowerCase()));
        case 'drawindexed' ||
            'draw' ||
            'drawindexedinstanced' ||
            'drawinstanced' ||
            'drawauto':
          if (!isKey) {
            target.add(_Draw(lhs, rhs.replaceAll(RegExp(r'\s+'), '')));
          }
        case 'handling':
          if (rhs.toLowerCase() == 'skip') target.add(const _Skip());
        case 'condition':
          if (!isKey) target.add(_Condition(Expr.parse(rhs)));
        case 'hash' ||
            'match_first_index' ||
            'match_priority' ||
            'filename' ||
            'type' ||
            'stride' ||
            'format' ||
            'key' ||
            'back' ||
            'namespace' ||
            'checktextureoverride':
          break;
        default:
          if (isKey) break;
          final res = _resourceIn(rhs);
          if (res != null || rhs.toLowerCase() == 'null') {
            target.add(_Bind(lhs, res));
          }
      }
    }
    return root;
  }

  /// The resource a bind's right side names: `ResourceX`, `ref ResourceX`,
  /// `copy ResourceX unless_null`.
  String? _resourceIn(String rhs) {
    for (final w in rhs.split(RegExp(r'\s+'))) {
      final s = resource(w);
      if (s != null) return s.name;
    }
    return null;
  }
}

/// What one frame draws.
final class ModFrame {
  ModFrame._(this.draws, this.hasUnknown);

  final List<DrawCall> draws;

  /// Some `if` could not be decided, so some draws may be missing.
  final bool hasUnknown;

  late final Map<String, DrawCall> _byIdentity = () {
    final out = <String, DrawCall>{};
    for (final d in draws) {
      var id = d.identity;
      for (var n = 2; out.containsKey(id); n++) {
        id = '${d.identity}#$n';
      }
      out[id] = d;
    }
    return out;
  }();
}

/// One draw a frame makes: an explicit `drawindexed`/`draw`, or `original`
/// when an override binds something and lets the game draw as usual.
final class DrawCall {
  const DrawCall({
    required this.section,
    required this.hash,
    required this.command,
    required this.args,
    required this.binds,
    this.matchFirstIndex,
  });

  /// The `[TextureOverride*]` section that drew it: a name for the part.
  final String section;
  final String hash;
  final String? matchFirstIndex;

  /// `drawindexed`, `draw`, … or `original`.
  final String command;

  /// Arguments without spaces, e.g. `8292,0,0`.
  final String args;

  /// Bound slots at draw time (lower-case slot → resource section name),
  /// e.g. `ib`, `vb0`, `ps-t0`, `resource\zzmi\diffuse`.
  final Map<String, String> binds;

  /// Same draw in two frames: part, call and index buffer.
  String get identity =>
      '$section|$hash|${matchFirstIndex ?? ''}|$command|$args|${binds['ib'] ?? ''}';

  @override
  String toString() => '$section $command($args)';
}

enum DrawChangeKind { shown, hidden, changed }

final class DrawChange {
  const DrawChange._(this.kind, this.before, this.after, this.slots);

  final DrawChangeKind kind;

  /// Null for [DrawChangeKind.shown].
  final DrawCall? before;

  /// Null for [DrawChangeKind.hidden].
  final DrawCall? after;

  /// Slots bound differently, for [DrawChangeKind.changed].
  final Set<String> slots;

  DrawCall get draw => (after ?? before)!;

  @override
  String toString() => '${kind.name} $draw${slots.isEmpty ? '' : ' $slots'}';
}

/// One look a key switches to.
final class KeyVariant {
  const KeyVariant({
    required this.binding,
    required this.index,
    required this.sets,
    required this.context,
    required this.changes,
    required this.before,
    required this.after,
  });

  final KeyBinding binding;

  /// Position in the key's value list.
  final int index;

  /// Values the key sets for this look (lower-case names).
  final Map<String, double> sets;

  /// Other values needed for the look to show (empty most of the time).
  final Map<String, double> context;

  /// What differs from the default look. Empty: no visible change found.
  final List<DrawChange> changes;

  /// The frames compared: default (with [context]) and this look.
  final ModFrame before;
  final ModFrame after;

  @override
  String toString() =>
      '${binding.section}[$index] $sets${context.isEmpty ? '' : ' with $context'}: $changes';
}

// ---- Interpreter ----------------------------------------------------------

final class _Frame {
  _Frame(this.walker);

  final VariantWalker walker;
  final Map<String, double> vars = {};
  final List<DrawCall> draws = [];
  bool unknown = false;

  double? _valueOf(String name) => vars[name];

  // Per override run.
  Map<String, String>? _binds;
  bool _skip = false;
  bool _stop = false;
  String _section = '';
  String _hash = '';
  String? _first;
  int _depth = 0;

  void runOverride(IniSection s, String hash, String? first) {
    _binds = {};
    _skip = false;
    _stop = false;
    _section = s.name;
    _hash = hash;
    _first = first;
    final before = draws.length;
    // Each override sees the vars as [Present] left them: the walker runs
    // all overrides, but in the game only those of the meshes on screen
    // match, so one override's writes (e.g. a detector for another skin
    // setting `$active_skin`) must not reach the others.
    final saved = Map.of(vars);
    exec(walker._body(s));
    vars
      ..clear()
      ..addAll(saved);
    final binds = _binds!;
    if (!_stop && !_skip && draws.length == before && binds.isNotEmpty) {
      draws.add(_call('original', ''));
    }
    _binds = null;
  }

  DrawCall _call(String command, String args) => DrawCall(
    section: _section,
    hash: _hash,
    matchFirstIndex: _first,
    command: command,
    args: args,
    binds: Map.unmodifiable(_binds ?? const <String, String>{}),
  );

  void exec(List<_Stmt> body) {
    for (final st in body) {
      if (_stop) return;
      switch (st) {
        case _Assign(:final name, :final expr, :final post):
          if (post) break;
          final v = expr.eval(_valueOf);
          if (v == null) {
            unknown = true;
            vars.remove(name);
          } else {
            vars[name] = v;
          }
        case _If(:final branches):
          for (final b in branches) {
            final t = b.cond.eval(_valueOf);
            if (t == null) {
              unknown = true;
              break;
            }
            if (t != 0) {
              exec(b.body);
              break;
            }
          }
        case _Condition(:final expr):
          final t = expr.eval(_valueOf);
          if (t == null) unknown = true;
          if (t == null || t == 0) _stop = true;
        case _Run(:final name):
          final s = walker._sections[name];
          if (s == null || _depth > 32) break;
          _depth++;
          exec(walker._body(s));
          _depth--;
        case _Draw(:final command, :final args):
          if (_binds != null) draws.add(_call(command, args));
        case _Skip():
          _skip = true;
        case _Bind(:final slot, :final resource):
          final b = _binds;
          if (b == null) break;
          if (resource == null) {
            b.remove(slot);
          } else {
            b[slot] = resource;
          }
      }
    }
  }
}

sealed class _Stmt {
  const _Stmt();
}

final class _Assign extends _Stmt {
  const _Assign(this.name, this.expr, {this.post = false});
  final String name;
  final Expr expr;
  final bool post;
}

final class _Branch {
  _Branch(this.cond, this.body);
  final Expr cond;
  final List<_Stmt> body;
}

final class _If extends _Stmt {
  _If(this.branches);
  final List<_Branch> branches;
}

final class _Condition extends _Stmt {
  const _Condition(this.expr);
  final Expr expr;
}

final class _Run extends _Stmt {
  const _Run(this.name);
  final String name;
}

final class _Draw extends _Stmt {
  const _Draw(this.command, this.args);
  final String command;
  final String args;
}

final class _Skip extends _Stmt {
  const _Skip();
}

final class _Bind extends _Stmt {
  const _Bind(this.slot, this.resource);
  final String slot;
  final String? resource;
}
