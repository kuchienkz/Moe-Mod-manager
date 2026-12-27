import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:path/path.dart' as p;

import '../platform/game_bridge.dart';
import '../platform/toast.dart';
import 'game_vars.dart';
import 'mod_menus.dart';
import 'settings.dart';

/// Talks to the running game: presses the 3DMigoto reload key after mods
/// change and shows the in-game toast.
final gameBridgeProvider = Provider<GameBridge>((ref) {
  final bridge = GameBridge(ref);
  ref.onDispose(bridge.dispose);
  return bridge;
});

/// State of the elevated key helper, for the Phone page. Starts it when
/// the setting is on (at app start and when switched on).
final elevatedHelperProvider =
    AsyncNotifierProvider<ElevatedHelperController, String>(
      ElevatedHelperController.new,
    );

/// Value: off, running, declined or failed.
class ElevatedHelperController extends AsyncNotifier<String> {
  @override
  Future<String> build() async {
    final on = ref.watch(
      settingsProvider.select((s) => s.value?.elevatedKeys ?? false),
    );
    if (!on) {
      await GameProcessBridge.stopHelper();
      return 'off';
    }
    final r = await GameProcessBridge.startHelper(BuiltinGames.all);
    return r == 'started' ? 'running' : r;
  }

  /// Try again after the user declined UAC.
  Future<void> retry() async {
    state = const AsyncLoading();
    final r = await GameProcessBridge.startHelper(BuiltinGames.all);
    state = AsyncData(r == 'started' ? 'running' : r);
  }
}

final class GameBridge {
  GameBridge(this._ref);

  final Ref _ref;

  /// Quiet time before the reload: changes within it become one reload
  /// and one toast. From the settings (default 600 ms).
  Duration get mergeWindow => Duration(
    milliseconds:
        _ref.read(settingsProvider).value?.reloadDelayMs ??
        AppSettings.defaultReloadDelayMs,
  );

  final _pending = <String, List<String>>{};
  final _timers = <String, Timer>{};

  void dispose() {
    for (final t in _timers.values) {
      t.cancel();
    }
  }

  /// The game's reload key, from the importer's `d3dx.ini`: the nearest
  /// one above the Mods folder (which may be a subfolder of `Mods`).
  Future<KeySpec> reloadKey(String gameId) async {
    final root = _ref.read(settingsProvider).value?.modsRoots[gameId];
    if (root == null) return defaultReloadKey;
    try {
      return reloadKeyFromD3dx(
        await File(p.join(importerDirOf(root), 'd3dx.ini')).readAsString(),
      );
    } on FileSystemException {
      return defaultReloadKey;
    } on FormatException {
      return defaultReloadKey; // Not UTF-8.
    }
  }

  /// Mods of [gameId] changed: [what] says how, e.g. `Ellen: Maid on`.
  /// After a short pause, presses the reload key once if the game runs
  /// (unless auto reload is off), then shows one toast for everything that
  /// changed.
  void modsChanged(String gameId, List<String> what) {
    if (what.isEmpty) return;
    (_pending[gameId] ??= []).addAll(what);
    _timers[gameId]?.cancel();
    _timers[gameId] = Timer(mergeWindow, () => _flush(gameId));
  }

  Future<void> _flush(String gameId) async {
    _timers.remove(gameId);
    final what = _pending.remove(gameId) ?? const [];
    if (what.isEmpty) return;
    final summary = what.length == 1
        ? what.single
        : '${what.length} mods changed';
    final auto = _ref.read(settingsProvider).value?.autoReload ?? true;
    if (auto) {
      await reload(gameId, summary: summary);
    } else {
      await _remind(gameId, summary);
    }
  }

  /// Auto reload is off: tell the player which key to press, if the game
  /// runs.
  Future<void> _remind(String gameId, String summary) async {
    final game = BuiltinGames.byId(gameId);
    if (game == null) return;
    try {
      if (await GameProcessBridge.find(game) == null) return;
      final key = await reloadKey(gameId);
      await GameToast.show('$summary · press ${key.label} to apply');
    } catch (_) {
      // No runner channel (tests).
    }
  }

  /// Presses the reload key now and tells the player. Returns what
  /// happened, so the phone can show it. [toFront]: see [ModKeys.press].
  Future<KeyPressOutcome> reload(
    String gameId, {
    String? summary,
    bool toFront = false,
  }) async {
    final game = BuiltinGames.byId(gameId);
    if (game == null) return KeyPressOutcome.notRunning;
    final key = await reloadKey(gameId);
    final menus = _ref.read(modMenusProvider(gameId).notifier);
    // The game reads the bridge file with the mods: it must be up to date.
    await menus.sync();
    KeyPressOutcome outcome;
    try {
      if (toFront) await GameProcessBridge.toFront(game);
      outcome = await GameProcessBridge.press(game, key);
    } catch (_) {
      outcome = KeyPressOutcome.failed; // No runner channel (tests).
    }
    if (outcome == KeyPressOutcome.notRunning) return outcome;
    if (outcome == KeyPressOutcome.sent) menus.reloaded();
    final head = summary ?? 'Reload';
    final text = outcome == KeyPressOutcome.sent
        ? '$head · reloaded'
        : '$head · press ${key.label} to apply';
    try {
      await GameToast.show(text);
    } catch (_) {
      // No toast window: nothing to tell.
    }
    return outcome;
  }

  /// Why a reload did not happen, for the phone.
  static String? explain(KeyPressOutcome outcome, String keyLabel) =>
      switch (outcome) {
        KeyPressOutcome.sent => null,
        KeyPressOutcome.notRunning => 'The game is not running.',
        KeyPressOutcome.notForeground =>
          'The game window is not in front. Press $keyLabel in the game.',
        KeyPressOutcome.elevated =>
          'The game runs as administrator, so Windows blocks key presses '
              'from the app. Press $keyLabel in the game, or turn on "Press '
              'keys in games run as administrator" on the PC (Settings, Phone and browsers).',
        KeyPressOutcome.failed =>
          'Could not press $keyLabel. Press it in the game.',
      };
}
