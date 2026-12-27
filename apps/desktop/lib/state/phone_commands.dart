import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_protocol/moe_protocol.dart';

import '../platform/game_bridge.dart';
import 'download_history.dart';
import 'downloads.dart';
import 'game_bridge.dart';
import 'game_library.dart';
import 'mod_keys.dart';
import 'mod_menus.dart';
import 'remote_installs.dart';

/// Runs a batch of commands from the phone. One result per command, in
/// order. Mod switches for one game become one journaled op, so Undo on
/// the PC reverses a phone batch as a whole.
Future<List<CommandResult>> runPhoneCommands(
  Ref ref,
  List<Command> commands,
) async {
  final results = List<CommandResult?>.filled(commands.length, null);

  // Mod switches, grouped by game. A later command for the same mod wins.
  final byGame = <String, Map<String, ({bool enabled, List<int> at})>>{};
  for (var i = 0; i < commands.length; i++) {
    if (commands[i] case final SetModEnabled c) {
      final mods = byGame[c.gameId] ??= {};
      final earlier = mods[c.modId];
      mods[c.modId] = (enabled: c.enabled, at: [...?earlier?.at, i]);
    }
  }
  for (final MapEntry(key: gameId, value: wanted) in byGame.entries) {
    final answers = await _setMods(ref, gameId, wanted);
    for (final MapEntry(key: modId, value: w) in wanted.entries) {
      for (final i in w.at) {
        final a = answers[modId]!;
        results[i] = CommandResult(
          cmdId: commands[i].cmdId,
          status: a.status,
          message: a.message,
          detail: a.report?.toJson(),
        );
      }
    }
  }

  for (var i = 0; i < commands.length; i++) {
    final c = commands[i];
    switch (c) {
      case SetModEnabled():
        break; // Done above.
      case ReloadMods(:final gameId):
        results[i] = await _reload(ref, c.cmdId, gameId);
      case PressModKey():
        results[i] = _keyResult(
          c.cmdId,
          await ref
              .read(modKeysProvider)
              .press(c.gameId, c.modId, c.section, reverse: c.reverse),
        );
      case SelectLook():
        results[i] = _keyResult(
          c.cmdId,
          await ref
              .read(modKeysProvider)
              .select(c.gameId, c.modId, c.section, c.index),
        );
      case SetMenuItem():
        results[i] = _keyResult(
          c.cmdId,
          await ref
              .read(modMenusProvider(c.gameId).notifier)
              .set(c.modId, c.item, c.value),
        );
      case ApplyProfile(:final gameId, :final profileId):
        results[i] = await _bulk(ref, c.cmdId, gameId, (lib) async {
          final name = ref
              .read(gameLibraryProvider(gameId))
              .profiles
              .where((p) => p.id == profileId)
              .firstOrNull
              ?.name;
          final r = await lib.applyProfile(profileId);
          return (changed: r.changed, error: r.error, what: 'Profile $name');
        });
      case InstallFromSource():
        results[i] = ref.read(remoteInstallsProvider.notifier).start(c);
      case DeleteMod():
        results[i] = await _deleteMod(ref, c);
      case SetCharacter():
        results[i] = await _setCharacter(ref, c);
      case RetryDownload(:final gameId, :final downloadId):
        final ok = ref
            .read(downloadHistoryProvider.notifier)
            .retry(gameId, downloadId);
        results[i] = CommandResult(
          cmdId: c.cmdId,
          status: ok ? CommandStatus.applied : CommandStatus.rejected,
          message: ok ? null : 'That download is not one that failed.',
        );
      case ClearDownloads(:final gameId):
        ref.read(downloadHistoryProvider.notifier).clearCompleted(gameId);
        results[i] = CommandResult(
          cmdId: c.cmdId,
          status: CommandStatus.applied,
        );
      case KeepMods(:final gameId, :final duplicates, :final modIds):
        results[i] = await _keepMods(ref, c.cmdId, gameId, duplicates, modIds);
      case DiscardInstall(:final gameId, :final downloadId):
        await discardInstall(
          gameId,
          downloadId,
          phone: ref.read(remoteInstallsProvider.notifier),
          own: ref.read(downloadQueueProvider.notifier),
        );
        results[i] = CommandResult(
          cmdId: c.cmdId,
          status: CommandStatus.applied,
        );
      case TurnAllOff(:final gameId):
        results[i] = await _bulk(ref, c.cmdId, gameId, (lib) async {
          final r = await lib.turnAllOff();
          return (changed: r.changed, error: r.error, what: 'All mods off');
        });
    }
  }
  return [for (final r in results) r!];
}

