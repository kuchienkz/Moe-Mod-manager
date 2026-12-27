import 'dart:math' as math;

import '../ini/migoto_ini.dart';
import 'menu_bridge.dart';
import 'menu_machine.dart';
import 'menu_view.dart';
import 'mod_menu.dart';

/// Finds out what is in the menu a mod draws in the game.
///
/// Nothing is read by name: the mod's own menu code runs in a
/// [MenuMachine], every picture it draws is clicked, and what changed says
/// what the picture is:
///
/// - the same change wherever it is clicked: a button. It is clicked on
///   until its values repeat.
/// - a change that follows the cursor: a slider. It is dragged to both ends.
/// - no change of the mod, but other pictures: a page, looked at as well.
///
/// So it does not matter which menu template the mod was made with. Null
/// when the ini has no menu; a picture that can only be moved or closed is
/// not one.
final class MenuReader {
  MenuReader._(this.machine, this._open, this._mouse);

  final MenuMachine machine;

  /// The state with the menu open, nothing hovered.
  final MenuState _open;
  final List<MenuKey> _mouse;

  final _found = <_Found>[];

  /// The open menu on each of its pages.
  late final List<MenuState> _pages = [_open];

  /// What leads from one page to another.
  final _links = <({int from, MenuQuad rect, int to})>[];

  /// Variables the menu changes. Not where it stands on the screen, which
  /// some mods save too: the menu must be where it was explored.
  late final Set<String> _kept = {
    for (final f in _found) ...{f.name, ...f.twins, ...f.touches},
  };

  /// Slider stops, both ends included.
  static const sliderStops = 21;
  static const _maxPages = 12;
  static const _maxClicks = 32;

  /// Could this ini have a menu? Cheap: says no to most mods.
  static bool mayHaveMenu(String text) => MenuMachine.mayHaveMenu(text);

  /// Reads the menu of the ini file [text]; [file] is its name in the mod.
  static MenuScript? read(String text, {required String file}) {
    if (!MenuMachine.mayHaveMenu(text)) return null;
    final machine = MenuMachine(MigotoIni.parse(text));
    final mouse = [
      for (final k in machine.keys)
        if (k.isMouse) k,
    ];
    if (mouse.isEmpty) return null;

    final closed = machine.start()..cursorAway();
    machine.idle(closed);
    final before = machine.frame(closed.copy()).quads.length;
    // Keys tried already, by what they set: two keys can open one menu.
    final tried = <String, MenuScript?>{};
    MenuScript? best;
    for (final key in machine.keys) {
      if (key.isMouse || key.variables.isEmpty) continue;
      final id = key.variables.join(' ');
      if (tried.containsKey(id)) {
        tried[id]?._openKeys.addAll(key.keys);
        continue;
      }
      final open = closed.copy();
      if (!machine.press(open, key)) continue;
      machine.idle(open);
      if (machine.frame(open.copy()).quads.length < before + 2) continue;
      final script = MenuReader._(machine, open, mouse)._explore(file);
      tried[id] = script?.._openKeys.addAll(key.keys);
      if (script != null && script.items.length > (best?.items.length ?? 0)) {
        best = script;
      }
    }
    return best;
  }

  // ---- Exploring ----------------------------------------------------------

  MenuScript? _explore(String file) {
    final pages = _pages;
    final looks = [_look(_open)];
    for (var i = 0; i < pages.length; i++) {
      _explorePage(i, pages[i], (next, rect) {
        final look = _look(next);
        var to = looks.indexOf(look);
        if (to < 0) {
          if (pages.length == _maxPages) return;
          to = pages.length;
          pages.add(next);
          looks.add(look);
        }
        _links.add((from: i, rect: rect, to: to));
      });
    }
    // Buttons that do nothing yet, like "undress" when undressed: look
    // again with every button clicked once.
    for (var i = 0; i < pages.length; i++) {
      final changed = pages[i].copy();
      for (final f in _found) {
        if (f.kind == MenuItemKind.button && f.page == i) {
          changed.vars.addAll(_click(changed, f.rect.cx, f.rect.cy).changes);
        }
      }
      machine.idle(changed);
      _explorePage(i, changed, (_, _) {});
    }
    if (_found.isEmpty) return null;
    return _script(file);
  }

  /// What the menu looks like, to tell pages apart.
  String _look(MenuState s) {
    final quads = machine.frame(s.copy()).quads;
    return [for (final q in quads) '${q.texture} ${q.x.round()} ${q.y.round()}']
        .join('|');
  }

