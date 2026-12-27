import 'dart:io';

import 'package:moe_core/moe_core.dart';
import 'package:path/path.dart' as p;

import '../conflicts.dart';
import '../duplicates.dart';
import '../ids.dart';
import '../library_mod.dart';
import '../mod_classifier.dart';
import '../mod_ops.dart';
import '../mod_scanner.dart';
import '../sidecar.dart';
import 'archive_tool.dart';
import 'install_safety.dart';

/// What [Installer.prepare] found in an archive or folder. The files sit
/// unpacked in the work folder until [Installer.commit] or
/// [Installer.discard].
final class InstallPlan {
  const InstallPlan({
    required this.id,
    required this.source,
    required this.suggestedName,
    required this.suggestedParent,
    required this.mods,
    required this.characterId,
    required this.replaces,
    this.replacesOtherVersion = false,
    this.replacesSameSource = false,
    this.copyOf = const [],
    required this.riskyFiles,
    required this.unusualRunLines,
    required this.clashesWith,
    required this.fileCount,
    required this.totalBytes,
  });

  final String id;

  /// The archive or folder the user gave.
  final String source;

  /// Folder name for the install, without a `DISABLED` prefix.
  final String suggestedName;

  /// Folder to install into, relative to the Mods folder (`''` = top).
  /// The existing mod's folder on an update, else the folder holding the
  /// character's mods, else the character's folder in the shared list
  /// (`homes` of [Installer.prepare]), else the top.
  final String suggestedParent;

  /// Mods inside the package. Paths are relative to the package's parent,
  /// so the first segment is [suggestedName]'s folder.
  final List<LibraryMod> mods;

  /// The character most of [mods] belong to, if any.
  final String? characterId;

  /// A library mod with the same name, or the same name apart from
  /// version marks ([replacesOtherVersion]): installing is an update.
  final LibraryMod? replaces;
  final bool replacesOtherVersion;

  /// [replaces] was installed from the same source item.
  final bool replacesSameSource;

  /// Library mods with the very same files: this is installed already.
  final List<LibraryMod> copyOf;

  /// Files that can run code, relative to the package folder. Left out
  /// unless the user asks for them.
  final List<String> riskyFiles;

  /// `file: line: text` for `run =` lines worth a look.
  final List<String> unusualRunLines;

  /// Names of active library mods that would clash with this one.
  final List<String> clashesWith;

  final int fileCount;
  final int totalBytes;
}

/// The user's answers in the install dialog.
final class InstallChoice {
  const InstallChoice({
    required this.name,
    required this.parent,
    this.replace = false,
    this.includeRisky = false,
    this.enabled = true,
    this.source,
  });

  final String name;
  final String parent;

  /// Move [InstallPlan.replaces] out (undoable) and put the new one in.
  final bool replace;
  final bool includeRisky;
  final bool enabled;

  /// Where the archive came from, recorded in the sidecar for update
  /// checks. Null keeps the replaced mod's link, if any.
  final SourceLink? source;
}

