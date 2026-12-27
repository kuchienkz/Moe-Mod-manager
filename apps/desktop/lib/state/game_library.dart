import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:path/path.dart' as p;

import 'errors.dart';
import 'master_folders.dart';
import 'settings.dart';

/// The journaled file-operation service, shared by all games.
final modOpsProvider = FutureProvider<ModOps>((ref) async {
  final dir = await ref.watch(appDataDirProvider.future);
  // Recovery of interrupted ops needs the Mods folders, so load them first.
  await ref.read(settingsProvider.future);
  return ModOps.open(
    File(p.join(dir.path, 'journal.jsonl')),
    rootOf: (gameId) => ref.read(settingsProvider).value?.modsRoots[gameId],
  );
});

final class GameLibraryState {
  const GameLibraryState({
    this.modsRoot,
    this.scanning = false,
    this.scannedAt,
    this.mods = const [],
    this.issues = const [],
    this.ignoredFolders = const [],
    this.error,
    this.undoOp,
    this.conflicts = const [],
    this.duplicates = const [],
    this.profiles = const [],
    this.ownCharacters = const [],
  });

  final String? modsRoot;
  final bool scanning;
  final DateTime? scannedAt;
  final List<LibraryMod> mods;
  final List<ScanIssue> issues;
  final List<String> ignoredFolders;

  /// Scan or watch failure (folder gone, no access).
  final ErrorReport? error;

  /// The op Undo would reverse, if any.
  final OpRecord? undoOp;

  String? get undoLabel => undoOp?.label;

  /// Active mods replacing the same thing.
  final List<ModConflict> conflicts;

  /// Copies and versions of the same mod.
  final List<DuplicateGroup> duplicates;

  /// Saved profiles (the automatic one included).
  final List<Profile> profiles;

  /// Characters the user added to this game.
  final List<GameCharacter> ownCharacters;

  int get activeCount => mods.where((m) => m.active).length;

  /// Mod id to the ids it clashes with.
  Map<String, List<String>> get conflictsByMod {
    final map = <String, List<String>>{};
    for (final c in conflicts) {
      (map[c.a] ??= []).add(c.b);
      (map[c.b] ??= []).add(c.a);
    }
    return map;
  }

  GameLibraryState copyWith({
    bool? scanning,
    DateTime? scannedAt,
    List<LibraryMod>? mods,
    List<ScanIssue>? issues,
    List<String>? ignoredFolders,
    ErrorReport? Function()? error,
    OpRecord? Function()? undoOp,
    List<ModConflict>? conflicts,
    List<DuplicateGroup>? duplicates,
    List<Profile>? profiles,
    List<GameCharacter>? ownCharacters,
  }) => GameLibraryState(
    modsRoot: modsRoot,
    scanning: scanning ?? this.scanning,
    scannedAt: scannedAt ?? this.scannedAt,
    mods: mods ?? this.mods,
    issues: issues ?? this.issues,
    ignoredFolders: ignoredFolders ?? this.ignoredFolders,
    error: error != null ? error() : this.error,
    undoOp: undoOp != null ? undoOp() : this.undoOp,
    conflicts: conflicts ?? this.conflicts,
    duplicates: duplicates ?? this.duplicates,
    profiles: profiles ?? this.profiles,
    ownCharacters: ownCharacters ?? this.ownCharacters,
  );
}

/// A game with the characters the user added.
final gameProvider = Provider.family<GameDefinition, String>(
  (ref, gameId) => BuiltinGames.byId(gameId)!.withCharacters(
    ref.watch(gameLibraryProvider(gameId).select((s) => s.ownCharacters)),
  ),
);

final gameLibraryProvider =
    NotifierProvider.family<GameLibraryController, GameLibraryState, String>(
      GameLibraryController.new,
    );

/// One game's library: scans its Mods folder, watches it, and changes mods
/// through [ModOps].
class GameLibraryController extends Notifier<GameLibraryState> {
  GameLibraryController(this.gameId);

  static const profileNotFound = 'Profile not found.';

  final String gameId;
  static const _scanner = ModScanner();

