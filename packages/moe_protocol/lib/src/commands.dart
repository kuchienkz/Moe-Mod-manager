/// An action the mobile remote asks the desktop to perform.
///
/// Commands state an outcome ("mod X enabled"), never a flip ("toggle X"),
/// so replaying one is harmless and a deferred queue can drop older commands
/// for the same target. The desktop also remembers recent [cmdId]s and
/// answers a repeat with `duplicate`.
sealed class Command {
  const Command({required this.cmdId, required this.createdAt, this.baseRev});

  /// Unique id (UUID), assigned on the phone.
  final String cmdId;

  final DateTime createdAt;

  /// Desktop revision the phone saw when the user made this choice. If the
  /// target changed on the desktop after this revision, the desktop answers
  /// `conflict` instead of applying (unless [force] is set).
  final int? baseRev;

  /// Can this wait in the phone's outbox until the desktop is reachable?
  /// Real-time actions (key presses) make no sense later.
  bool get deferrable;

  /// Apply even if the target changed since [baseRev].
  bool get force => false;

  /// Commands with the same non-null key replace each other in the outbox.
  String? get coalesceKey;

  String get kind;

  Map<String, Object?> argsToJson();

  Map<String, Object?> toJson() => {
    'cmdId': cmdId,
    'kind': kind,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'baseRev': baseRev,
    'args': argsToJson(),
  };

  static Command fromJson(Map<String, Object?> json) {
    final cmdId = json['cmdId']! as String;
    final createdAt = DateTime.parse(json['createdAt']! as String);
    final baseRev = json['baseRev'] as int?;
    final args = json['args']! as Map<String, Object?>;

    return switch (json['kind']) {
      SetModEnabled.kindId => SetModEnabled(
        cmdId: cmdId,
        createdAt: createdAt,
        baseRev: baseRev,
        gameId: args['gameId']! as String,
        modId: args['modId']! as String,
        enabled: args['enabled']! as bool,
        force: (args['force'] as bool?) ?? false,
      ),
      ReloadMods.kindId => ReloadMods(
        cmdId: cmdId,
        createdAt: createdAt,
        baseRev: baseRev,
        gameId: args['gameId']! as String,
      ),
      PressModKey.kindId => PressModKey(
        cmdId: cmdId,
        createdAt: createdAt,
        baseRev: baseRev,
        gameId: args['gameId']! as String,
        modId: args['modId']! as String,
        section: args['section']! as String,
        reverse: (args['reverse'] as bool?) ?? false,
      ),
      SelectLook.kindId => SelectLook(
        cmdId: cmdId,
        createdAt: createdAt,
        baseRev: baseRev,
        gameId: args['gameId']! as String,
        modId: args['modId']! as String,
        section: args['section']! as String,
        index: args['index']! as int,
      ),
      SetMenuItem.kindId => SetMenuItem(
        cmdId: cmdId,
        createdAt: createdAt,
        baseRev: baseRev,
        gameId: args['gameId']! as String,
        modId: args['modId']! as String,
        item: args['item']! as String,
        value: (args['value'] as num?)?.toDouble(),
      ),
      ApplyProfile.kindId => ApplyProfile(
        cmdId: cmdId,
        createdAt: createdAt,
        baseRev: baseRev,
        gameId: args['gameId']! as String,
        profileId: args['profileId']! as String,
      ),
      TurnAllOff.kindId => TurnAllOff(
        cmdId: cmdId,
        createdAt: createdAt,
        baseRev: baseRev,
        gameId: args['gameId']! as String,
      ),
      InstallFromSource.kindId => InstallFromSource(
        cmdId: cmdId,
        createdAt: createdAt,
        baseRev: baseRev,
        gameId: args['gameId']! as String,
        sourceId: args['sourceId']! as String,
        itemId: args['itemId']! as String,
        fileId: args['fileId'] as String?,
        title: args['title'] as String?,
        folder: args['folder'] as String?,
        newCharacter: args['newCharacter'] as String?,
        queued: (args['queued'] as bool?) ?? false,
      ),
      DeleteMod.kindId => DeleteMod(
        cmdId: cmdId,
        createdAt: createdAt,
        baseRev: baseRev,
        gameId: args['gameId']! as String,
        modId: args['modId']! as String,
      ),
      SetCharacter.kindId => SetCharacter(
        cmdId: cmdId,
        createdAt: createdAt,
        baseRev: baseRev,
        gameId: args['gameId']! as String,
        modId: args['modId']! as String,
        character: args['character'] as String?,
        newCharacter: args['newCharacter'] as String?,
      ),
      RetryDownload.kindId => RetryDownload(
        cmdId: cmdId,
        createdAt: createdAt,
        baseRev: baseRev,
        gameId: args['gameId']! as String,
        downloadId: args['downloadId']! as String,
      ),
      ClearDownloads.kindId => ClearDownloads(
        cmdId: cmdId,
        createdAt: createdAt,
        baseRev: baseRev,
        gameId: args['gameId']! as String,
      ),
      KeepMods.kindId => KeepMods(
        cmdId: cmdId,
        createdAt: createdAt,
        baseRev: baseRev,
        gameId: args['gameId']! as String,
        duplicates: args['duplicates']! as bool,
        modIds: (args['modIds']! as List).cast<String>(),
      ),
      DiscardInstall.kindId => DiscardInstall(
        cmdId: cmdId,
        createdAt: createdAt,
        baseRev: baseRev,
        gameId: args['gameId']! as String,
        downloadId: args['downloadId']! as String,
      ),
      final kind => throw FormatException('Unknown command kind: $kind'),
    };
  }
}

