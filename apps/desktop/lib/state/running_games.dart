import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';

import '../platform/game_bridge.dart';
import 'game_library.dart';

/// Ids of the set-up games whose process runs now. Checked every few
/// seconds; the phone uses it to open the running game's tab.
final runningGamesProvider = NotifierProvider<RunningGames, Set<String>>(
  RunningGames.new,
);

class RunningGames extends Notifier<Set<String>> {
  static const every = Duration(seconds: 3);

  bool _busy = false;

  @override
  Set<String> build() {
    final timer = Timer.periodic(every, (_) => unawaited(_check()));
    ref.onDispose(timer.cancel);
    Future.microtask(_check);
    return const {};
  }

  Future<void> _check() async {
    if (_busy || !ref.mounted) return;
    _busy = true;
    try {
      final now = <String>{};
      for (final g in BuiltinGames.all) {
        if (ref.read(gameLibraryProvider(g.id)).modsRoot == null) continue;
        try {
          if (await GameProcessBridge.find(g) != null) now.add(g.id);
        } catch (_) {
          // Channel missing (tests) or the runner failed: not running.
        }
      }
      if (!ref.mounted) return;
      if (now.length != state.length || !now.containsAll(state)) {
        state = now;
      }
    } finally {
      _busy = false;
    }
  }
}