  /// Characters the user added, read from [_ownCharactersFile] on each scan
  /// (so edits made by hand are seen).
  List<GameCharacter> _ownCharacters = const [];

  /// Text of that file as last scanned or saved by the app (null: no
  /// file). A change that leaves it the same is not the user's.
  String? _ownCharactersText;

  /// The game with the user's own characters.
  GameDefinition get game =>
      BuiltinGames.byId(gameId)!.withCharacters(_ownCharacters);

  /// The user's choices for this game, loaded on first scan.
  LibraryUserData? _userData;

  final _installed = StreamController<List<LibraryMod>>.broadcast();

  /// Mods each install put in, after the rescan that shows them (for
  /// building their pictures).
  Stream<List<LibraryMod>> get installed => _installed.stream;

  /// Library revision, bumped for every mod that changes. In memory for
  /// now; persisted with the sync work (M4).
  int _rev = 0;
  bool _scanning = false;
  int _scanGen = 0;
  bool _rescanQueued = false;

  /// Scans in a row thrown away because a change ran during them.
  int _outdatedScans = 0;

  @override
  GameLibraryState build() {
    final root = ref.watch(
      settingsProvider.select((s) => s.value?.modsRoots[gameId]),
    );
    if (root == null) return const GameLibraryState();

    final watcher = ModsWatcher(root);
    final sub = watcher.changes.listen(
      (_) => rescan(),
      onError: (Object e, StackTrace s) {
        if (ref.mounted) {
          state = state.copyWith(
            error: () => reportOf(
              e,
              s,
              where: 'Watch Mods folder',
              message: 'Stopped watching the Mods folder: ${briefError(e)}',
              data: _facts(),
            ),
          );
        }
      },
    );
    ref.onDispose(() {
      sub.cancel();
      watcher.close();
    });

    unawaited(_watchOwnCharacters());
    Future.microtask(() async {
      // Leftovers from installs of an earlier run; before any new install.
      await (await _installer(root)).cleanWork();
      await rescan();
    });
    return GameLibraryState(modsRoot: root, scanning: true);
  }

  Future<void> rescan() async {
    final root = state.modsRoot;
    if (root == null) return;
    if (_scanning) {
      _rescanQueued = true; // Run once more after the current scan.
      return;
    }
    _scanning = true;
    state = state.copyWith(scanning: true);
    try {
      final ops = await ref.read(modOpsProvider.future);
      await ops.idle;
      final changes = ops.changeCount;
      final result = await _scanner.scan(gameId: gameId, modsRoot: root);
      final userData = _userData ??= await LibraryUserData.load(
        await _userDataFile(),
      );
      ScanIssue? badList;
      try {
        final text = await _ownCharactersFileText();
        _ownCharactersText = text;
        _ownCharacters = _parseOwnCharacters(text);
      } on FormatException catch (e) {
        badList = ScanIssue((await _ownCharactersFile()).path, e.message);
      } on FileSystemException catch (e) {
        badList = ScanIssue((await _ownCharactersFile()).path, e.message);
      }
      if (!ref.mounted) return;
      if (ops.changeCount != changes && _outdatedScans < 5) {
        // Folders were renamed meanwhile: what was read shows neither the
        // old nor the new state. Not forever, or a busy phone could keep
        // the library from ever showing.
        _outdatedScans++;
        _rescanQueued = true;
        return;
      }
      _outdatedScans = 0;
      final mods = _withRevs(
        ModClassifier(game)
            .classify(result.mods, overrides: userData.characters),
      );
      state = state.copyWith(
        scanning: false,
        scannedAt: DateTime.now(),
        mods: mods,
        conflicts: findConflicts(mods, allowed: userData.allowedConflicts),
        issues: [?badList, ...result.issues],
        ignoredFolders: result.ignoredFolders,
        error: () => null,
        undoOp: () => ops.undoable(gameId: gameId),
        profiles: userData.profiles,
        ownCharacters: _ownCharacters,
      );
      unawaited(_refreshDuplicates(mods, ++_scanGen));
    } catch (e, s) {
      if (!ref.mounted) return;
      state = state.copyWith(
        scanning: false,
        scannedAt: DateTime.now(),
        error: () => reportOf(
          e,
          s,
          where: 'Scan Mods folder',
          message: 'Could not scan the Mods folder: ${briefError(e)}',
          data: _facts(),
        ),
      );
    } finally {
      _scanning = false;
      if (_rescanQueued && ref.mounted) {
        _rescanQueued = false;
        await rescan();
      }
    }
  }