  void _explorePage(
    int page,
    MenuState s,
    void Function(MenuState next, MenuQuad rect) onPage,
  ) {
    final quads = machine.frame(s.copy()).quads;
    final rects = <MenuQuad>[];
    for (final q in quads) {
      if (!rects.any(q.sameRect)) rects.add(q);
    }
    if (rects.isEmpty) return;
    // Small ones first: the middle of the background may be a button.
    rects.sort((a, b) => a.area.compareTo(b.area));
    // The biggest is what the others lie on, or the only thing there is.
    final biggest = rects.last;
    final on = rects.where((r) => biggest.contains(r.cx, r.cy)).length - 1;
    final background = on * 2 >= rects.length - 1 ? biggest : null;
    final look = _look(s);

    for (final r in rects) {
      if (identical(r, background)) break;
      final known = _found
          .where((f) => f.page == page && f.rect.contains(r.cx, r.cy))
          .firstOrNull;
      if (known != null) {
        // The frame around a found icon: the whole button.
        if (r.contains(known.rect.cx, known.rect.cy) &&
            r.area > known.rect.area &&
            r.area < known.rect.area * 2.5) {
          known.rect = r;
        }
        continue;
      }

      final hits = [
        for (final at in const [0.5, 0.25, 0.75])
          _click(s, r.x + r.w * at, r.cy),
      ];
      if (_sliderOf(hits) case final name?) {
        _addSlider(page, s, r, name);
        continue;
      }
      final hit = hits.where((h) => h.changes.isNotEmpty).firstOrNull;
      if (hit != null) {
        _addButton(page, s, r, hit);
        continue;
      }
      final next = hits.first.state;
      final now = _look(next);
      if (now != look && machine.frame(next.copy()).quads.length > 1) {
        onPage(next, r);
      }
    }
  }

  /// Clicks once and lets go. [_Hit.changes] has only what matters.
  _Hit _click(MenuState from, double x, double y) {
    final s = from.copy()
      ..cursorX = x / MenuMachine.windowWidth
      ..cursorY = y / MenuMachine.windowHeight;
    machine.idle(s, 2);
    final base = from.copy();
    machine.idle(base, 7);
    final idleShaders = machine.frame(base).shaders.toSet();
    s.writes.clear();
    s.keyShaders.clear();
    final held = _down(s);
    final shaders = {
      for (var i = 0; i < 2; i++) ...machine.frame(s).shaders,
      ...s.keyShaders,
    };
    _up(s, held);
    s.cursorAway();
    machine.idle(s, 4);
    return _Hit(s, _changes(base, s), shaders.difference(idleShaders));
  }

  List<MenuKey> _down(MenuState s) => [
    for (final k in _mouse)
      if (machine.press(s, k)) k,
  ];

  void _up(MenuState s, List<MenuKey> held) {
    for (final k in held) {
      machine.release(s, k);
    }
  }

  static bool _same(double? a, double? b) => ((a ?? 0) - (b ?? 0)).abs() < 1e-5;

  /// The variables that matter to the mod and differ from [base], in the
  /// order they were set.
  Map<String, double> _changes(MenuState base, MenuState s) {
    final all = <String, double>{
      for (final name in s.writes)
        if (name.startsWith(r'$') && !_same(s.vars[name], base.vars[name]))
          name: s.vars[name]!,
    };
    final out = {
      for (final MapEntry(:key, :value) in all.entries)
        if (machine.persistent.contains(key) ||
            machine.readByMod.contains(key) ||
            _changesOthers(base, key, value))
          key: value,
    };
    // Values `[Present]` works out from the others need no setting.
    for (final name in [...out.keys]) {
      if (out.length == 1) break;
      final rest = {...out}..remove(name);
      final test = base.copy()..vars.addAll(rest);
      machine.idle(test, 2);
      if (_same(test.vars[name], out[name])) out.remove(name);
    }
    return out;
  }

  /// Does setting [name] make `[Present]` change something that matters?
  bool _changesOthers(MenuState base, String name, double value) {
    final a = base.copy();
    final b = base.copy()..vars[name] = value;
    machine
      ..idle(a, 2)
      ..idle(b, 2);
    return b.vars.entries.any(
      (e) =>
          e.key != name &&
          (machine.persistent.contains(e.key) ||
              machine.readByMod.contains(e.key)) &&
          !_same(a.vars[e.key], e.value),
    );
  }

  // ---- Sliders ------------------------------------------------------------

  /// The variable that follows the cursor across [hits], if one does. A
  /// saved one first: the other is where the knob is going.
  String? _sliderOf(List<_Hit> hits) {
    final names = {for (final h in hits) ...h.changes.keys};
    for (final name in [
      ...names.where(machine.persistent.contains),
      ...names.where((n) => !machine.persistent.contains(n)),
    ]) {
      final at = [for (final h in hits) h.state.vars[name] ?? 0];
      // Left, middle, right in order, and not three steps of a button.
      if (at[1] < at[0] - 1e-4 && at[0] < at[2] - 1e-4) return name;
    }
    return null;
  }

