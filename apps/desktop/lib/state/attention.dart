import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_protocol/moe_protocol.dart';

import 'download_history.dart';
import 'downloads.dart';
import 'game_library.dart';
import 'remote_installs.dart';
import 'sources.dart';

/// What needs a look in a game's library, as the phone lists it too.
final attentionProvider = Provider.family<List<Attention>, String>((
  ref,
  gameId,
) {
  final lib = ref.watch(gameLibraryProvider(gameId));
  if (lib.modsRoot == null) return const [];
  final updates = ref.watch(modUpdatesProvider(gameId)).updates;
  final game = ref.watch(gameProvider(gameId));
  return attentionOf(
    GameState(
      gameId: gameId,
      mods: [
        for (final m in lib.mods)
          m.toSummary(hasUpdate: updates.containsKey(m.id)),
      ],
      conflicts: [for (final c in lib.conflicts) (c.a, c.b)],
      duplicates: [
        for (final d in lib.duplicates) (kind: d.kind.name, modIds: d.modIds),
      ],
      downloads: downloadList(
        gameId,
        queue: ref.watch(downloadQueueProvider),
        phone: ref.watch(remoteInstallsProvider),
        history: const [],
      ),
    ),
    characterName: game.characterName,
  );
});
