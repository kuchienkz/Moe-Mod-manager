import 'package:moe_core/moe_core.dart';
import 'package:path/path.dart' as p;

import 'library_mod.dart';

/// Works out which character each mod is for.
///
/// Signals, each adding to a character's score:
/// - user choice: final, nothing else counts;
/// - nearest folder above the mod named after one character: +6;
/// - the mod's own folder name: +3;
/// - ini file names and `[TextureOverride*]` section names: +2;
/// - hashes shared with mods already sorted with confidence (score 5+ or
///   user choice), when they point at one character only: +4.
///
/// The top score wins if it is at least 2 and not tied. Otherwise the mod
/// is unassigned.
final class ModClassifier {
  ModClassifier(this.game) : _matcher = CharacterMatcher(game.characters);

  final GameDefinition game;
  final CharacterMatcher _matcher;

  static const _containerScore = 6;
  static const _folderScore = 3;
  static const _iniScore = 2;
  static const _hashScore = 4;
  static const _minScore = 2;
  static const _confident = 5;

  /// Returns [mods] with [LibraryMod.characterId] and
  /// [LibraryMod.characterSource] set. [overrides] maps mod id to a
  /// character id, or [unassignedOverride].
  List<LibraryMod> classify(
    List<LibraryMod> mods, {
    Map<String, String> overrides = const {},
  }) {
    // Pass 1: names.
    final scores = <String, _Score>{for (final m in mods) m.id: _nameScore(m)};

    // Learn hashes from confident results.
    final votes = <String, Map<String, int>>{};
    for (final m in mods) {
      final o = overrides[m.id];
      final String? char;
      if (o != null) {
        char = o == unassignedOverride ? null : o;
      } else {
        final best = scores[m.id]!.best;
        char = best != null && best.score >= _confident ? best.id : null;
      }
      if (char == null) continue;
      for (final h in m.hashes) {
        (votes[h] ??= {}).update(char, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    final hashOwner = <String, String>{
      for (final MapEntry(:key, :value) in votes.entries)
        if (value.length == 1) key: value.keys.single,
    };

    // Pass 2: hashes.
    return [
      for (final m in mods)
        _resolve(m, overrides[m.id], scores[m.id]!, hashOwner),
    ];
  }

  _Score _nameScore(LibraryMod m) {
    final s = _Score();

    // Nearest container named after exactly one character.
    if (m.groupRelativePath case final g?) {
      if (_matcher.folderCharacter(g) case final id?) {
        s.add(id, _containerScore, CharacterSource.container);
      }
    }

    for (final id in _matcher.match(m.name)) {
      s.add(id, _folderScore, CharacterSource.folder);
    }

    final iniText = [
      for (final f in m.iniFiles) p.posix.basenameWithoutExtension(f),
      for (final sec in m.overrideSections)
        sec.replaceFirst(RegExp('^textureoverride', caseSensitive: false), ''),
    ].join(' ');
    for (final id in _matcher.match(iniText)) {
      s.add(id, _iniScore, CharacterSource.ini);
    }
    return s;
  }

  LibraryMod _resolve(
    LibraryMod m,
    String? override,
    _Score names,
    Map<String, String> hashOwner,
  ) {
    if (override != null) {
      final id = override == unassignedOverride ? null : override;
      return m.copyWith(
        characterId: () => id,
        characterSource: () => CharacterSource.user,
      );
    }

    final s = names.copy();
    final counts = <String, int>{};
    for (final h in m.hashes) {
      final owner = hashOwner[h];
      if (owner != null) counts.update(owner, (n) => n + 1, ifAbsent: () => 1);
    }
    if (counts.isNotEmpty) {
      final top = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
      final needed = (m.hashes.length * 0.2).ceil().clamp(2, 1 << 30);
      if (top.value >= needed) {
        s.add(top.key, _hashScore, CharacterSource.hashes);
      }
    }

    final best = s.best;
    if (best == null || best.score < _minScore) {
      return m.copyWith(characterId: () => null, characterSource: () => null);
    }
    return m.copyWith(
      characterId: () => best.id,
      characterSource: () => best.source,
    );
  }
}

final class _Score {
  final _total = <String, int>{};

  /// Strongest single signal per character, for "why".
  final _source = <String, ({int points, CharacterSource source})>{};

  void add(String id, int points, CharacterSource source) {
    _total.update(id, (n) => n + points, ifAbsent: () => points);
    final prev = _source[id];
    if (prev == null || points > prev.points) {
      _source[id] = (points: points, source: source);
    }
  }

  _Score copy() => _Score()
    .._total.addAll(_total)
    .._source.addAll(_source);

  /// Highest total, or null if empty or tied.
  ({String id, int score, CharacterSource source})? get best {
    if (_total.isEmpty) return null;
    final sorted = _total.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (sorted.length > 1 && sorted[0].value == sorted[1].value) return null;
    final top = sorted.first;
    return (id: top.key, score: top.value, source: _source[top.key]!.source);
  }
}
