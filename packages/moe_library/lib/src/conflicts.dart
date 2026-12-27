import 'package:moe_core/moe_core.dart';

import 'library_mod.dart';

/// Two active mods that replace the same thing.
final class ModConflict {
  const ModConflict(this.a, this.b, this.shared);

  /// Mod ids, `a < b`.
  final String a;
  final String b;

  /// How many override keys (hash, or hash@match_first_index) they share.
  final int shared;

  String get pairKey => conflictPairKey(a, b);

  String other(String id) => id == a ? b : a;
}

/// Order-independent key for a pair of mod ids.
String conflictPairKey(String x, String y) =>
    x.compareTo(y) < 0 ? '$x|$y' : '$y|$x';

/// Finds active mods sharing override keys. Pairs in [allowed] (see
/// [conflictPairKey]) are skipped. Most shared first.
///
/// Keys found in mods of two or more different characters (all mods, on or
/// off) are shared assets, such as a common normal map, and never count:
/// two mods for different characters both touching them is normal. So run
/// the classifier first.
List<ModConflict> findConflicts(
  List<LibraryMod> mods, {
  Set<String> allowed = const {},
}) {
  final charsByKey = <String, Set<String>>{};
  for (final m in mods) {
    final c = m.characterId;
    if (c == null) continue;
    for (final k in m.conflictKeys) {
      (charsByKey[k] ??= {}).add(c);
    }
  }
  bool sharedAsset(String key) => (charsByKey[key]?.length ?? 0) > 1;

  final byKey = <String, List<String>>{};
  for (final m in mods) {
    if (!m.active) continue;
    for (final k in m.conflictKeys) {
      if (sharedAsset(k)) continue;
      (byKey[k] ??= []).add(m.id);
    }
  }

  final shared = <String, int>{};
  for (final ids in byKey.values) {
    if (ids.length < 2) continue;
    for (var i = 0; i < ids.length; i++) {
      for (var j = i + 1; j < ids.length; j++) {
        final key = conflictPairKey(ids[i], ids[j]);
        if (allowed.contains(key)) continue;
        shared.update(key, (n) => n + 1, ifAbsent: () => 1);
      }
    }
  }

  return [
    for (final MapEntry(:key, :value) in shared.entries)
      ModConflict(key.split('|')[0], key.split('|')[1], value),
  ]..sort((x, y) => y.shared.compareTo(x.shared));
}

/// Mods to turn off along with [changes] (mod id to wanted enabled state),
/// so the mods it turns on clash with nothing: mods that would be active
/// and share an override key with one of them, judged as [findConflicts]
/// does (allowed pairs and shared assets aside). Mods named in [changes]
/// are left as asked, so two mods turned on together may still clash.
List<LibraryMod> clashingWith(
  List<LibraryMod> mods,
  Map<String, bool> changes, {
  Set<String> allowed = const {},
}) {
  final turnedOn = {
    for (final MapEntry(:key, :value) in changes.entries)
      if (value) key,
  };
  if (turnedOn.isEmpty) return const [];
  final after = [
    for (final m in mods)
      switch (changes[m.id]) {
        final on? when on != m.enabled => m.copyWith(
          folderName: ModFolderName.forState(m.folderName, enabled: on),
        ),
        _ => m,
      },
  ];
  final off = <String>{};
  for (final c in findConflicts(after, allowed: allowed)) {
    for (final (mine, other) in [(c.a, c.b), (c.b, c.a)]) {
      if (turnedOn.contains(mine) && !changes.containsKey(other)) {
        off.add(other);
      }
    }
  }
  return [
    for (final m in mods)
      if (off.contains(m.id)) m,
  ];
}
