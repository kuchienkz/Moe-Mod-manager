import 'dart:convert';
import 'dart:io';

import 'package:moe_core/moe_core.dart';
import 'package:path/path.dart' as p;

import 'duplicates.dart';
import 'ids.dart';
import 'library_mod.dart';
import 'sidecar.dart' show generatedPreviewKey, isGeneratedPreview;

/// Sidecar file in each mod folder holding its stable id.
const sidecarFileName = '.mmm.json';

/// Marker file that forces a folder to be a container (a folder of mods),
/// whatever the detection rules say.
const groupMarkerFileName = '.mmm-group';

/// Work folder for installs, at the top of a Mods folder. Its `DISABLED`
/// prefix makes 3DMigoto skip it; the scanner and watcher skip it too.
const installWorkDirName = 'DISABLED .mmm-work';

final class ScanIssue {
  const ScanIssue(this.path, this.message);

  final String path;
  final String message;

  @override
  String toString() => '$path: $message';
}

final class ScanResult {
  const ScanResult({
    required this.mods,
    required this.issues,
    required this.ignoredFolders,
  });

  final List<LibraryMod> mods;
  final List<ScanIssue> issues;

  /// Folders inside containers with no `.ini` anywhere below. Not mods.
  final List<String> ignoredFolders;
}

/// Reads a game's Mods folder into [LibraryMod]s.
///
/// Mods can sit at any depth (`Mods/<mod>`, `Mods/<character>/<mod>`,
/// `Mods/<manager>/<character>/<mod>`). The Mods folder is a container;
/// each child folder with an `.ini` somewhere below it is classified:
///
/// 1. Has a `.mmm-group` marker: container.
/// 2. Has a `.mmm.json` sidecar: mod (an earlier decision sticks).
/// 3. Has an active `.ini` directly inside: mod.
/// 4. Has a child folder named `DISABLED...`, or a child that is a
///    container: container. Mod managers disable at the mod level, so
///    disabled children mark a folder of mods.
/// 5. Otherwise: one mod made of parts (`body/`, `face/`, ...).
/// 6. Siblings vote: in a container, if at least half of the children that
///    reached rule 4 or 5 are containers, the rule-5 ones become containers
///    too (character folders whose only mods are all enabled).
///
/// Inside a mod, files and folders whose name starts with `DISABLED` are
/// skipped, as 3DMigoto skips them. Each mod gets a `.mmm.json` sidecar with
/// a stable id, unless [writeSidecars] is false (dry run: ids are then made
/// up for this scan only).
final class ModScanner {
  const ModScanner({this.writeSidecars = true});

  final bool writeSidecars;

