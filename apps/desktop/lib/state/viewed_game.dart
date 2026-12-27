import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';

import 'settings.dart';

/// Id of the game on screen: every page is about it, and the app wears its
/// accent color.
final viewedGameProvider = NotifierProvider<ViewedGame, String?>(
  ViewedGame.new,
);

class ViewedGame extends Notifier<String?> {
  /// The game of the last run (the settings are loaded before the first
  /// frame), else the first one that is set up.
  @override
  String? build() {
    final settings = ref.read(settingsProvider).value;
    final games = BuiltinGames.all;
    return (games.where((g) => g.id == settings?.lastGame).firstOrNull ??
            games.where((g) => settings?.modsRoots[g.id] != null).firstOrNull ??
            games.firstOrNull)
        ?.id;
  }

  void set(String gameId) {
    if (gameId == state) return;
    state = gameId;
    // Not before the settings are loaded: that would save empty ones.
    if (ref.read(settingsProvider).hasValue) {
      unawaited(ref.read(settingsProvider.notifier).setLastGame(gameId));
    }
  }
}