  /// Turns [mod] on or off; turning it on also turns off the mods it
  /// clashes with, if the setting says so. Returns an error report, or
  /// null on success.
  Future<ErrorReport?> setEnabled(LibraryMod mod, bool enabled) =>
      setEnabledMany([(mod: mod, enabled: enabled)], turnOffClashing: true);

  /// Sets each mod's state in one undoable op. With [turnOffClashing] and
  /// the setting "Turn off conflicting mods" on, mods that would clash with
  /// the ones turned on are turned off in the same op.
  Future<ErrorReport?> setEnabledMany(
    List<({LibraryMod mod, bool enabled})> changes, {
    String? label,
    bool turnOffClashing = false,
  }) {
    var all = changes;
    final auto =
        ref.read(settingsProvider).value?.autoDisableConflicts ??
        const AppSettings().autoDisableConflicts;
    if (turnOffClashing && auto) {
      final clashing = clashingWith(state.mods, {
        for (final c in changes) c.mod.id: c.enabled,
      }, allowed: (_userData ?? const LibraryUserData()).allowedConflicts);
      if (clashing.isNotEmpty) {
        all = [...changes, for (final m in clashing) (mod: m, enabled: false)];
        final on = [
          for (final c in changes)
            if (c.enabled && !c.mod.enabled) c.mod.name,
        ];
        label ??= on.length == 1
            ? 'Enable ${on.single}, disable ${clashing.length} clashing'
            : 'Change ${all.length} mods';
      }
    }
    return _runOp(
      label ?? 'Turn mods on/off',
      (ops) => ops.setEnabled(gameId: gameId, changes: all, label: label),
      data: {
        'changes': [
          for (final c in all)
            {
              'mod': c.mod.name,
              'path': c.mod.relativePath,
              'enabled': c.enabled,
            },
        ],
      },
    );
  }

  Future<ErrorReport?> undo() =>
      _runOp('Undo', (ops) => ops.undo(gameId: gameId));

  /// Facts about this library for error reports.
  Map<String, Object?> _facts([Map<String, Object?>? more]) => {
    'game': gameId,
    'modsRoot': state.modsRoot,
    ...?more,
  };

  Future<ErrorReport?> _runOp(
    String what,
    Future<OpRecord?> Function(ModOps ops) action, {
    Map<String, Object?>? data,
  }) async {
    try {
      final ops = await ref.read(modOpsProvider.future);
      final op = await action(ops);
      if (!ref.mounted) return null;
      if (op != null) _applyRenames(op.renames);
      state = state.copyWith(undoOp: () => ops.undoable(gameId: gameId));
      // The watcher rescans shortly; this patch makes the switch feel instant.
      return null;
    } catch (e, s) {
      return reportOf(e, s, where: what, data: _facts(data));
    }
  }

  Future<Installer> _installer(String root) async => Installer(
    modsRoot: root,
    game: game,
    ops: await ref.read(modOpsProvider.future),
  );

  /// Unpacks [source] (archive or folder) and looks inside. Throws
  /// [InstallException].
  Future<InstallPlan> prepareInstall(String source, {SourceLink? from}) async {
    final root = state.modsRoot;
    if (root == null) throw const InstallException('No Mods folder set.');
    final installer = await _installer(root);
    final data = _userData ?? const LibraryUserData();
    return installer.prepare(
      source,
      library: state.mods,
      allowedConflicts: data.allowedConflicts,
      from: from,
      homes: {
        for (final c in _ownCharacters)
          c.id: MasterFolders.characterFolder(c.name),
        ...ref.read(masterFoldersProvider(gameId)).homes,
      },
    );
  }