  void _addSlider(int page, MenuState from, MenuQuad rect, String name) {
    final quads = machine.frame(from.copy()).quads;
    final old = _found.where((f) => f.name == name).firstOrNull;
    if (old != null) {
      // The knob and the line behind it: keep the wider.
      if (old.page == page && rect.w > old.rect.w) old.rect = rect;
      return;
    }
    MenuState dragged(double toX) {
      final s = from.copy()
        ..cursorX = rect.cx / MenuMachine.windowWidth
        ..cursorY = rect.cy / MenuMachine.windowHeight;
      machine.idle(s, 2);
      s
        ..writes.clear()
        ..keyShaders.clear();
      final held = _down(s);
      machine.frame(s);
      s.cursorX = toX;
      machine.idle(s, 90);
      _up(s, held);
      s.cursorAway();
      machine.idle(s, 10);
      return s;
    }

    double value(MenuState s) => s.vars[name] ?? 0;
    var low = dragged(0), high = dragged(0.9999);
    if (value(high) - value(low) < 1e-3) {
      // It only follows the cursor on the line itself.
      low = dragged((rect.x + 1) / MenuMachine.windowWidth);
      high = dragged((rect.x + rect.w - 1) / MenuMachine.windowWidth);
    }
    final min = value(low), max = value(high);
    if (max - min < 1e-3) return;
    bool like(double? v, double want) => ((v ?? 0) - want).abs() < 1e-3;
    final still = from.copy();
    machine.idle(still);
    final idleShaders = machine.frame(still).shaders.toSet();
    _found.add(
      _Found(
        page: page,
        rect: rect,
        name: name,
        kind: MenuItemKind.slider,
        values: [
          for (var i = 0; i < sliderStops; i++)
            _round(min + (max - min) * i / (sliderStops - 1)),
        ],
        // `$rangeFlat` next to `$currFlat`: where the knob is going.
        twins: [
          for (final v in low.writes.toSet())
            if (v != name &&
                v.startsWith(r'$') &&
                like(low.vars[v], min) &&
                like(high.vars[v], max))
              v,
        ],
        shaders: {...low.keyShaders, ..._dragShaders(from, rect)}
          ..removeAll(idleShaders),
        // Its picture stands to the left of the line.
        icon: _leftOf(quads, rect),
      ),
    );
  }

  Set<String> _dragShaders(MenuState from, MenuQuad rect) {
    final s = from.copy()
      ..cursorX = rect.cx / MenuMachine.windowWidth
      ..cursorY = rect.cy / MenuMachine.windowHeight;
    machine.idle(s, 2);
    _down(s);
    return {for (var i = 0; i < 2; i++) ...machine.frame(s).shaders};
  }

  static String? _leftOf(List<MenuQuad> quads, MenuQuad line) {
    MenuQuad? best;
    for (final q in quads) {
      if (q.cx > line.x || q.y > line.cy || q.y + q.h < line.cy) continue;
      if (q.w > line.w * 1.5 && q.h > 100) continue; // The background.
      if (q.h < 12) continue; // A border.
      if (best == null || q.cx > best.cx) best = q;
    }
    return best?.texture;
  }

  /// Short numbers for the ini and the wire.
  static double _round(double v) => (v * 10000).roundToDouble() / 10000;

  // ---- Buttons ------------------------------------------------------------

  void _addButton(int page, MenuState from, MenuQuad rect, _Hit first) {
    // Click on until what the first click changed comes round again.
    final states = [from, first.state];
    final shaders = {...first.shaders};
    final watched = first.changes.keys.toList();
    final random = _isRandom(from, rect);
    while (!random && states.length <= _maxClicks) {
      final back = watched.any(
        (v) =>
            _same(states.last.vars[v], from.vars[v]) &&
            states.length > _distinct(states, v),
      );
      if (back) break;
      final next = _click(states.last, rect.cx, rect.cy);
      if (next.changes.isEmpty) break;
      shaders.addAll(next.shaders);
      states.add(next.state);
    }

    // The button's own variable: changes with every click and comes back.
    // Of several the one with the most values, then the first one set
    // (the rest are set to fit it).
    String? own;
    var most = 1;
    for (final v in watched) {
      if (random) break;
      final n = _distinct(states, v);
      final cycles =
          states.length > n && _same(states[n].vars[v], from.vars[v]);
      final steps = [
        for (var i = 1; i < states.length; i++)
          !_same(states[i].vars[v], states[i - 1].vars[v]),
      ].every((x) => x);
      if (cycles && steps && n > most) (own, most) = (v, n);
    }
    if (own != null && _found.any((f) => f.name == own)) return;

    _found.add(
      _Found(
        page: page,
        rect: rect,
        name: own ?? '',
        kind: own == null ? MenuItemKind.action : MenuItemKind.button,
        values: [
          if (own != null)
            for (var i = 0; i < most; i++) states[i].vars[own] ?? 0,
        ],
        shaders: shaders,
        frames: [
          for (var i = 0; i < (own == null ? 1 : most); i++)
            machine.frame(states[i].copy()).quads,
        ],
        touches: {for (final s in states.skip(1)) ..._changes(from, s).keys},
      ),
    );
  }

  /// A "randomize" button: what it does depends on the time.
  bool _isRandom(MenuState from, MenuQuad rect) {
    Map<String, double>? before;
    for (final wait in const [0.0, 1.37, 5.713, 11.91]) {
      final later = from.copy()..time += wait;
      final now = _click(later, rect.cx, rect.cy).changes;
      if (before != null &&
          (now.length != before.length ||
              now.entries.any((e) => !_same(before![e.key], e.value)))) {
        return true;
      }
      before = now;
    }
    return false;
  }

  /// [values], a round trip, from the smallest on.
  static List<double> _fromSmallest(List<double> values) {
    if (values.isEmpty) return values;
    final i = values.indexOf(values.reduce(math.min));
    return [...values.skip(i), ...values.take(i)];
  }