typedef _Answer = ({
  CommandStatus status,
  String? message,
  ErrorReport? report,
});

Future<Map<String, _Answer>> _setMods(
  Ref ref,
  String gameId,
  Map<String, ({bool enabled, List<int> at})> wanted,
) async {
  _Answer reject(String m) =>
      (status: CommandStatus.rejected, message: m, report: null);
  final game = BuiltinGames.byId(gameId);
  final lib = game == null ? null : ref.read(gameLibraryProvider(gameId));
  if (game == null || lib == null || lib.modsRoot == null) {
    final r = reject('This game is not set up on the PC.');
    return {for (final id in wanted.keys) id: r};
  }

  final answers = <String, _Answer>{};
  final byId = {for (final m in lib.mods) m.id: m};
  final changes = <({LibraryMod mod, bool enabled})>[];
  for (final MapEntry(key: modId, value: w) in wanted.entries) {
    final mod = byId[modId];
    if (mod == null) {
      answers[modId] = reject('Mod not found on the PC (removed or renamed).');
    } else if (mod.enabled == w.enabled) {
      answers[modId] = (
        status: CommandStatus.applied,
        message: null,
        report: null,
      );
    } else {
      changes.add((mod: mod, enabled: w.enabled));
    }
  }
  if (changes.isEmpty) return answers;

  final label = changes.length == 1
      ? '${changes.single.enabled ? 'Enable' : 'Disable'} '
            '${changes.single.mod.name} (phone)'
      : 'Change ${changes.length} mods (phone)';
  final error = await ref
      .read(gameLibraryProvider(gameId).notifier)
      .setEnabledMany(changes, label: label, turnOffClashing: true);
  for (final c in changes) {
    answers[c.mod.id] = error == null
        ? (status: CommandStatus.applied, message: null, report: null)
        : (status: CommandStatus.failed, message: error.message, report: error);
  }
  if (error == null) {
    ref.read(gameBridgeProvider).modsChanged(gameId, [
      for (final c in changes)
        _describe(ref.read(gameProvider(gameId)), c.mod, c.enabled),
    ]);
  }
  return answers;
}

String _describe(GameDefinition game, LibraryMod mod, bool enabled) {
  final who = mod.characterId == null
      ? null
      : game.characterName(mod.characterId!);
  final state = enabled ? 'on' : 'off';
  return who == null ? '${mod.name} $state' : '$who: ${mod.name} $state';
}

/// Runs a whole-library change (profile, all off) for the phone, then
/// reloads like a mod switch.
Future<CommandResult> _bulk(
  Ref ref,
  String cmdId,
  String gameId,
  Future<({int changed, ErrorReport? error, String what})> Function(
    GameLibraryController lib,
  )
  run,
) async {
  final game = BuiltinGames.byId(gameId);
  if (game == null || ref.read(gameLibraryProvider(gameId)).modsRoot == null) {
    return CommandResult(
      cmdId: cmdId,
      status: CommandStatus.rejected,
      message: 'This game is not set up on the PC.',
    );
  }
  final r = await run(ref.read(gameLibraryProvider(gameId).notifier));
  if (r.error case final error?) {
    final missing = error.message == GameLibraryController.profileNotFound;
    return CommandResult(
      cmdId: cmdId,
      status: missing ? CommandStatus.rejected : CommandStatus.failed,
      message: error.message,
      detail: missing ? null : error.toJson(),
    );
  }
  if (r.changed > 0) {
    ref.read(gameBridgeProvider).modsChanged(gameId, [
      '${r.what} (${r.changed} mod${r.changed == 1 ? '' : 's'})',
    ]);
  }
  return CommandResult(cmdId: cmdId, status: CommandStatus.applied);
}

/// Moves a mod to the trash for the phone (one undoable op on the PC).
Future<CommandResult> _deleteMod(Ref ref, DeleteMod c) async {
  CommandResult reject(String m) =>
      CommandResult(cmdId: c.cmdId, status: CommandStatus.rejected, message: m);
  final game = BuiltinGames.byId(c.gameId);
  final lib = ref.read(gameLibraryProvider(c.gameId));
  if (game == null || lib.modsRoot == null) {
    return reject('This game is not set up on the PC.');
  }
  final mod = lib.mods.where((m) => m.id == c.modId).firstOrNull;
  if (mod == null) {
    // Gone already: what the phone wanted.
    return CommandResult(
      cmdId: c.cmdId,
      status: CommandStatus.applied,
      message: 'Already removed.',
    );
  }
  final error = await ref
      .read(gameLibraryProvider(c.gameId).notifier)
      .remove(mod);
  if (error != null) {
    return CommandResult(
      cmdId: c.cmdId,
      status: CommandStatus.failed,
      message: error.message,
      detail: error.toJson(),
    );
  }
  if (mod.active) {
    ref.read(gameBridgeProvider).modsChanged(c.gameId, [
      'Removed ${mod.name} (phone)',
    ]);
  }
  return CommandResult(cmdId: c.cmdId, status: CommandStatus.applied);
}