  /// Moves a prepared install into the Mods folder. Returns an error
  /// report, or null. [newCharacter] is added to the user's characters
  /// (unless it is known by now) and given the installed mods. So is a
  /// known character whose folder the user picked over the suggested one.
  Future<ErrorReport?> commitInstall(
    InstallPlan plan,
    InstallChoice choice, {
    GameCharacter? newCharacter,
  }) async {
    final root = state.modsRoot;
    if (root == null) return ErrorReport('No Mods folder set.');
    var character = newCharacter;
    try {
      final installer = await _installer(root);
      if (newCharacter == null) {
        await installer.commit(plan, choice);
      } else {
        final added = await _addOwnCharacter(newCharacter);
        character = added.character;
        try {
          await installer.commit(plan, choice);
        } catch (_) {
          if (added.before case final before?) {
            await _saveOwnCharacters(before);
            unawaited(rescan());
          }
          rethrow;
        }
      }
    } catch (e, s) {
      return reportOf(
        e,
        s,
        where: 'Install',
        data: _facts({'source': plan.source, 'name': choice.name}),
      );
    }
    if (!ref.mounted) return null;
    final ops = await ref.read(modOpsProvider.future);
    state = state.copyWith(undoOp: () => ops.undoable(gameId: gameId));
    await rescan();
    if (character == null && choice.parent != plan.suggestedParent) {
      final picked = CharacterMatcher(game.characters)
          .folderCharacter(choice.parent);
      // If the files say the same, sorting gets there by itself.
      if (picked != null && picked != plan.characterId) {
        character = game.characterById(picked);
      }
    }
    if (character != null && ref.mounted) {
      // The user said who it is for, whatever the files look like.
      for (final m in installedBy(state.mods, choice)) {
        await setCharacter(m, character.id);
      }
    }
    if (ref.mounted) _installed.add(installedBy(state.mods, choice));
    return null;
  }

  /// Renames or moves whole folders (not single mods) as one undoable op,
  /// then rescans. Returns an error report, or null.
  Future<ErrorReport?> moveFolders(String label, List<Rename> renames) async {
    if (state.modsRoot == null) return ErrorReport('No Mods folder set.');
    final error = await _runOp(
      label,
      (ops) => ops.apply(gameId: gameId, label: label, renames: renames),
      data: {
        'renames': [for (final r in renames) r.toJson()],
      },
    );
    await rescan();
    return error;
  }

  /// Moves [mod] to the trash (undoable). Returns an error report, or
  /// null.
  Future<ErrorReport?> remove(LibraryMod mod) async {
    final root = state.modsRoot;
    if (root == null) return ErrorReport('No Mods folder set.');
    final installer = await _installer(root);
    final error = await _runOp(
      'Remove ${mod.name}',
      (_) => installer.remove(mod),
      data: {'path': mod.relativePath},
    );
    if (error == null) await rescan();
    return error;
  }

  /// Links [mod] to a mod source page (or unlinks it with null). Writes the
  /// sidecar. Returns an error report, or null.
  Future<ErrorReport?> setSourceLink(LibraryMod mod, SourceLink? link) async {
    try {
      await writeSourceLink(mod.absolutePath, link);
    } catch (e, s) {
      return reportOf(
        e,
        s,
        where: 'Link mod page',
        message: 'Could not save the link: ${briefError(e)}',
        data: _facts({'path': mod.relativePath, 'link': link?.toJson()}),
      );
    }
    await rescan();
    return null;
  }

  /// Duplicates need file reads for look-alikes, so they follow the scan.
  Future<void> _refreshDuplicates(List<LibraryMod> mods, int gen) async {
    final groups = await findDuplicates(mods);
    // A newer scan may have finished meanwhile; its result wins.
    if (!ref.mounted || gen != _scanGen) return;
    _allDuplicates = groups;
    _showDuplicates();
  }

  /// Every group found, also those the user keeps.
  List<DuplicateGroup> _allDuplicates = const [];

  void _showDuplicates() {
    final kept = _userData?.keptDuplicates ?? const <String>{};
    state = state.copyWith(
      duplicates: [
        for (final g in _allDuplicates)
          if (!kept.contains(g.key)) g,
      ],
    );
  }

