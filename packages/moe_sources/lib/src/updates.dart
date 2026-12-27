import 'package:moe_core/moe_core.dart';

import 'mod_source.dart';

/// A linked mod whose source has something newer.
final class ModUpdate {
  const ModUpdate({
    required this.modId,
    required this.link,
    required this.release,
  });

  final String modId;
  final SourceLink link;
  final SourceRelease release;
}

/// Finds updates for [linked] mods (mod id to link). Asks each source once
/// for all its items; sources that are missing or fail are skipped, and
/// their errors returned. A mod counts as updated only when both dates are
/// known and the source's is later.
Future<({List<ModUpdate> updates, Map<String, String> errors})> checkUpdates(
  Map<String, SourceLink> linked,
  List<ModSource> sources,
) async {
  final bySource = <String, List<MapEntry<String, SourceLink>>>{};
  for (final e in linked.entries) {
    (bySource[e.value.sourceId] ??= []).add(e);
  }
  final updates = <ModUpdate>[];
  final errors = <String, String>{};
  for (final MapEntry(key: sourceId, value: mods) in bySource.entries) {
    final source = sources.where((s) => s.id == sourceId).firstOrNull;
    if (source == null) continue;
    final Map<String, SourceRelease> releases;
    try {
      releases = await source.releases([for (final m in mods) m.value.itemId]);
    } on SourceException catch (e) {
      errors[sourceId] = e.message;
      continue;
    }
    for (final MapEntry(key: modId, value: link) in mods) {
      final r = releases[link.itemId];
      if (r == null) continue;
      if (isNewer(r, link)) {
        updates.add(ModUpdate(modId: modId, link: link, release: r));
      }
    }
  }
  return (updates: updates, errors: errors);
}

/// True if [release] is later than what [link] recorded. Allows a minute
/// of slack for clocks and rounding.
bool isNewer(SourceRelease release, SourceLink link) {
  final now = release.updatedAt;
  final had = link.updatedAt;
  if (now == null || had == null) return false;
  return now.difference(had) > const Duration(minutes: 1);
}
