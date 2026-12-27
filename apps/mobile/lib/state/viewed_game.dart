import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';

import 'link.dart';

/// Id of the game on screen, or the last one that was: the app wears its
/// accent color.
final viewedGameProvider = NotifierProvider<ViewedGame, String?>(
  ViewedGame.new,
);

class ViewedGame extends Notifier<String?> {
  @override
  String? build() => BuiltinGames.all.firstOrNull?.id;

  void set(String gameId) => state = gameId;
}

/// That game's characters, as the PC sent them.
final viewedCharactersProvider = Provider<List<GameCharacter>>((ref) {
  final id = ref.watch(viewedGameProvider);
  if (id == null) return const [];
  ref.watch(linkTickProvider);
  final state = ref.watch(syncClientProvider).value?.mirror?.games[id];
  return gameFrom(id, state)?.characters ?? const [];
});