  /// How many different values [v] has before one repeats.
  static int _distinct(List<MenuState> states, String v) {
    final seen = <double>[];
    for (final s in states) {
      final x = s.vars[v] ?? 0;
      if (seen.any((y) => _same(x, y))) break;
      seen.add(x);
    }
    return seen.length;
  }

  // ---- The result ---------------------------------------------------------

  static final _offWord = RegExp(
    'disab|inactiv|unselect|off|gr[ae]y|dark|dim|lock',
  );

  MenuScript _script(String file) {
    // Pictures behind several buttons are the frame, not the icon.
    final uses = <String, int>{};
    for (final f in _found) {
      final here = {
        for (final quads in f.frames)
          for (final q in quads)
            if (_inside(q, f.rect)) q.texture,
      };
      for (final t in here) {
        uses[t] = (uses[t] ?? 0) + 1;
      }
    }
    final buttons = _found.where((f) => f.frames.isNotEmpty).length;

    final icons = <String, String>{};
    final drafts = <(_Found, MenuItem)>[];
    var actions = 0;
    for (final f in _found) {
      final id = f.kind == MenuItemKind.action
          ? 'action:${++actions}'
          : f.name.substring(1);
      final off = <double>[];
      var icon = f.icon;
      for (final (i, quads) in f.frames.indexed) {
        final own = [
          for (final q in quads)
            if (_inside(q, f.rect) &&
                (buttons == 1 || (uses[q.texture] ?? 0) < 2))
              q,
        ];
        if (own.isEmpty) continue;
        icon ??= own.first.texture;
        if (i < f.values.length &&
            own.every(
              (q) =>
                  _offWord.hasMatch(q.shader) || _offWord.hasMatch(q.texture),
            )) {
          off.add(f.values[i]);
        }
      }
      if (icon != null) icons[id] = icon;
      drafts.add((
        f,
        MenuItem(
          id: id,
          label: _label(f, icon),
          kind: f.kind,
          values: f.kind == MenuItemKind.button
              ? _fromSmallest(f.values)
              : f.values,
          // All off means the name fooled us.
          off: off.length == f.values.length ? const [] : off,
          hasIcon: icon != null,
        ),
      ));
    }
    return MenuScript._(
      reader: this,
      file: file,
      items: _arrange(drafts),
      icons: icons,
    );
  }

  static bool _inside(MenuQuad q, MenuQuad rect) =>
      rect.contains(q.cx, q.cy) && q.area <= rect.area * 1.3;

  /// Pages top to bottom, rows, left to right; and which rows belong
  /// together, from the gaps between them and the author's headings.
  List<MenuItem> _arrange(List<(_Found, MenuItem)> drafts) {
    final headings = _headings();
    final out = <MenuItem>[];
    var section = -1;
    final pageCount = _found.fold(0, (m, f) => math.max(m, f.page + 1));
    for (var page = 0; page < pageCount; page++) {
      final here = [
        for (final d in drafts)
          if (d.$1.page == page) d,
      ]..sort((a, b) => a.$1.rect.cy.compareTo(b.$1.rect.cy));
      final rows = <List<(_Found, MenuItem)>>[];
      for (final d in here) {
        final last = rows.lastOrNull?.first.$1.rect;
        final near =
            last != null &&
            (d.$1.rect.cy - last.cy).abs() < math.max(last.h, d.$1.rect.h) / 2;
        near ? rows.last.add(d) : rows.add([d]);
      }
      final gaps = [
        for (var i = 1; i < rows.length; i++)
          rows[i].first.$1.rect.cy - rows[i - 1].first.$1.rect.cy,
      ];
      final usual = gaps.isEmpty ? 0.0 : gaps.reduce(math.min);
      final groups = <List<List<(_Found, MenuItem)>>>[];
      for (final (i, row) in rows.indexed) {
        if (i == 0 || gaps[i - 1] > usual * 1.35) groups.add([]);
        groups.last.add(
          row..sort((a, b) => a.$1.rect.cx.compareTo(b.$1.rect.cx)),
        );
      }
      if (groups.length == 1) _splitByHeading(groups, headings);
      for (final group in groups) {
        section++;
        final title = _titleOf(group, headings);
        for (final (r, row) in group.indexed) {
          for (final (_, item) in row) {
            out.add(
              MenuItem(
                id: item.id,
                label: item.label,
                kind: item.kind,
                values: item.values,
                off: item.off,
                hasIcon: item.hasIcon,
                group: title,
                section: section,
                row: r,
              ),
            );
          }
        }
      }
    }
    return out;
  }

  /// Evenly spaced rows: a new section where the heading changes, unless
  /// the headings are all mixed up.
  static void _splitByHeading(
    List<List<List<(_Found, MenuItem)>>> groups,
    Map<String, String> headings,
  ) {
    final out = <List<List<(_Found, MenuItem)>>>[];
    final seen = <String>{};
    String? now;
    for (final row in groups.single) {
      final title = _titleOf([row], headings);
      if (out.isEmpty || title != null && now != null && title != now) {
        out.add([]);
      }
      out.last.add(row);
      if (title == null || title == now) continue;
      if (!seen.add(title)) return;
      now = title;
    }
    groups
      ..clear()
      ..addAll(out);
  }