/// Sets a mod's character, adding a new one to the user's list first if
/// asked to.
Future<CommandResult> _setCharacter(Ref ref, SetCharacter c) async {
  CommandResult reject(String m) =>
      CommandResult(cmdId: c.cmdId, status: CommandStatus.rejected, message: m);
  if (BuiltinGames.byId(c.gameId) == null) {
    return reject('This game is not set up on the PC.');
  }
  final mod = ref
      .read(gameLibraryProvider(c.gameId))
      .mods
      .where((m) => m.id == c.modId)
      .firstOrNull;
  if (mod == null) {
    return reject('Mod not found on the PC (removed or renamed).');
  }
  final lib = ref.read(gameLibraryProvider(c.gameId).notifier);
  final game = ref.read(gameProvider(c.gameId));
  var character = c.character;
  if (c.newCharacter?.trim() case final name?) {
    if (game.characterNamed(name) case final known?) {
      character = known.id;
    } else if (game.newCharacterProblem(name) case final problem?) {
      return reject('New character: $problem');
    } else {
      final added = await lib.addCharacter(GameCharacter.named(name));
      if (added.error case final error?) {
        return CommandResult(
          cmdId: c.cmdId,
          status: CommandStatus.failed,
          message: error.message,
          detail: error.toJson(),
        );
      }
      character = added.character!.id;
    }
  } else if (character != null &&
      character != unassignedOverride &&
      game.characterById(character) == null) {
    return reject('The PC does not know this character.');
  }
  await lib.setCharacter(mod, character);
  return CommandResult(cmdId: c.cmdId, status: CommandStatus.applied);
}

/// The user keeps these mods as they are (see [KeepMods]).
Future<CommandResult> _keepMods(
  Ref ref,
  String cmdId,
  String gameId,
  bool duplicates,
  List<String> modIds,
) async {
  final known = BuiltinGames.byId(gameId) == null
      ? const <String>{}
      : {for (final m in ref.read(gameLibraryProvider(gameId)).mods) m.id};
  if (!known.containsAll(modIds) ||
      (duplicates ? modIds.length < 2 : modIds.length != 2)) {
    return CommandResult(
      cmdId: cmdId,
      status: CommandStatus.rejected,
      message: 'The PC does not know these mods.',
    );
  }
  final lib = ref.read(gameLibraryProvider(gameId).notifier);
  if (duplicates) {
    await lib.keepDuplicates(modIds);
  } else {
    await lib.allowConflict(modIds[0], modIds[1]);
  }
  return CommandResult(cmdId: cmdId, status: CommandStatus.applied);
}

/// Throws away a download that waits to be installed, sent from the phone
/// or queued here.
Future<void> discardInstall(
  String gameId,
  String id, {
  required RemoteInstallsController phone,
  required DownloadQueue own,
}) async {
  if (phone.forGame(gameId).any((j) => j.id == id)) {
    await phone.dismiss(id);
  } else {
    await own.cancel(id);
  }
}

CommandResult _keyResult(String cmdId, KeyResult r) => CommandResult(
  cmdId: cmdId,
  status: r.status,
  message: r.message,
  detail: r.report?.toJson(),
);

Future<CommandResult> _reload(Ref ref, String cmdId, String gameId) async {
  final bridge = ref.read(gameBridgeProvider);
  final outcome = await bridge.reload(gameId);
  final key = await bridge.reloadKey(gameId);
  final why = GameBridge.explain(outcome, key.label);
  return CommandResult(
    cmdId: cmdId,
    status: switch (outcome) {
      KeyPressOutcome.sent => CommandStatus.applied,
      KeyPressOutcome.notRunning ||
      KeyPressOutcome.notForeground => CommandStatus.rejected,
      KeyPressOutcome.elevated ||
      KeyPressOutcome.failed => CommandStatus.failed,
    },
    message: why,
  );
}