  Future<ScanResult> scan({
    required String gameId,
    required String modsRoot,
  }) async {
    final rootDir = Directory(modsRoot);
    if (!await rootDir.exists()) {
      throw FileSystemException('Mods folder not found', modsRoot);
    }

    final root = await _readTree(rootDir);
    final issues = <ScanIssue>[];
    final ignored = <String>[];
    final modNodes = <_Node>[];
    _collect(root, modNodes, ignored);

    final mods = <LibraryMod>[];
    final seenIds = <String>{};
    for (final node in modNodes) {
      try {
        mods.add(await _readMod(gameId, rootDir, node, seenIds, issues));
      } on FileSystemException catch (e) {
        issues.add(ScanIssue(node.rel, e.message));
      }
    }

    mods.sort((a, b) {
      final g = (a.groupRelativePath ?? '').toLowerCase().compareTo(
        (b.groupRelativePath ?? '').toLowerCase(),
      );
      return g != 0 ? g : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return ScanResult(mods: mods, issues: issues, ignoredFolders: ignored);
  }

  // --- Tree ---------------------------------------------------------------

  /// One pass over the whole folder, keeping what classification needs.
  Future<_Node> _readTree(Directory rootDir) async {
    final root = _Node(rootDir.path, '', '', null);
    final nodes = <String, _Node>{'': root};

    _Node nodeFor(String rel) {
      final existing = nodes[rel];
      if (existing != null) return existing;
      final parentRel = p.posix.dirname(rel);
      final parent = nodeFor(parentRel == '.' ? '' : parentRel);
      final name = p.posix.basename(rel);
      final node = _Node(p.join(parent.path, name), rel, name, parent);
      parent.children[name] = node;
      return nodes[rel] = node;
    }

    await for (final e in rootDir.list(recursive: true, followLinks: false)) {
      final rel = p.relative(e.path, from: rootDir.path).replaceAll(r'\', '/');
      final parts = rel.split('/');
      if (parts.first == installWorkDirName) continue;
      if (parts.any(
        (s) =>
            s.startsWith('.') &&
            s != sidecarFileName &&
            s != groupMarkerFileName,
      )) {
        continue; // Hidden folders and files.
      }
      if (e is Directory) {
        nodeFor(rel);
        continue;
      }
      if (e is! File) continue;
      final dirRel = parts.length == 1
          ? ''
          : parts.sublist(0, parts.length - 1).join('/');
      final dir = nodeFor(dirRel);
      final name = parts.last;
      if (name == sidecarFileName) {
        dir.hasSidecar = true;
      } else if (name == groupMarkerFileName) {
        dir.hasMarker = true;
      } else if (p.extension(name).toLowerCase() == '.ini' &&
          name.toLowerCase() != 'desktop.ini') {
        // desktop.ini is Windows folder metadata, not a mod file.
        dir.directIni.add(name);
      } else if (_previewName.hasMatch(name)) {
        dir.previews.add(name);
      }
    }

    _markIniBelow(root);
    return root;
  }

  bool _markIniBelow(_Node n) {
    var any = n.directIni.isNotEmpty;
    for (final c in n.children.values) {
      if (_markIniBelow(c)) any = true;
    }
    return n.iniBelow = any;
  }

  // --- Classification -----------------------------------------------------

  _Kind _classify(_Node n) {
    if (n.kind != null) return n.kind!;
    final _Kind kind;
    if (n.hasMarker) {
      kind = _Kind.container;
    } else if (n.hasSidecar) {
      kind = _Kind.mod;
    } else if (n.directIni.any((f) => !ModFolderName.isDisabled(f))) {
      kind = _Kind.mod;
    } else {
      final kids = n.children.values.where((c) => c.iniBelow).toList();
      if (kids.isEmpty) {
        kind = _Kind.mod; // Only disabled ini files directly inside.
      } else if (kids.any((c) => ModFolderName.isDisabled(c.name)) ||
          kids.any((c) => _classify(c) == _Kind.container)) {
        kind = _Kind.container;
      } else {
        kind = _Kind.mod;
        n.weak = true;
      }
    }
    return n.kind = kind;
  }

  /// Walks containers from the root, applies the sibling vote, and collects
  /// mods and ignored folders.
  void _collect(_Node container, List<_Node> mods, List<String> ignored) {
    final kids = container.children.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    for (final k in kids) {
      if (k.iniBelow) {
        _classify(k);
      } else {
        ignored.add(k.rel);
      }
    }

    // Rule 6: siblings vote.
    final undecided = [
      for (final k in kids)
        if (k.iniBelow &&
            !k.hasMarker &&
            !k.hasSidecar &&
            !k.directIni.any((f) => !ModFolderName.isDisabled(f)) &&
            k.children.values.any((c) => c.iniBelow))
          k,
    ];
    final containers = undecided.where((k) => k.kind == _Kind.container);
    final weak = undecided.where((k) => k.weak).toList();
    if (containers.isNotEmpty && containers.length >= weak.length) {
      for (final k in weak) {
        k
          ..kind = _Kind.container
          ..weak = false;
      }
    }

    for (final k in kids) {
      if (!k.iniBelow) continue;
      if (k.kind == _Kind.container) {
        _collect(k, mods, ignored);
      } else {
        mods.add(k);
      }
    }
  }

  // --- Mod details --------------------------------------------------------

  Future<LibraryMod> _readMod(
    String gameId,
    Directory rootDir,
    _Node node,
    Set<String> seenIds,
    List<ScanIssue> issues,
  ) async {
    // Ini files 3DMigoto would load: no DISABLED segment below the mod.
    final activeIni = <String>[];
    void walk(_Node n, String prefix) {
      for (final f in n.directIni) {
        if (!ModFolderName.isDisabled(f)) activeIni.add('$prefix$f');
      }
      for (final c in n.children.values) {
        if (c.iniBelow && !ModFolderName.isDisabled(c.name)) {
          walk(c, '$prefix${c.name}/');
        }
      }
    }

    walk(node, '');
    activeIni.sort();

    final hashes = <String>{};
    final sections = <String>[];
    final conflictKeys = <String>{};
    final keys = <KeyBinding>[];
    for (final rel in activeIni) {
      final file = File(p.joinAll([node.path, ...rel.split('/')]));
      try {
        final bytes = await file.readAsBytes();
        final ini = MigotoIni.parse(utf8.decode(bytes, allowMalformed: true));
        for (final o in ini.textureOverrides) {
          hashes.add(o.hash);
          sections.add(o.section);
          conflictKeys.add(o.conflictKey);
        }
        keys.addAll([for (final k in ini.keyBindings) k.inFile(rel)]);
      } on FileSystemException catch (e) {
        issues.add(ScanIssue('${node.rel}/$rel', e.message));
      }
    }

    var groupEnabled = true;
    for (var a = node.parent; a != null && a.parent != null; a = a.parent) {
      if (ModFolderName.isDisabled(a.name)) groupEnabled = false;
    }
    final group = node.parent?.rel;
    final previews = [...node.previews]..sort();

    final (id, sidecar) = await _ensureId(node, seenIds, issues);
    return LibraryMod(
      id: id,
      source: SourceLink.fromJson(sidecar['source']),
      gameId: gameId,
      folderName: node.name,
      relativePath: node.rel,
      absolutePath: node.path,
      groupRelativePath: group == null || group.isEmpty ? null : group,
      groupEnabled: groupEnabled,
      iniFiles: activeIni,
      hashes: hashes,
      overrideSections: sections,
      conflictKeys: conflictKeys,
      keyBindings: keys,
      previewPath: previews.isEmpty ? null : p.join(node.path, previews.first),
      previewGenerated:
          previews.isNotEmpty &&
          isGeneratedPreview(
            sidecar[generatedPreviewKey],
            File(p.join(node.path, previews.first)),
          ),
      fingerprint: await modFingerprint(node.path),
    );
  }

  /// Reads the sidecar id, or makes a new one (written unless dry run).
  /// A copied folder (same id as one already seen in this scan) gets a
  /// fresh id. Also returns the sidecar's data.
  Future<(String, Map<String, Object?>)> _ensureId(
    _Node node,
    Set<String> seenIds,
    List<ScanIssue> issues,
  ) async {
    final file = File(p.join(node.path, sidecarFileName));
    Map<String, Object?> data = {};
    String? id;
    if (node.hasSidecar) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map<String, Object?>) {
          data = decoded;
          final v = decoded['id'];
          if (v is String && v.isNotEmpty) id = v;
        }
      } on FormatException {
        // Rewritten below.
      }
    }

    if (id != null && seenIds.add(id)) return (id, data);

    id = newUuid();
    seenIds.add(id);
    if (!writeSidecars) return (id, data);
    data
      ..['v'] = 1
      ..['id'] = id
      ..putIfAbsent('addedAt', () => DateTime.now().toUtc().toIso8601String());
    try {
      await file.writeAsString(
        const JsonEncoder.withIndent('  ').convert(data),
        flush: true,
      );
    } on FileSystemException catch (e) {
      issues.add(
        ScanIssue(node.rel, 'Cannot write $sidecarFileName: ${e.message}'),
      );
    }
    return (id, data);
  }

  static final _previewName = RegExp(
    r'^preview\.(png|jpe?g|webp|gif)$',
    caseSensitive: false,
  );
}

enum _Kind { mod, container }

final class _Node {
  _Node(this.path, this.rel, this.name, this.parent);

  final String path;

  /// Relative to the Mods folder, `/`-separated. Empty for the root.
  final String rel;
  final String name;
  final _Node? parent;
  final Map<String, _Node> children = {};
  final List<String> directIni = [];
  final List<String> previews = [];
  bool hasSidecar = false;
  bool hasMarker = false;
  bool iniBelow = false;

  _Kind? kind;

  /// Mod only by rule 5; the sibling vote may turn it into a container.
  bool weak = false;
}