  /// The heading most of [group]'s variables stand under.
  static String? _titleOf(
    List<List<(_Found, MenuItem)>> group,
    Map<String, String> headings,
  ) {
    final votes = <String, int>{};
    var n = 0;
    for (final (f, _) in group.expand((r) => r)) {
      if (f.name.isEmpty) continue; // An action has no variable.
      n++;
      if (headings[f.name] case final h?) votes[h] = (votes[h] ?? 0) + 1;
    }
    for (final MapEntry(:key, :value) in votes.entries) {
      if (value * 2 > n) return key;
    }
    return null;
  }

  /// Variable to the comment that heads its lines in `[Constants]`
  /// (`; Outfits`).
  Map<String, String> _headings() {
    final out = <String, String>{};
    for (final s in machine.ini.sections) {
      if (s.nameLower != 'constants') continue;
      final lines = [
        for (final l in s.remarks) (l, true),
        for (final l in s.lines) (l, false),
      ]..sort((a, b) => a.$1.line.compareTo(b.$1.line));
      String? heading;
      for (final (l, remark) in lines) {
        if (remark) {
          final text = l.text.replaceAll(RegExp(r'^[\W_]+|[\W_]+$'), '');
          heading = _isHeading(text) ? _capital(text) : null;
        } else if (MenuMachine.declared(l.text) case (final name, _)
            when heading != null) {
          out[name] = heading;
        }
      }
    }
    return out;
  }

  /// A few words, not a sentence or a line of code.
  static bool _isHeading(String s) =>
      s.isNotEmpty &&
      s.length <= 24 &&
      s.split(' ').length <= 3 &&
      !s.contains(RegExp(r'[=$]')) &&
      !s.contains(RegExp('constant', caseSensitive: false));

  static String _capital(String s) => s[0].toUpperCase() + s.substring(1);

  /// `$frill_thighStrap2` → `Frill thigh strap 2`. A name that says nothing
  /// (`$swapvar_3`) gives way to the name of the picture.
  String _label(_Found f, String? icon) {
    final fromVar = _words(f.name.isEmpty ? '' : _written(f.name).substring(1));
    if (fromVar.isNotEmpty) return fromVar;
    if (icon != null) {
      final file = machine.ini.sections
          .where((s) => s.nameLower == icon)
          .firstOrNull
          ?.valueOf('filename');
      if (file != null) {
        final base = file.split(RegExp(r'[\\/]')).last;
        final dot = base.lastIndexOf('.');
        final name = _words(dot > 0 ? base.substring(0, dot) : base);
        if (name.isNotEmpty) return name;
      }
    }
    final what = f.kind == MenuItemKind.slider ? 'Slider' : 'Button';
    return '$what ${_found.where((o) => o.kind == f.kind).toList().indexOf(f) + 1}';
  }

  /// The variable as the author wrote it, capitals and all.
  String _written(String name) {
    for (final s in machine.ini.sections) {
      if (s.nameLower != 'constants') continue;
      for (final l in s.lines) {
        final i = l.text.toLowerCase().indexOf(name);
        if (i >= 0 && MenuMachine.declared(l.text)?.$1 == name) {
          return l.text.substring(i, i + name.length);
        }
      }
    }
    return name;
  }

  static final _empty = RegExp(
    r'^(swap|var|swapvar|key|toggle|item|items|button|btn|icon|slot|curr|current|menu|ui|\d+)$',
  );

  static const _clothes = [
    'accessories', 'accessory', 'apron', 'arm', 'armbands', 'back', 'band', //
    'bandaid', 'bands', 'belt', 'bikini', 'body', 'boots', 'bottom', 'bow',
    'bra', 'bunny', 'cape', 'chain', 'choker', 'cloth', 'clothes', 'coat',
    'collar', 'color', 'cuffs', 'dress', 'ears', 'eyes', 'face', 'frill',
    'garter',
    'glasses',
    'gloves',
    'hair',
    'hat',
    'head',
    'headband',
    'heels',
    'horns',
    'jacket', 'leg', 'legs', 'makeup', 'mask', 'neck', 'necklace', 'pants',
    'panties', 'puff', 'ribbon', 'ring', 'shirt', 'shoes', 'shorts', 'size',
    'skin', 'skirt', 'sleeve', 'sleeves', 'socks', 'stockings', 'strap',
    'straps', 'suit', 'tail', 'tan', 'tattoo', 'thigh', 'tie', 'tone', 'top',
    'underwear', 'veil', 'wings',
  ];
  static final _clothesEnd = RegExp('^(.*?)((?:${_clothes.join('|')})+)\$');
  static final _clothesWord = RegExp(
    '(${(_clothes.toList()..sort((a, b) => b.length - a.length)).join('|')})',
  );