  /// Stops listing these copies as duplicates: the user keeps them all.
  Future<void> keepDuplicates(List<String> modIds) async {
    await _saveUserData(
      (_userData ?? const LibraryUserData()).withKeptDuplicates(
        duplicatesKey(modIds),
      ),
    );
    if (ref.mounted) _showDuplicates();
  }

  Future<void> discardInstall(InstallPlan plan) async {
    final root = state.modsRoot;
    if (root == null) return;
    await (await _installer(root)).discard(plan);
  }

  /// Adds [character] to the user's characters and sorts the mods again.
  /// Gives back the one to use: if the list has one by that name by now,
  /// that one. Else an error report.
  Future<({GameCharacter? character, ErrorReport? error})> addCharacter(
    GameCharacter character,
  ) async {
    try {
      final added = await _addOwnCharacter(character);
      if (ref.mounted) _sortAgain();
      return (character: added.character, error: null);
    } catch (e, s) {
      return (
        character: null,
        error: reportOf(
          e,
          s,
          where: 'New character',
          message: 'Could not add the character: ${briefError(e)}',
          data: _facts({'name': character.name}),
        ),
      );
    }
  }

  /// Sets a mod's character: a character id, [unassignedOverride] for
  /// none, or null to go back to automatic.
  Future<void> setCharacter(LibraryMod mod, String? character) async {
    final data = (_userData ?? const LibraryUserData()).withCharacter(
      mod.id,
      character,
    );
    await _saveUserData(data);
    if (ref.mounted) _sortAgain();
  }

  /// Gives the mods their characters again, without reading the folder.
  void _sortAgain() {
    final data = _userData ?? const LibraryUserData();
    final mods = _withRevs(
      ModClassifier(game).classify(state.mods, overrides: data.characters),
    );
    state = state.copyWith(
      mods: mods,
      conflicts: findConflicts(mods, allowed: data.allowedConflicts),
      ownCharacters: _ownCharacters,
    );
  }

  /// The user chose [mod]'s character, or that it has none.
  bool hasPickedCharacter(LibraryMod mod) =>
      _userData?.characters.containsKey(mod.id) ?? false;

  /// The character [mod] gets when the user has not picked one.
  String? detectedCharacter(LibraryMod mod) {
    if (!hasPickedCharacter(mod)) return mod.characterId;
    final picked = _userData!.characters;
    return ModClassifier(game)
        .classify(state.mods, overrides: {...picked}..remove(mod.id))
        .where((m) => m.id == mod.id)
        .firstOrNull
        ?.characterId;
  }

  /// Stops reporting that [a] and [b] conflict: the user wants both on.
  Future<void> allowConflict(String a, String b) async {
    final data = (_userData ?? const LibraryUserData()).withAllowed(
      conflictPairKey(a, b),
    );
    await _saveUserData(data);
    if (!ref.mounted) return;
    _refreshConflicts();
  }

  /// Copies [imagePath] into the mod folder as its preview, replacing any
  /// existing preview file. Returns an error report, or null.
  Future<ErrorReport?> setPreview(LibraryMod mod, String imagePath) async {
    final ext = p.extension(imagePath).toLowerCase();
    if (!const {'.png', '.jpg', '.jpeg', '.webp', '.gif'}.contains(ext)) {
      return ErrorReport('Use a PNG, JPG, WEBP or GIF image.');
    }
    try {
      await for (final e in Directory(mod.absolutePath).list()) {
        if (e is File &&
            RegExp(
              r'^preview\.(png|jpe?g|webp|gif)$',
              caseSensitive: false,
            ).hasMatch(p.basename(e.path))) {
          await e.delete();
        }
      }
      await File(imagePath).copy(p.join(mod.absolutePath, 'preview$ext'));
    } catch (e, s) {
      return reportOf(
        e,
        s,
        where: 'Set preview',
        message: 'Could not set preview: ${briefError(e)}',
        data: _facts({'path': mod.relativePath, 'image': imagePath}),
      );
    }
    // The same path may now hold a new picture: drop decoded copies.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await rescan();
    return null;
  }

