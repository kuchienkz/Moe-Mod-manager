import 'package:moe_core/moe_core.dart';

import 'downloads.dart';
import 'library_state.dart';

/// Something in a library the user should look at. Both apps show the same
/// list, in the same words ([attentionOf]).
sealed class Attention {
  const Attention();

  String get title;

  /// One word for it, e.g. `Conflict`.
  String get kind;
  String get text;

  /// Whose picture to show; null: none.
  ModSummary? get mod;

  /// Stays the same while it is about the same thing.
  String get key;
}

/// Two mods that are on and replace the same parts.
final class ConflictAttention extends Attention {
  const ConflictAttention(this.a, this.b, {this.character});

  final ModSummary a;
  final ModSummary b;

  /// Name of the character both are for, if so.
  final String? character;

  @override
  String get title => '${a.name} and ${b.name}';
  @override
  String get kind => 'Conflict';
  @override
  String get text => character == null
      ? 'Both replace the same parts, so the game may mix them up.'
      : 'Both change $character, so the game may mix them up.';
  @override
  ModSummary get mod => a;
  @override
  String get key => 'conflict ${a.id} ${b.id}';
}

/// A download that waits for the user at the PC.
final class InstallAttention extends Attention {
  const InstallAttention(this.download);

  final DownloadInfo download;

  @override
  String get title => download.title;
  @override
  String get kind => 'Waiting to install';
  @override
  String get text => switch (download.message) {
    final m? when m.isNotEmpty => m,
    _ =>
      download.origin == DownloadOrigin.phone
          ? 'Sent from your phone. The PC waits for you before installing.'
          : 'Downloaded. Choose where it goes and what to install.',
  };
  @override
  ModSummary? get mod => null;
  @override
  String get key => 'install ${download.id}';
}

/// A mod whose page has a newer version.
final class UpdateAttention extends Attention {
  const UpdateAttention(this.mod);

  @override
  final ModSummary mod;

  @override
  String get title => mod.name;
  @override
  String get kind => 'Update';
  @override
  String get text =>
      'Its mod page has a newer version. Your on or off choice is kept.';
  @override
  String get key => 'update ${mod.id}';
}

/// Copies or versions of one mod.
final class DuplicateAttention extends Attention {
  const DuplicateAttention(this.mods, {required this.exact});

  final List<ModSummary> mods;

  /// The very same files; false: versions of one mod.
  final bool exact;

  /// The copy that can go: one that is off, else the last. Null for
  /// versions, where the user has to say which.
  ModSummary? get spare =>
      !exact ? null : mods.where((m) => !m.active).lastOrNull ?? mods.last;

  @override
  String get title => exact
      ? '${mods.first.name}, ${mods.length == 2 ? 'twice' : '${mods.length} times'}'
      : mods.map((m) => m.name).join(', ');
  @override
  String get kind => 'Duplicate';
  @override
  String get text {
    final paths = mods.map((m) => m.relativePath).join(' and ');
    return exact
        ? 'These folders hold the same files: $paths.'
        : 'These look like versions of one mod. Keep the one you want.';
  }

  @override
  ModSummary get mod => mods.first;
  @override
  String get key => 'duplicate ${mods.map((m) => m.id).join(' ')}';
}

/// Everything in [state] the user should look at, most pressing first.
/// [characterName] turns a character id into a name.
List<Attention> attentionOf(
  GameState state, {
  required String Function(String id) characterName,
}) {
  final byId = {for (final m in state.mods) m.id: m};
  // Two copies of one mod clash, of course: listed as duplicates only.
  bool copies(String a, String b) => state.duplicates.any(
    (d) => d.kind == 'exact' && d.modIds.contains(a) && d.modIds.contains(b),
  );
  return [
    for (final (x, y) in state.conflicts)
      if ((byId[x], byId[y]) case (final a?, final b?) when !copies(x, y))
        ConflictAttention(
          a,
          b,
          character: a.characterId != null && a.characterId == b.characterId
              ? characterName(a.characterId!)
              : null,
        ),
    for (final d in state.downloads)
      if (d.status == DownloadStatus.waiting ||
          d.status == DownloadStatus.ready)
        InstallAttention(d),
    for (final m in state.mods)
      if (m.hasUpdate) UpdateAttention(m),
    for (final d in state.duplicates)
      if ([for (final id in d.modIds) ?byId[id]] case final mods
          when mods.length > 1)
        DuplicateAttention(mods, exact: d.kind == 'exact'),
  ];
}