  /// `frillthighstrap` → frill, thigh, strap. Only when the name ends in
  /// words it knows; what stands before them (`phoenix`) stays one word.
  static Iterable<String> _split(String word) {
    if (word.length < 6 || _clothes.contains(word)) return [word];
    final m = _clothesEnd.firstMatch(word);
    if (m == null || (m[1]!.isNotEmpty && m[1]!.length < 3)) return [word];
    final parts = [for (final w in _clothesWord.allMatches(m[2]!)) w[0]!];
    if (parts.join() != m[2]) return [word];
    return [if (m[1]!.isNotEmpty) m[1]!, ...parts];
  }

  /// Readable words of a name, or nothing if none says anything.
  static String _words(String name) {
    final words = name
        .replaceAll(RegExp(r'[._\-]+'), ' ')
        .replaceAllMapped(
          RegExp(r'([a-z])([A-Z0-9])'),
          (m) => '${m[1]} ${m[2]}',
        )
        .toLowerCase()
        .split(' ')
        .where((w) => w.isNotEmpty)
        .expand(_split)
        .toList();
    while (words.isNotEmpty &&
        words.first != words.last &&
        _empty.hasMatch(words.first)) {
      words.removeAt(0);
    }
    if (words.every(_empty.hasMatch)) return '';
    return _capital(words.join(' '));
  }
}

/// A read menu that can also be used: [apply] says what a click changes.
final class MenuScript {
  MenuScript._({
    required this._reader,
    required this.file,
    required this.items,
    required this.icons,
  });

  final MenuReader _reader;
  final String file;
  final List<MenuItem> items;
  final _openKeys = <String>{};

  /// Item id to the `[Resource*]` section of its picture (lower-case).
  final Map<String, String> icons;

  late final ModMenu menu = ModMenu(
    file: file,
    items: items,
    openKeys: _openKeys.toList(),
  );

  _Found? _foundOf(String id) => _reader._found
      .where((f) => f.kind != MenuItemKind.action && f.name == '\$$id')
      .firstOrNull;

  /// Start values from `[Constants]` (lower-case, `$` included).
  late final Map<String, double> defaults = {
    for (final MapEntry(:key, :value) in _reader.machine.start().vars.entries)
      if (key.startsWith(r'$')) key: value,
  };

  Set<String> get persistent => _reader.machine.persistent;

  /// The file of the picture of item [id], as the ini has it (relative to
  /// the ini, or to the importer for old mods).
  String? iconFile(String id) => switch (icons[id]) {
    final section? => textureFile(section),
    null => null,
  };

  /// The file of a [MenuViewPicture.texture], as the ini has it.
  String? textureFile(String texture) => _valueIn(texture, 'filename');

  String? _valueIn(String section, String key) => _reader.machine.ini.sections
      .where((s) => s.nameLower == section)
      .firstOrNull
      ?.valueOf(key);

  /// The files of the pixel shaders that draw the menu, by shader.
  late final Map<String, String> shaderFiles = {
    for (final s in _reader.machine.ini.sections)
      if (s.nameLower.startsWith('customshader') &&
          s.valueOf('draw') != null &&
          s.valueOf('ps') != null)
        s.nameLower: s.valueOf('ps')!,
  };

  static final _fade = RegExp(
    r'(\w+)\.(?:a|w)\s*(?:\*=\s*|=\s*\1\.(?:a|w)\s*\*\s*)(\d*\.\d+)\s*f?\s*;',
  );

  /// How see-through the pixel shader [hlsl] makes the picture. These
  /// shaders show it as it is, or with less alpha for something that is off.
  static double opacityOf(String hlsl) {
    final code = hlsl.replaceAll(
      RegExp(r'//.*|/\*[\s\S]*?\*/', multiLine: true),
      '',
    );
    final m = _fade.firstMatch(code);
    return m == null ? 1 : double.parse(m[2]!).clamp(0, 1).toDouble();
  }