/// Enable or disable one mod.
final class SetModEnabled extends Command {
  const SetModEnabled({
    required super.cmdId,
    required super.createdAt,
    super.baseRev,
    required this.gameId,
    required this.modId,
    required this.enabled,
    this.force = false,
  });

  static const kindId = 'mod.setEnabled';

  final String gameId;
  final String modId;
  final bool enabled;

  @override
  final bool force;

  @override
  String get kind => kindId;

  @override
  bool get deferrable => true;

  @override
  String get coalesceKey => '$kindId:$gameId:$modId';

  @override
  Map<String, Object?> argsToJson() => {
    'gameId': gameId,
    'modId': modId,
    'enabled': enabled,
    if (force) 'force': true,
  };
}

/// Ask 3DMigoto to reload mods (sends the reload key, F10 by default).
/// The desktop already does this after changes while the game runs; this is
/// the manual button.
final class ReloadMods extends Command {
  const ReloadMods({
    required super.cmdId,
    required super.createdAt,
    super.baseRev,
    required this.gameId,
  });

  static const kindId = 'game.reload';

  final String gameId;

  @override
  String get kind => kindId;

  @override
  bool get deferrable => false;

  @override
  String? get coalesceKey => null;

  @override
  Map<String, Object?> argsToJson() => {'gameId': gameId};
}

/// Press a mod's hotkey (from a `[Key*]` section) in the running game.
final class PressModKey extends Command {
  const PressModKey({
    required super.cmdId,
    required super.createdAt,
    super.baseRev,
    required this.gameId,
    required this.modId,
    required this.section,
    this.reverse = false,
  });

  static const kindId = 'game.pressModKey';

  final String gameId;
  final String modId;

  /// The `[Key*]` section name.
  final String section;

  /// Use the `back` key of a `cycle` binding.
  final bool reverse;

  @override
  String get kind => kindId;

  @override
  bool get deferrable => false;

  @override
  String? get coalesceKey => null;

  @override
  Map<String, Object?> argsToJson() => {
    'gameId': gameId,
    'modId': modId,
    'section': section,
    if (reverse) 'reverse': true,
  };
}

/// Puts a mod's `[Key*]` section on look [index] (position in its value
/// lists; -1 is "off" for a `toggle`): the PC presses the key as many
/// times as needed from the look it is on.
final class SelectLook extends Command {
  const SelectLook({
    required super.cmdId,
    required super.createdAt,
    super.baseRev,
    required this.gameId,
    required this.modId,
    required this.section,
    required this.index,
  });

  static const kindId = 'game.selectLook';

  final String gameId;
  final String modId;
  final String section;
  final int index;

  @override
  String get kind => kindId;

  @override
  bool get deferrable => false;

  @override
  String? get coalesceKey => null;