  /// Downloads the picture at [url] and sets it as the preview of each of
  /// [mods] (see [setPreview]). Returns an error report, or null.
  Future<ErrorReport?> setPreviewFromUrl(List<LibraryMod> mods, Uri url) async {
    if (mods.isEmpty) return null;
    final ext = switch (p.url.extension(url.path).toLowerCase()) {
      final e
          when const {'.png', '.jpg', '.jpeg', '.webp', '.gif'}.contains(e) =>
        e,
      _ => '.jpg',
    };
    final dir = await Directory(
      p.join((await ref.read(appDataDirProvider.future)).path, 'covers'),
    ).create(recursive: true);
    final file = File(
      p.join(dir.path, '${DateTime.now().microsecondsSinceEpoch}$ext'),
    );
    final client = HttpClient()
      ..userAgent = 'MoeModManager/0.1 (desktop)'
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(url);
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        await res.drain<void>();
        throw HttpException('HTTP ${res.statusCode}', uri: url);
      }
      await res.timeout(const Duration(seconds: 60)).pipe(file.openWrite());
    } catch (e, s) {
      return reportOf(
        e,
        s,
        where: 'Download cover picture',
        message:
            'Installed, but the cover picture could not be downloaded: '
            '${briefError(e)}',
        data: _facts({'url': url.toString()}),
      );
    } finally {
      client.close(force: true);
    }
    try {
      for (final m in mods) {
        final error = await setPreview(m, file.path);
        if (error != null) return error;
      }
      return null;
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  /// The user's own characters, in the format of the shipped lists.
  Future<File> _ownCharactersFile() async {
    final dir = await ref.read(appDataDirProvider.future);
    return File(p.join(dir.path, 'characters-$gameId.json'));
  }

  /// The file's text, or null if there is none.
  Future<String?> _ownCharactersFileText() async {
    final file = await _ownCharactersFile();
    return await file.exists() ? await file.readAsString() : null;
  }

  /// Throws [FormatException] if the file is broken.
  List<GameCharacter> _parseOwnCharacters(String? text) =>
      text == null ? const [] : CharacterList.parse(text, gameId: gameId);

  /// Rescans when the user edits the file, not when the app saves it.
  Future<void> _watchOwnCharacters() async {
    var disposed = false;
    StreamSubscription<void>? sub;
    ref.onDispose(() {
      disposed = true;
      sub?.cancel();
    });
    final file = await _ownCharactersFile();
    if (disposed) return;
    sub = watchFile(file).listen(
      (_) async {
        try {
          if (await _ownCharactersFileText() == _ownCharactersText) return;
        } on FileSystemException {
          // Cannot be read: the scan reports it.
        }
        if (!disposed) await rescan();
      },
      // Still read on every scan.
      onError: (Object e) => debugPrint('Watch ${file.path}: $e'),
    );
  }

  /// Adds [character] to the user's characters, unless the game has it by
  /// now; gives back the one to use. `before` is the list without it, or
  /// null if nothing was added. Throws if the file is broken.
  Future<({GameCharacter character, List<GameCharacter>? before})>
  _addOwnCharacter(GameCharacter character) async {
    // Read again: a broken file must not be overwritten.
    final before = _parseOwnCharacters(await _ownCharactersFileText());
    final now = BuiltinGames.byId(gameId)!.withCharacters(before);
    final known =
        now.characterNamed(character.name) ?? now.characterById(character.id);
    if (known != null) {
      // Maybe from an edit that no scan has read yet.
      _ownCharacters = before;
      return (character: known, before: null);
    }
    await _saveOwnCharacters([...before, character]);
    return (character: character, before: before);
  }

  Future<void> _saveOwnCharacters(List<GameCharacter> characters) async {
    final file = await _ownCharactersFile();
    final tmp = File('${file.path}.tmp');
    final text = CharacterList.encode(characters, gameId: gameId);
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(file.path);
    _ownCharactersText = text;
    _ownCharacters = characters;
  }

  Future<File> _userDataFile() async {
    final dir = await ref.read(appDataDirProvider.future);
    return File(p.join(dir.path, 'library-$gameId.json'));
  }

  Future<void> _saveUserData(LibraryUserData data) async {
    _userData = data;
    await data.save(await _userDataFile());
    if (ref.mounted) state = state.copyWith(profiles: data.profiles);
  }

  // --- Profiles ---------------------------------------------------------

  /// Saves the current mod states as a new profile.
  Future<Profile> saveProfile(String name) async {
    final profile = Profile.capture(state.mods, name: name.trim());
    await _saveUserData(
      (_userData ?? const LibraryUserData()).withProfile(profile),
    );
    return profile;
  }

  /// Saves the current states into an existing profile.
  Future<void> updateProfile(String id) async {
    final data = _userData ?? const LibraryUserData();
    final old = data.profile(id);
    if (old == null) return;
    await _saveUserData(
      data.withProfile(
        Profile.capture(state.mods, name: old.name, id: id, auto: old.auto),
      ),
    );
  }

  Future<void> renameProfile(String id, String name) async {
    final data = _userData ?? const LibraryUserData();
    final old = data.profile(id);
    if (old == null) return;
    await _saveUserData(data.withProfile(old.renamed(name.trim())));
  }

  Future<void> deleteProfile(String id) async {
    await _saveUserData(
      (_userData ?? const LibraryUserData()).withoutProfile(id),
    );
  }

  /// Sets the mods of profile [id] in one undoable op. Returns the number
  /// of mods changed and an error report (null on success).
  Future<({int changed, ErrorReport? error})> applyProfile(String id) async {
    final profile = (_userData ?? const LibraryUserData()).profile(id);
    if (profile == null) {
      return (changed: 0, error: ErrorReport(profileNotFound));
    }
    final changes = profile.changesFor(state.mods);
    if (changes.isEmpty) return (changed: 0, error: null);
    final error = await setEnabledMany(
      changes,
      label: 'Apply profile ${profile.name}',
    );
    return (changed: error == null ? changes.length : 0, error: error);
  }

  /// Saves the current states as the automatic profile, then turns every
  /// mod off in one undoable op. Returns the number turned off and an
  /// error report (null on success).
  Future<({int changed, ErrorReport? error})> turnAllOff() async {
    final on = [
      for (final m in state.mods)
        if (m.enabled) m,
    ];
    if (on.isEmpty) return (changed: 0, error: null);
    await _saveUserData(
      (_userData ?? const LibraryUserData()).withProfile(
        Profile.capture(
          state.mods,
          name: 'Before "Turn all off"',
          id: Profile.autoId,
          auto: true,
        ),
      ),
    );
    final error = await setEnabledMany([
      for (final m in on) (mod: m, enabled: false),
    ], label: 'Turn all off');
    return (changed: error == null ? on.length : 0, error: error);
  }

  void _refreshConflicts() {
    state = state.copyWith(
      conflicts: findConflicts(
        state.mods,
        allowed: (_userData ?? const LibraryUserData()).allowedConflicts,
      ),
    );
  }

  /// Updates paths of renamed mods in place, without a full rescan.
  void _applyRenames(List<Rename> renames) {
    final root = state.modsRoot!;
    final byPath = {for (final r in renames) r.from: r.to};
    state = state.copyWith(
      mods: [
        for (final m in state.mods)
          if (byPath[m.relativePath] case final to?)
            _renamed(m, root, to)
          else
            m,
      ],
    );
    _refreshConflicts();
  }

  LibraryMod _renamed(LibraryMod m, String root, String to) {
    final abs = p.joinAll([root, ...to.split('/')]);
    final preview = m.previewPath;
    return m.copyWith(
      folderName: p.posix.basename(to),
      relativePath: to,
      absolutePath: abs,
      previewPath: preview == null
          ? null
          : p.join(abs, p.relative(preview, from: m.absolutePath)),
      rev: ++_rev,
    );
  }

  List<LibraryMod> _withRevs(List<LibraryMod> fresh) {
    final old = {for (final m in state.mods) m.id: m};
    return [
      for (final m in fresh)
        if (old[m.id] case final o? when o.sameContentAs(m))
          m.copyWith(rev: o.rev)
        else
          m.copyWith(rev: ++_rev),
    ];
  }
}
