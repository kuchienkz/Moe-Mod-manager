import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:path/path.dart' as p;

import 'game_library.dart';
import 'game_vars.dart';

/// The look each hotkey of a game's mods is on: mod id to `[Key*]` section
/// to position in its value lists (-1: none matches).
///
/// Values come from the ini's `[Constants]`, then from [gameVarsProvider].
final keyStatesProvider =
    NotifierProvider.family<KeyStates, Map<String, Map<String, int>>, String>(
      KeyStates.new,
    );

class KeyStates extends Notifier<Map<String, Map<String, int>>> {
  KeyStates(this.gameId);

  final String gameId;

  /// Mod id to what its inis say, with the files it was read from.
  final _inis = <String, ({String stamp, List<_IniKeys> inis})>{};

  bool _busy = false;
  bool _again = false;

  @override
  Map<String, Map<String, int>> build() {
    ref.listen(gameLibraryProvider(gameId).select((s) => s.mods), (_, _) {
      unawaited(_refresh());
    });
    ref.listen(gameVarsProvider(gameId), (_, _) => _update());
    Future.microtask(_refresh);
    return const {};
  }

  /// The look [section] of [modId] is on, if known.
  int? lookOf(String modId, String section) {
    final s = section.toLowerCase();
    for (final e in (state[modId] ?? const <String, int>{}).entries) {
      if (e.key.toLowerCase() == s) return e.value;
    }
    return null;
  }

  /// Records that [section] of [mod] is now on look [index] (-1: back to
  /// the defaults, a `toggle` turned off), after the app pressed its key.
  void pressed(LibraryMod mod, String section, int index) {
    final inis = _inis[mod.id]?.inis;
    if (inis == null) return;
    final s = section.toLowerCase();
    for (final ini in inis) {
      final b = ini.bindings
          .where((b) => b.section.toLowerCase() == s)
          .firstOrNull;
      if (b == null) continue;
      final values = index < 0
          ? {
              for (final name in b.variables.keys)
                name.toLowerCase(): ini.defaults[name.toLowerCase()] ?? 0,
            }
          : b.valuesAt(index);
      if (values == null) return;
      ref.read(gameVarsProvider(gameId).notifier).record(mod.id, {
        for (final MapEntry(:key, :value) in values.entries)
          d3dxUserKey(ini.path, key): value,
      });
      return;
    }
  }

  void _update() {
    final next = _compute(ref.read(gameLibraryProvider(gameId)).mods);
    if (!_same(next, state)) state = next;
  }

  Future<void> _refresh() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        final lib = ref.read(gameLibraryProvider(gameId));
        await _readInis(lib.mods, lib.modsRoot);
        if (!ref.mounted) return;
        _update();
      } while (_again && ref.mounted);
    } finally {
      _busy = false;
    }
  }

  Future<void> _readInis(List<LibraryMod> mods, String? modsRoot) async {
    if (modsRoot == null) return;
    final importer = importerDirOf(modsRoot);
    final ids = {for (final m in mods) m.id};
    _inis.removeWhere((id, _) => !ids.contains(id));
    for (final m in mods) {
      if (m.keyBindings.isEmpty) {
        _inis.remove(m.id);
        continue;
      }
      final stamp = '${m.absolutePath}|${m.fingerprint}';
      if (_inis[m.id]?.stamp == stamp) continue;
      final inis = <_IniKeys>[];
      for (final rel in m.iniFiles) {
        final path = p.joinAll([m.absolutePath, ...rel.split('/')]);
        try {
          final bytes = await File(path).readAsBytes();
          final ini = MigotoIni.parse(utf8.decode(bytes, allowMalformed: true));
          if (ini.keyBindings.isEmpty) continue;
          inis.add(
            _IniKeys(
              path:
                  ini.namespace ??
                  p.relative(path, from: importer).replaceAll(r'\', '/'),
              bindings: ini.keyBindings,
              defaults: VariantWalker(ini).defaults,
              persist: persistVariables(ini),
            ),
          );
        } on FileSystemException {
          // Gone or locked; the next scan brings it back.
        }
      }
      _inis[m.id] = (stamp: stamp, inis: inis);
    }
  }

  Map<String, Map<String, int>> _compute(List<LibraryMod> mods) {
    final vars = ref.read(gameVarsProvider(gameId).notifier);
    final out = <String, Map<String, int>>{};
    for (final m in mods) {
      final inis = _inis[m.id]?.inis;
      if (inis == null || inis.isEmpty) continue;
      final keys = <String, int>{};
      for (final ini in inis) {
        final values = {...ini.defaults};
        for (final b in ini.bindings) {
          for (final raw in b.variables.keys) {
            final name = raw.toLowerCase();
            final key = d3dxUserKey(ini.path, name);
            final now = vars.valueOf(
              m.id,
              key,
              persist: ini.persist.contains(name),
            );
            if (now != null) values[name] = now;
          }
        }
        for (final b in ini.bindings) {
          if (b.variables.isEmpty) continue;
          keys.putIfAbsent(b.section, () => b.lookIndexOf(values));
        }
      }
      if (keys.isNotEmpty) out[m.id] = keys;
    }
    return out;
  }

  static bool _same(
    Map<String, Map<String, int>> a,
    Map<String, Map<String, int>> b,
  ) {
    if (a.length != b.length) return false;
    for (final MapEntry(:key, :value) in a.entries) {
      final other = b[key];
      if (other == null || other.length != value.length) return false;
      for (final e in value.entries) {
        if (other[e.key] != e.value) return false;
      }
    }
    return true;
  }
}

/// The keys of one ini of a mod.
final class _IniKeys {
  const _IniKeys({
    required this.path,
    required this.bindings,
    required this.defaults,
    required this.persist,
  });

  /// Under the importer folder, `/`-separated (`Mods/x/a.ini`).
  final String path;
  final List<KeyBinding> bindings;
  final Map<String, double> defaults;
  final Set<String> persist;
}