  @override
  Map<String, Object?> argsToJson() => {
    'gameId': gameId,
    'modId': modId,
    'section': section,
    'index': index,
  };
}

/// Puts one item of the menu a mod draws in the game ([ModSummary.menu]) on
/// [value]. An item that has no value ([MenuItemKind.action]) is used once.
final class SetMenuItem extends Command {
  const SetMenuItem({
    required super.cmdId,
    required super.createdAt,
    super.baseRev,
    required this.gameId,
    required this.modId,
    required this.item,
    this.value,
  });

  static const kindId = 'game.setMenuItem';

  final String gameId;
  final String modId;

  /// [MenuItem.id].
  final String item;
  final double? value;

  @override
  String get kind => kindId;

  @override
  bool get deferrable => false;

  @override
  String? get coalesceKey => null;

  @override
  Map<String, Object?> argsToJson() => {
    'gameId': gameId,
    'modId': modId,
    'item': item,
    'value': ?value,
  };
}

/// Sets the mods of a saved profile (one undoable op on the PC).
final class ApplyProfile extends Command {
  const ApplyProfile({
    required super.cmdId,
    required super.createdAt,
    super.baseRev,
    required this.gameId,
    required this.profileId,
  });

  static const kindId = 'profile.apply';

  final String gameId;
  final String profileId;

  @override
  String get kind => kindId;

  @override
  bool get deferrable => true;

  @override
  String get coalesceKey => 'game:$gameId';

  @override
  Map<String, Object?> argsToJson() => {
    'gameId': gameId,
    'profileId': profileId,
  };
}

/// Turns every mod of a game off. The PC first saves the current states
/// as an automatic profile, so they can be restored.
final class TurnAllOff extends Command {
  const TurnAllOff({
    required super.cmdId,
    required super.createdAt,
    super.baseRev,
    required this.gameId,
  });

  static const kindId = 'mods.allOff';

  final String gameId;

  @override
  String get kind => kindId;

  @override
  bool get deferrable => true;

  @override
  String get coalesceKey => 'game:$gameId';

  @override
  Map<String, Object?> argsToJson() => {'gameId': gameId};
}

/// Asks the PC to download a mod from a mod source and install it. The PC
/// answers at once; progress and the outcome show in [GameState.installs].
/// What the PC does (install at once, or wait for the user at the PC) is a
/// PC setting.
final class InstallFromSource extends Command {
  const InstallFromSource({
    required super.cmdId,
    required super.createdAt,
    super.baseRev,
    required this.gameId,
    required this.sourceId,
    required this.itemId,
    this.fileId,
    this.title,
    this.folder,
    this.newCharacter,
    this.queued = false,
  });

  static const kindId = 'mod.installFromSource';

  final String gameId;
  final String sourceId;
  final String itemId;

  /// The file to install; null means the newest.
  final String? fileId;

  /// The item's title, for display until the PC has looked it up.
  final String? title;

  /// Folder under Mods to put it in (`Characters/Ellen`, made if missing;
  /// '' for the top). Null lets the PC pick. An update of a mod from the
  /// same page stays where that mod is.
  final String? folder;

  /// Name of a character to add to the PC's list; the mod goes in its
  /// folder. [folder] is sent too, for a PC that does not know this.
  final String? newCharacter;

  /// Waited on the phone while the PC was offline: what the phone saw
  /// then may be old, so the PC checks what it has before downloading.
  final bool queued;

  /// The same install, marked [queued].
  InstallFromSource asQueued() => InstallFromSource(
    cmdId: cmdId,
    createdAt: createdAt,
    baseRev: baseRev,
    gameId: gameId,
    sourceId: sourceId,
    itemId: itemId,
    fileId: fileId,
    title: title,
    folder: folder,
    newCharacter: newCharacter,
    queued: true,
  );

  @override
  String get kind => kindId;

  @override
  bool get deferrable => true;

  @override
  String get coalesceKey => 'install:$gameId:$sourceId:$itemId';

  @override
  Map<String, Object?> argsToJson() => {
    'gameId': gameId,
    'sourceId': sourceId,
    'itemId': itemId,
    'fileId': ?fileId,
    'title': ?title,
    'folder': ?folder,
    'newCharacter': ?newCharacter,
    if (queued) 'queued': true,
  };
}