/// The mods of [mods] that an install with [choice] put in: the folder
/// `parent/name` and any mods inside it, on or off.
List<LibraryMod> installedBy(List<LibraryMod> mods, InstallChoice choice) {
  List<String> parts(String path) => [
    for (final s in path.replaceAll(r'\', '/').split('/'))
      if (s.isNotEmpty) ModFolderName.enabledName(s).toLowerCase(),
  ];
  final target = parts(
    choice.parent.isEmpty ? choice.name : '${choice.parent}/${choice.name}',
  );
  return [
    for (final m in mods)
      if (parts(m.relativePath) case final got
          when got.length >= target.length &&
              Iterable.generate(target.length)
                  .every((i) => got[i] == target[i]))
        m,
  ];
}

/// Installs mods from archives (zip, 7z, rar) or folders into one game's
/// Mods folder.
///
/// Work happens in [installWorkDirName] inside the Mods folder, so the
/// final move is a rename on the same drive, journaled by [ModOps] and
/// undoable. Replaced mods go to the work folder's `trash`, kept for
/// [trashDays] so Undo can bring them back.
final class Installer {
  Installer({
    required this.modsRoot,
    required this.game,
    required this.ops,
    this.sevenZip,
  });

  final String modsRoot;
  final GameDefinition game;
  final ModOps ops;

  /// Path to 7z.exe, if the user set one.
  final String? sevenZip;

  static const trashDays = 7;
  static const _scanner = ModScanner(writeSidecars: false);

  String get _work => p.join(modsRoot, installWorkDirName);
  String _stage(String id) => p.join(_work, 'stage', id);

  /// Unpacks [source] (an archive or a folder) into the work folder and
  /// looks at what is inside. [library] is the game's current, classified
  /// mods. [from] is where the archive was downloaded from: a library mod
  /// from the same item is the one it updates. Throws [InstallException].
  Future<InstallPlan> prepare(
    String source, {
    required List<LibraryMod> library,
    Set<String> allowedConflicts = const {},
    SourceLink? from,
    Map<String, String> homes = const {},
  }) async {
    final id = newUuid();
    final stage = Directory(_stage(id));
    final raw = Directory(p.join(stage.path, 'raw'));
    await raw.create(recursive: true);
    try {
      final String baseName;
      if (await FileSystemEntity.isDirectory(source)) {
        baseName = p.basename(source);
        await _copyFolder(Directory(source), raw);
      } else if (await File(source).exists()) {
        baseName = p.basenameWithoutExtension(source);
        await _unpack(source, raw.path);
      } else {
        throw InstallException('Not found: $source');
      }

      // Never keep links: they could point anywhere.
      await for (final e in raw.list(recursive: true, followLinks: false)) {
        if (e is Link) await e.delete();
      }

      // Drop wrapper folders: descend while a level holds exactly one
      // folder and nothing else.
      var top = raw;
      String? topName;
      while (true) {
        final items = [
          await for (final e in top.list(followLinks: false))
            if (!InstallSafety.isJunk(p.basename(e.path))) e,
        ];
        if (items.length != 1 || items.single is! Directory) break;
        top = items.single as Directory;
        topName = p.basename(top.path);
      }

      final rawName = topName ?? baseName;
      final enabledName = ModFolderName.enabledName(rawName);
      final name = InstallSafety.folderName(
        enabledName.isEmpty ? baseName : enabledName,
      );

      // The package moves next to `raw`, so it is the only child of the
      // stage folder and scans like a top-level folder of a Mods folder.
      final package = p.join(stage.path, 'pkg');
      await top.rename(package);
      final pkgDir = Directory(package);

      var files = 0;
      var bytes = 0;
      final risky = <String>[];
      final runLines = <String>[];
      var anyIni = false;
      await for (final e in pkgDir.list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final rel = p.relative(e.path, from: package).replaceAll(r'\', '/');
        final base = p.basename(e.path);
        if (base == sidecarFileName || InstallSafety.isJunk(base)) {
          // Someone else's ids would clash with ours; ours come later.
          await e.delete();
          continue;
        }
        files++;
        bytes += await e.length();
        if (InstallSafety.isRisky(base)) risky.add(rel);
        if (p.extension(base).toLowerCase() == '.ini') {
          anyIni = true;
          final text = await _readText(e);
          for (final line in InstallSafety.unusualRunLines(text)) {
            runLines.add('$rel:$line');
          }
        }
      }
      if (!anyIni) {
        throw const InstallException(
          'No mod found: there is no .ini file inside.',
        );
      }

      // Scan it as a tiny Mods folder holding one item.
      final scanRoot = p.join(stage.path, 'scan');
      await Directory(scanRoot).create();
      await pkgDir.rename(p.join(scanRoot, name));
      final scanned = await _scanner.scan(gameId: game.id, modsRoot: scanRoot);
      if (scanned.mods.isEmpty) {
        throw const InstallException(
          'No mod found: every .ini inside is disabled.',
        );
      }

      final staged = {for (final m in scanned.mods) m.id};
      final classified = ModClassifier(game)
          .classify([...library, ...scanned.mods]);
      final mods = [
        for (final m in classified)
          if (staged.contains(m.id)) m,
      ];

      final counts = <String, int>{};
      for (final m in mods) {
        if (m.characterId case final c?) {
          counts.update(c, (n) => n + 1, ifAbsent: () => 1);
        }
      }
      final top1 = counts.entries.fold<MapEntry<String, int>?>(
        null,
        (best, e) => best == null || e.value > best.value ? e : best,
      );
      final character = top1 != null && top1.value * 2 > mods.length
          ? top1.key
          : null;

      // A mod installed from the same source item is the one to update.
      final sameSource = from == null
          ? null
          : library
                .where(
                  (m) =>
                      m.source?.sourceId == from.sourceId &&
                      m.source?.itemId == from.itemId,
                )
                .firstOrNull;
      final lower = name.toLowerCase();
      final sameName = library
          .where((m) => m.name.toLowerCase() == lower)
          .firstOrNull;
      final bare = versionlessName(name);
      final otherVersion =
          sameSource != null || sameName != null || bare.length < 3
          ? null
          : library.where((m) => versionlessName(m.name) == bare).firstOrNull;
      final replaces = sameSource ?? sameName ?? otherVersion;

      // Exact copies: cheap print first, sampled bytes to confirm.
      final copyOf = <LibraryMod>[];
      for (final staged in scanned.mods) {
        final look = library.where(
          (m) => m.fingerprint != null && m.fingerprint == staged.fingerprint,
        );
        if (look.isEmpty) continue;
        final mine = await modContentPrint(staged.absolutePath);
        for (final m in look) {
          try {
            if (await modContentPrint(m.absolutePath) == mine) copyOf.add(m);
          } on FileSystemException {
            // Gone since the scan.
          }
        }
      }

      final libIds = {for (final m in library) m.id};
      final byId = {
        for (final m in [...library, ...mods]) m.id: m,
      };
      final clashes = <String>{
        for (final c in findConflicts([
          ...library.where((m) => m.id != replaces?.id),
          ...mods,
        ], allowed: allowedConflicts))
          if (libIds.contains(c.a) != libIds.contains(c.b))
            byId[libIds.contains(c.a) ? c.a : c.b]!.name,
      };

      return InstallPlan(
        id: id,
        source: source,
        suggestedName: name,
        suggestedParent: replaces != null
            ? _parentOf(replaces.relativePath)
            : _homeOf(character, library, homes),
        mods: mods,
        characterId: character,
        replaces: replaces,
        replacesOtherVersion: otherVersion != null,
        replacesSameSource: sameSource != null,
        copyOf: copyOf,
        riskyFiles: risky..sort(),
        unusualRunLines: runLines,
        clashesWith: clashes.toList()..sort(),
        fileCount: files,
        totalBytes: bytes,
      );
    } catch (_) {
      await _delete(stage);
      rethrow;
    }
  }

  /// Moves the prepared mod into the Mods folder as one journaled,
  /// undoable op. Throws [InstallException] or [ModOpException].
  Future<OpRecord> commit(InstallPlan plan, InstallChoice choice) async {
    final stage = _stage(plan.id);
    final scanRoot = p.join(stage, 'scan');
    final package = Directory(p.join(scanRoot, plan.suggestedName));
    if (!await package.exists()) {
      throw const InstallException(
        'The unpacked files are gone. Start the install again.',
      );
    }

    final name = InstallSafety.folderName(
      ModFolderName.enabledName(choice.name.trim()),
    );
    final parent = _cleanRel(choice.parent);
    if (parent == null) throw const InstallException('Bad target folder.');
    if (parent.split('/').first == installWorkDirName) {
      throw const InstallException('Bad target folder.');
    }

    if (!choice.includeRisky) {
      for (final rel in plan.riskyFiles) {
        final f = File(p.joinAll([package.path, ...rel.split('/')]));
        if (await f.exists()) await f.delete();
      }
    }

    final replaces = choice.replace ? plan.replaces : null;
    if (replaces != null) {
      // Keep the mod's id, so its character and allowed clashes carry over.
      final old = File(p.join(replaces.absolutePath, sidecarFileName));
      if (await old.exists()) {
        await old.copy(p.join(package.path, sidecarFileName));
      }
    }
    if (choice.source case final link?) {
      await writeSourceLink(package.path, link);
    }

    final folder = ModFolderName.forState(name, enabled: choice.enabled);
    final target = parent.isEmpty ? folder : '$parent/$folder';
    final stageRel = '$installWorkDirName/stage/${plan.id}';
    final renames = [
      if (replaces != null)
        Rename(
          replaces.relativePath,
          '$installWorkDirName/trash/${plan.id}/${replaces.folderName}',
        ),
      Rename('$stageRel/scan/${plan.suggestedName}', target),
    ];

    final other = ModFolderName.forState(name, enabled: !choice.enabled);
    final otherRel = parent.isEmpty ? other : '$parent/$other';
    if (replaces?.relativePath != otherRel &&
        await Directory(p.joinAll([modsRoot, ...otherRel.split('/')]))
            .exists()) {
      throw InstallException(
        'A mod named $name is already in ${parent.isEmpty ? 'the Mods folder' : parent}. '
        'Pick another name, or replace it.',
      );
    }

    final op = await ops.apply(
      gameId: game.id,
      label: '${replaces != null ? 'Update' : 'Install'} $name',
      renames: renames,
    );
    await _delete(Directory(p.join(stage, 'raw')));
    await _markGroups(parent);
    return op;
  }

  /// Marks each folder of [parent] as a folder of mods (`.mmm-group`), so
  /// the scanner never takes `Characters` with `Characters/Ellen/<mod>`
  /// below it for one mod made of parts. Folders that are mods (have a
  /// sidecar) are left alone.
  Future<void> _markGroups(String parent) async {
    if (parent.isEmpty) return;
    final parts = parent.split('/');
    for (var i = 1; i <= parts.length; i++) {
      final dir = p.joinAll([modsRoot, ...parts.take(i)]);
      try {
        if (await File(p.join(dir, sidecarFileName)).exists()) return;
        final marker = File(p.join(dir, groupMarkerFileName));
        if (!await marker.exists()) await marker.writeAsString('');
      } on FileSystemException {
        // Only a hint for the scanner.
      }
    }
  }

  /// Removes [mod] from the Mods folder by moving it to the work trash, as
  /// one undoable op. Gone for good after [trashDays].
  Future<OpRecord> remove(LibraryMod mod) => ops.apply(
    gameId: game.id,
    label: 'Remove ${mod.name}',
    renames: [
      Rename(
        mod.relativePath,
        '$installWorkDirName/trash/${newUuid()}/${mod.folderName}',
      ),
    ],
  );

  /// Throws away a prepared install.
  Future<void> discard(InstallPlan plan) => _delete(Directory(_stage(plan.id)));

  /// Clears the work folder: leftover and undone installs, and replaced
  /// mods older than [trashDays]. Call at startup, before any install.
  Future<void> cleanWork() async {
    await _delete(Directory(p.join(_work, 'stage')));
    final trash = Directory(p.join(_work, 'trash'));
    if (await trash.exists()) {
      final cutoff = DateTime.now().subtract(const Duration(days: trashDays));
      await for (final e in trash.list(followLinks: false)) {
        if ((await e.stat()).modified.isBefore(cutoff)) {
          await _delete(e);
        }
      }
    }
    final work = Directory(_work);
    if (await work.exists() && await work.list().isEmpty) await work.delete();
  }

  // --- Helpers --------------------------------------------------------

  Future<void> _unpack(String archive, String dest) async {
    final tool = await ArchiveTool.find(sevenZip: sevenZip);
    if (tool == null) {
      throw const InstallException(
        'No archive tool found. Install 7-Zip, or unpack the archive '
        'yourself and install the folder.',
      );
    }
    final entries = await tool.list(archive);
    if (entries.isEmpty) {
      throw InstallException('${p.basename(archive)} is empty.');
    }
    if (entries.length > InstallSafety.maxEntries) {
      throw InstallException(
        '${p.basename(archive)} has ${entries.length} files; that is not a '
        'mod.',
      );
    }
    var total = 0;
    for (final e in entries) {
      if (e.encrypted) {
        throw InstallException(
          '${p.basename(archive)} is password-protected. Unpack it yourself, '
          'then install the folder.',
        );
      }
      if (InstallSafety.safeEntryPath(e.path) == null) {
        throw InstallException(
          '${p.basename(archive)} tries to write outside its folder '
          '(${e.path}). Not installed.',
        );
      }
      total += e.size ?? 0;
    }
    if (total > InstallSafety.maxBytes) {
      throw InstallException(
        '${p.basename(archive)} unpacks to ${total >> 30} GB; that is not a '
        'mod.',
      );
    }
    await tool.extract(archive, dest);
  }

  static Future<void> _copyFolder(Directory from, Directory to) async {
    var count = 0;
    await for (final e in from.list(recursive: true, followLinks: false)) {
      if (++count > InstallSafety.maxEntries) {
        throw const InstallException('That folder is too big to be a mod.');
      }
      final rel = p.relative(e.path, from: from.path);
      final dest = p.join(to.path, rel);
      if (e is Directory) {
        await Directory(dest).create(recursive: true);
      } else if (e is File) {
        await Directory(p.dirname(dest)).create(recursive: true);
        await e.copy(dest);
      }
    }
  }

  /// Folder holding most of [character]'s mods by container, or the top.
  static String _homeOf(
    String? character,
    List<LibraryMod> library,
    Map<String, String> homes,
  ) {
    if (character == null) return '';
    final counts = <String, int>{};
    for (final m in library) {
      if (m.characterId == character &&
          m.characterSource == CharacterSource.container &&
          m.groupRelativePath != null) {
        counts.update(m.groupRelativePath!, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    if (counts.isEmpty) return _cleanRel(homes[character] ?? '') ?? '';
    return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  static String _parentOf(String rel) {
    final d = p.posix.dirname(rel);
    return d == '.' ? '' : d;
  }

  static String? _cleanRel(String rel) {
    final t = rel.trim();
    if (t.isEmpty) return '';
    return InstallSafety.safeEntryPath(t);
  }

  static Future<String> _readText(File f) async {
    final bytes = await f.readAsBytes();
    return String.fromCharCodes(bytes); // Latin-1 is enough to find `run`.
  }

  static Future<void> _delete(FileSystemEntity e) async {
    try {
      if (await e.exists()) await e.delete(recursive: true);
    } on FileSystemException {
      // Best effort; cleanWork tries again next start.
    }
  }
}