  /// The menu as the game shows it while the variables are [values].
  /// [opacity]: [opacityOf] each of [shaderFiles]. [hasTexture] leaves out
  /// pictures the app cannot show.
  MenuView? view(
    Map<String, double> values, {
    Map<String, double> opacity = const {},
    bool Function(String texture)? hasTexture,
  }) {
    const settle = 12; // Knobs glide to their place.
    final machine = _reader.machine;
    var actions = 0;
    final spots = [
      for (final f in _reader._found)
        (
          page: f.page,
          rect: f.rect,
          item: f.kind == MenuItemKind.action
              ? 'action:${++actions}'
              : f.name.substring(1),
          to: null,
        ),
      for (final l in _reader._links)
        (page: l.from, rect: l.rect, item: null, to: l.to),
    ];
    // Each picture; what moves with a slider, at both its ends.
    final pages = <List<(MenuQuad, {String? slider, MenuQuad? end})>>[];
    final tracks = <String, MenuQuad>{};
    for (var page = 0; page < _reader._pages.length; page++) {
      final sliders = [
        for (final f in _reader._found)
          if (f.page == page && f.kind == MenuItemKind.slider) f,
      ];
      List<MenuQuad> at(Map<_Found, double> places) {
        final s = _reader._pageState(page, {
          ...values,
          for (final MapEntry(key: f, value: t) in places.entries)
            for (final name in [f.name, ...f.twins])
              name: f.values.first + (f.values.last - f.values.first) * t,
        });
        machine.idle(s, settle);
        return machine.frame(s).quads;
      }

      var now = at(const {});
      final half = {for (final f in sliders) f: 0.5};
      final middle = at(half);
      // At an end a picture can be gone: a filled part with no width.
      if (middle.length > now.length) now = middle;
      final moves = <int, (String, MenuQuad, MenuQuad)>{};
      for (final f in sliders) {
        // Not at the ends, for the same reason.
        final low = at({...half, f: 0.1}), high = at({...half, f: 0.9});
        if (low.length != now.length || high.length != now.length) continue;
        final id = f.name.substring(1);
        for (var i = 0; i < now.length; i++) {
          final (a, b) = (low[i], high[i]);
          if (a.texture != b.texture || a.sameRect(b)) continue;
          final (first, last) = (_beyond(a, b, -0.125), _beyond(a, b, 1.125));
          moves[i] = (id, first, last);
          // Where the cursor goes: the middle of a knob, the end of a
          // filled part.
          final knob = (a.w - b.w).abs() < 1;
          final from = knob ? first.cx : first.x + first.w;
          final to = knob ? last.cx : last.x + last.w;
          if (to - from > 1) {
            // As high as the highest: the line itself is thin.
            final tall = [?tracks[id], f.rect, first]
              ..sort((a, b) => b.h.compareTo(a.h));
            tracks[id] = MenuQuad(
              from,
              tall.first.y,
              to - from,
              tall.first.h,
              '',
              '',
            );
          }
        }
      }
      pages.add([
        for (final (i, q) in now.indexed)
          if (hasTexture?.call(q.texture) ?? true)
            switch (moves[i]) {
              (final id, final low, final high) => (low, slider: id, end: high),
              null => (q, slider: null, end: null),
            },
      ]);
    }

    // The part of the window the menu takes up.
    var (left, top, right, bottom) = (
      MenuMachine.windowWidth,
      MenuMachine.windowHeight,
      0.0,
      0.0,
    );
    for (final (q, slider: _, end: _) in pages.expand((p) => p)) {
      if (!_onScreen(q)) continue;
      left = math.min(left, math.max(0, q.x));
      top = math.min(top, math.max(0, q.y));
      right = math.max(right, math.min(MenuMachine.windowWidth, q.x + q.w));
      bottom = math.max(bottom, math.min(MenuMachine.windowHeight, q.y + q.h));
    }
    if (right - left < 1 || bottom - top < 1) return null;
    MenuRect move(MenuQuad q) => _rect(q, left, top);
    return MenuView(
      width: _tenth(right - left),
      height: _tenth(bottom - top),
      pages: [
        for (final (page, quads) in pages.indexed)
          MenuPage(
            pictures: [
              for (final (q, :slider, :end) in quads)
                if (_onScreen(q))
                  MenuViewPicture(
                    texture: q.texture,
                    at: move(q),
                    opacity: opacity[q.shader] ?? 1,
                    flipX: q.flipX,
                    flipY: q.flipY,
                    slider: slider,
                    end: end == null ? null : move(end),
                  ),
            ],
            spots: [
              for (final s in spots)
                if (s.page == page)
                  MenuSpot(
                    move(tracks[s.item] ?? s.rect),
                    item: s.item,
                    page: s.to,
                  ),
            ],
          ),
      ],
    );
  }

  /// The place [t] of the way from [a] to [b], also before and after them.
  static MenuQuad _beyond(MenuQuad a, MenuQuad b, double t) => MenuQuad(
    a.x + (b.x - a.x) * t,
    a.y + (b.y - a.y) * t,
    math.max(0, a.w + (b.w - a.w) * t),
    math.max(0, a.h + (b.h - a.h) * t),
    a.texture,
    a.shader,
    flipX: a.flipX,
    flipY: a.flipY,
  );

  static bool _onScreen(MenuQuad q) =>
      q.x < MenuMachine.windowWidth &&
      q.y < MenuMachine.windowHeight &&
      q.x + q.w >= 0 &&
      q.y + q.h >= 0;

  static double _tenth(double v) => (v * 10).roundToDouble() / 10;

  static MenuRect _rect(MenuQuad q, [double left = 0, double top = 0]) =>
      MenuRect(_tenth(q.x - left), _tenth(q.y - top), _tenth(q.w), _tenth(q.h));

