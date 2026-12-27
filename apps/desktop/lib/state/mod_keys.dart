import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_protocol/moe_protocol.dart';

import '../platform/game_bridge.dart';
import 'game_bridge.dart';
import 'game_library.dart';
import 'key_states.dart';

/// What came of a key press. [message] says why it did not work.
typedef KeyResult = ({
  CommandStatus status,
  String? message,
  ErrorReport? report,
});

/// Presses the hotkeys of mods in the running game, for the phone and for
/// the mod panel, and keeps track of the look each key is on.
final modKeysProvider = Provider<ModKeys>(ModKeys.new);

typedef _Target = ({GameDefinition game, LibraryMod mod, KeyBinding binding});

final class ModKeys {
  const ModKeys(this._ref);

  final Ref _ref;

  /// Gap between presses when walking to a look, so the game sees each.
  static const pressGap = Duration(milliseconds: 80);

  static KeyResult _reject(String why) =>
      (status: CommandStatus.rejected, message: why, report: null);

  /// Presses the key of `[section]`. [toFront] brings the game to the
  /// front first (this app is there when its own buttons are used).
  Future<KeyResult> press(
    String gameId,
    String modId,
    String section, {
    bool reverse = false,
    bool toFront = false,
  }) async {
    final (t, why) = _target(gameId, modId, section);
    if (t == null) return _reject(why!);
    final spec = t.binding.keySpec(reverse: reverse);
    if (spec == null) return _reject('That key is not a keyboard key.');
    final states = _ref.read(keyStatesProvider(gameId).notifier);
    final before = states.lookOf(modId, t.binding.section);
    final (outcome, report) = await _press(t, spec, toFront: toFront);
    if (outcome == KeyPressOutcome.sent && before != null) {
      states.pressed(
        t.mod,
        t.binding.section,
        t.binding.nextLook(before, reverse: reverse),
      );
    }
    return _result(outcome, spec, report);
  }

  /// Presses the key forward (or back, when shorter) until it is on look
  /// [index] (-1: off).
  Future<KeyResult> select(
    String gameId,
    String modId,
    String section,
    int index, {
    bool toFront = false,
  }) async {
    final (t, why) = _target(gameId, modId, section);
    if (t == null) return _reject(why!);
    final b = t.binding;
    final forward = b.keySpec();
    if (forward == null) return _reject('That key is not a keyboard key.');
    final states = _ref.read(keyStatesProvider(gameId).notifier);
    var current = states.lookOf(modId, b.section) ?? -1;
    final plan = pressesToLook(b, current, index, hasBack: b.hasBack);
    if (plan == null) {
      return _reject(
        b.type.toLowerCase() == 'hold'
            ? '${b.label} is a hold key: it has no looks to pick.'
            : '${b.label} has no look ${index + 1}.',
      );
    }
    final (:presses, :reverse) = plan;
    final spec = b.keySpec(reverse: reverse)!;
    for (var i = 0; i < presses; i++) {
      if (i > 0) await Future<void>.delayed(pressGap);
      final (outcome, report) = await _press(
        t,
        spec,
        toFront: toFront && i == 0,
      );
      if (outcome != KeyPressOutcome.sent) {
        return _result(outcome, spec, report);
      }
      current = b.nextLook(current, reverse: reverse);
      states.pressed(t.mod, b.section, current);
    }
    return (status: CommandStatus.applied, message: null, report: null);
  }

  /// The key's target, or the reason it cannot be pressed.
  (_Target?, String?) _target(String gameId, String modId, String section) {
    final game = BuiltinGames.byId(gameId);
    if (game == null) return (null, 'This game is not set up on the PC.');
    final lib = _ref.read(gameLibraryProvider(gameId));
    final mod = lib.mods.where((m) => m.id == modId).firstOrNull;
    if (mod == null) return (null, 'Mod not found on the PC.');
    if (!mod.active) return (null, '${mod.name} is off. Turn it on first.');
    final s = section.toLowerCase();
    final binding = mod.keyBindings
        .where((k) => k.section.toLowerCase() == s)
        .firstOrNull;
    if (binding == null) return (null, 'The mod has no key $section.');
    return ((game: game, mod: mod, binding: binding), null);
  }

  /// The outcome and, if it threw, a report.
  Future<(KeyPressOutcome, ErrorReport?)> _press(
    _Target t,
    KeySpec spec, {
    required bool toFront,
  }) async {
    try {
      if (toFront) await GameProcessBridge.toFront(t.game);
      return (await GameProcessBridge.press(t.game, spec), null);
    } catch (e, s) {
      return (
        KeyPressOutcome.failed,
        ErrorReport.from(
          e,
          s,
          where: 'Press mod key',
          data: {
            'game': t.game.id,
            'mod': t.mod.name,
            'section': t.binding.section,
          },
        ),
      );
    }
  }

  static KeyResult _result(
    KeyPressOutcome outcome,
    KeySpec spec,
    ErrorReport? report,
  ) => (
    status: switch (outcome) {
      KeyPressOutcome.sent => CommandStatus.applied,
      KeyPressOutcome.notRunning ||
      KeyPressOutcome.notForeground => CommandStatus.rejected,
      KeyPressOutcome.elevated ||
      KeyPressOutcome.failed => CommandStatus.failed,
    },
    message: GameBridge.explain(outcome, spec.label),
    report: report,
  );
}