/// Removes a mod on the PC: its folder goes to the PC's trash, and Undo on
/// the PC brings it back. Live only: a delete should not wait in a queue.
final class DeleteMod extends Command {
  const DeleteMod({
    required super.cmdId,
    required super.createdAt,
    super.baseRev,
    required this.gameId,
    required this.modId,
  });

  static const kindId = 'mod.delete';

  final String gameId;
  final String modId;

  @override
  String get kind => kindId;

  @override
  bool get deferrable => false;

  @override
  String? get coalesceKey => null;

  @override
  Map<String, Object?> argsToJson() => {'gameId': gameId, 'modId': modId};
}

/// Sets which character a mod is for. Live only.
final class SetCharacter extends Command {
  const SetCharacter({
    required super.cmdId,
    required super.createdAt,
    super.baseRev,
    required this.gameId,
    required this.modId,
    this.character,
    this.newCharacter,
  });

  static const kindId = 'mod.setCharacter';

  final String gameId;
  final String modId;

  /// A character id, or [unassignedOverride] for none. Null: the PC works
  /// it out from the mod's folder and files.
  final String? character;

  /// Name of a character to add to the PC's list and use, in place of
  /// [character].
  final String? newCharacter;

  @override
  String get kind => kindId;

  @override
  bool get deferrable => false;

  @override
  String? get coalesceKey => null;

  @override
  Map<String, Object?> argsToJson() => {
    'gameId': gameId,
    'modId': modId,
    'character': ?character,
    'newCharacter': ?newCharacter,
  };
}

/// Starts a failed download ([GameState.downloads]) again, from the
/// phone or the PC's side. Live only.
final class RetryDownload extends Command {
  const RetryDownload({
    required super.cmdId,
    required super.createdAt,
    super.baseRev,
    required this.gameId,
    required this.downloadId,
  });

  static const kindId = 'downloads.retry';

  final String gameId;

  /// [DownloadInfo.id].
  final String downloadId;

  @override
  String get kind => kindId;

  @override
  bool get deferrable => false;

  @override
  String? get coalesceKey => null;

  @override
  Map<String, Object?> argsToJson() => {
    'gameId': gameId,
    'downloadId': downloadId,
  };
}

/// Removes the completed downloads of a game from the PC's list (the
/// history), for both apps. The queue and failed ones stay. Live only.
final class ClearDownloads extends Command {
  const ClearDownloads({
    required super.cmdId,
    required super.createdAt,
    super.baseRev,
    required this.gameId,
  });

  static const kindId = 'downloads.clear';

  final String gameId;

  @override
  String get kind => kindId;

  @override
  bool get deferrable => false;

  @override
  String? get coalesceKey => null;

  @override
  Map<String, Object?> argsToJson() => {'gameId': gameId};
}

/// The user is fine with these mods as they are: two that conflict, or
/// copies of each other ([duplicates]). The PC stops listing them under
/// "Needs attention". Live only.
final class KeepMods extends Command {
  const KeepMods({
    required super.cmdId,
    required super.createdAt,
    super.baseRev,
    required this.gameId,
    required this.duplicates,
    required this.modIds,
  });

  static const kindId = 'mods.keep';

  final String gameId;

  /// Copies or versions of one mod; false: a conflict (two mods).
  final bool duplicates;
  final List<String> modIds;

  @override
  String get kind => kindId;

  @override
  bool get deferrable => false;

  @override
  String? get coalesceKey => null;

  @override
  Map<String, Object?> argsToJson() => {
    'gameId': gameId,
    'duplicates': duplicates,
    'modIds': modIds,
  };
}

/// Throws away a download that waits to be installed. Live only.
final class DiscardInstall extends Command {
  const DiscardInstall({
    required super.cmdId,
    required super.createdAt,
    super.baseRev,
    required this.gameId,
    required this.downloadId,
  });

  static const kindId = 'installs.discard';

  final String gameId;

  /// [DownloadInfo.id].
  final String downloadId;

  @override
  String get kind => kindId;

  @override
  bool get deferrable => false;

  @override
  String? get coalesceKey => null;

  @override
  Map<String, Object?> argsToJson() => {
    'gameId': gameId,
    'downloadId': downloadId,
  };
}