  /// What changes when item [id] is put on [value] (null: one click)
  /// while the variables are [values]: names (`$x`) to new values. The
  /// item is clicked in the mod's own menu code, so what the mod changes
  /// along with it is in there too. Null if the item cannot be put there.
  /// [time] makes a "randomize" button give something new each time.
  Map<String, double>? apply(
    String id,
    double? value,
    Map<String, double> values, {
    double time = 0,
  }) {
    final item = menu.item(id);
    if (item == null) return null;
    final action = item.kind == MenuItemKind.action;
    final f = action ? _actionOf(id) : _foundOf(id);
    if (f == null) return null;
    if (item.kind == MenuItemKind.slider) {
      if (value == null) return null;
      final v = item.values[item.indexOf(value)];
      return {f.name: v, for (final t in f.twins) t: v};
    }
    if (value != null && item.indexOf(value) < 0) return null;

    final machine = _reader.machine;
    var s = _reader._pageState(f.page, values)..time += time;
    final from = s;
    for (var i = 0; i < math.max(1, item.values.length); i++) {
      if (!action && value != null && MenuReader._same(s.vars[f.name], value)) {
        break;
      }
      s = _reader._click(s, f.rect.cx, f.rect.cy).state;
      if (action || value == null) break;
    }
    if (!action && value != null && !MenuReader._same(s.vars[f.name], value)) {
      return null;
    }
    final idle = from.copy();
    machine.idle(idle);
    // `_changes` goes by what was written since the start.
    final all = s.copy()..writes.addAll(s.vars.keys);
    final out = _reader._changes(idle, all);
    // Say it even if it seems to be so already: the game may know better.
    if (!action && value != null) out[f.name] = value;
    return out;
  }

  _Found? _actionOf(String id) {
    final n = int.tryParse(id.split(':').last) ?? 0;
    return _reader._found
        .where((f) => f.kind == MenuItemKind.action)
        .elementAtOrNull(n - 1);
  }

  /// The variables [apply] looks at.
  Set<String> get variables => _reader._kept;

  /// Variables that only follow another one: the bridge sets both at once.
  late final Set<String> twins = {for (final f in _reader._found) ...f.twins};

  /// What `MenuBridge` needs, for the mod [modId] whose ini 3DMigoto calls
  /// [namespace].
  BridgeMenu forBridge(String modId, String namespace) => BridgeMenu(
    modId: modId,
    namespace: _reader.machine.ini.namespace ?? namespace,
    values: {
      for (final MapEntry(:key, :value) in domain.entries)
        if (!twins.contains(key)) key: value,
    },
    twins: {
      for (final f in _reader._found)
        if (f.twins.isNotEmpty) f.name: f.twins,
    },
    shaders: {
      for (final f in _reader._found)
        if (f.shaders.isNotEmpty) f.name: f.shaders,
    },
  );

  /// Shaders of the mod to run after changing [id], e.g. to compute a
  /// shape that the menu only updates while its slider is held.
  Set<String> shadersOf(String id) =>
      (id.startsWith('action:') ? _actionOf(id) : _foundOf(id))?.shaders ??
      const {};

  /// Every value each variable may be put on by this menu (lower-case
  /// names, `$` included).
  late final Map<String, List<double>> domain = () {
    final out = <String, Set<double>>{};
    void add(Map<String, double>? changes) =>
        changes?.forEach((k, v) => (out[k] ??= {}).add(v));

    // From the start, and with everything one click on.
    final moved = Map.of(defaults);
    for (final i in items) {
      if (i.kind == MenuItemKind.button) {
        moved['\$${i.id}'] = i.after(moved['\$${i.id}']);
      }
    }
    for (final i in items) {
      if (i.kind == MenuItemKind.action) {
        add(apply(i.id, null, defaults));
        add(apply(i.id, null, moved));
        continue;
      }
      for (final v in i.values) {
        add(apply(i.id, v, defaults));
        if (i.kind == MenuItemKind.button) add(apply(i.id, v, moved));
      }
    }
    // Switches changed along with another one go both ways.
    for (final i in items) {
      if (i.kind == MenuItemKind.button) {
        (out['\$${i.id}'] ??= {}).addAll(i.values);
      }
    }
    return {for (final e in out.entries) e.key: e.value.toList()};
  }();
}

extension on MenuReader {
  /// The open menu on [page] with the mod's variables on [values].
  MenuState _pageState(int page, Map<String, double> values) {
    final s = _pages[page].copy();
    for (final MapEntry(:key, :value) in values.entries) {
      if (_kept.contains(key)) s.vars[key] = value;
    }
    for (final f in _found) {
      for (final t in f.twins) {
        s.vars[t] = s.vars[f.name] ?? 0;
      }
    }
    machine.idle(s);
    return s;
  }
}

extension on MenuMachine {
  /// Lets [frames] pass.
  void idle(MenuState s, [int frames = 3]) {
    for (var i = 0; i < frames; i++) {
      frame(s);
    }
  }
}

extension on MenuState {
  /// Puts the cursor in a corner, off any menu.
  void cursorAway() {
    cursorX = 0.9995;
    cursorY = 0.9995;
  }
}

final class _Hit {
  const _Hit(this.state, this.changes, this.shaders);
  final MenuState state;
  final Map<String, double> changes;
  final Set<String> shaders;
}

final class _Found {
  _Found({
    required this.page,
    required this.rect,
    required this.name,
    required this.kind,
    required this.values,
    this.twins = const [],
    this.shaders = const {},
    this.frames = const [],
    this.icon,
    this.touches = const {},
  });

  final int page;
  MenuQuad rect;

  /// Its variable, or empty for an action.
  final String name;
  final MenuItemKind kind;
  final List<double> values;

  /// Variables to set along with it.
  final List<String> twins;
  final Set<String> shaders;

  /// What the menu draws at each of [values].
  final List<List<MenuQuad>> frames;
  final String? icon;

  /// Variables it can change.
  final Set<String> touches;
}
