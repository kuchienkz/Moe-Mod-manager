import 'dart:io';

import 'package:moe_core/moe_core.dart';
import 'package:path/path.dart' as p;

import 'library_mod.dart';

/// How two or more mods are the same.
enum DuplicateKind {
  /// Same files: names, sizes and ini text all match.
  exact,

  /// Same name once version marks are taken off (`v2`, `(new)`, `old`),
  /// different files: likely an older and a newer version.
  version,
}

final class DuplicateGroup {
  const DuplicateGroup(this.kind, this.modIds);

  final DuplicateKind kind;

  /// Two or more, in library order.
  final List<String> modIds;

  String get key => duplicatesKey(modIds);
}

/// Order-independent key for a group of mod ids. Another copy makes it a
/// new group.
String duplicatesKey(List<String> modIds) => ([...modIds]..sort()).join('|');

/// Mods that are copies or versions of each other. Exact groups come
/// first. A mod can be in both kinds (two copies of v1 next to a v2).
///
/// Mods whose cheap [LibraryMod.fingerprint] matches are checked again
/// with [modContentPrint], which samples the bytes of every file, so a
/// recolor (same ini, same-sized textures) is not called a copy.
Future<List<DuplicateGroup>> findDuplicates(List<LibraryMod> mods) async {
  final byPrint = <String, List<LibraryMod>>{};
  final byName = <String, List<LibraryMod>>{};
  for (final m in mods) {
    if (m.fingerprint case final f?) (byPrint[f] ??= []).add(m);
    final key = versionlessName(m.name);
    if (key.length >= 3) (byName[key] ??= []).add(m);
  }

  // Final content id per mod: the cheap one, or the sampled one where the
  // cheap one is shared.
  final content = <String, String?>{for (final m in mods) m.id: m.fingerprint};
  final exact = <DuplicateGroup>[];
  for (final group in byPrint.values) {
    if (group.length < 2) continue;
    final byContent = <String, List<String>>{};
    for (final m in group) {
      try {
        final c = await modContentPrint(m.absolutePath);
        content[m.id] = c;
        (byContent[c] ??= []).add(m.id);
      } on FileSystemException {
        content[m.id] = null; // Gone or unreadable: no claim either way.
      }
    }
    for (final ids in byContent.values) {
      if (ids.length > 1) exact.add(DuplicateGroup(DuplicateKind.exact, ids));
    }
  }

  return [
    ...exact,
    for (final group in byName.values)
      // Same name and all the same files is just an exact group.
      if (group.length > 1 &&
          group.map((m) => content[m.id]).toSet().length > 1)
        DuplicateGroup(DuplicateKind.version, [for (final m in group) m.id]),
  ];
}

final _versionWords = RegExp(
  r'\b(v(er(sion)?)?\s*\d+([._]\d+)*[a-z]?|\d+([._]\d+)+|old|new|newer|'
  r'latest|final|copy|backup|bak|fix(ed)?|updated?|upd)\b',
  caseSensitive: false,
);

/// [name] without version marks, case and punctuation:
/// `NormaHarley v1.2 (new)` and `Norma_Harley` both give `normaharley`.
/// Plain numbers stay (`Loli1` and `Loli2` are different mods).
String versionlessName(String name) =>
    ModFolderName.enabledName(name)
        .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
        .replaceAll('_', ' ')
        .replaceAll(RegExp(r'\(\s*\d+\s*\)'), ' ') // "(2)" from Windows copies.
        .replaceAll(_versionWords, ' ')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\u0080-￿]'), '');

/// A cheap content id for a mod folder: every file's path and size, plus
/// the bytes of its ini files. Textures are not read, so a recolor with an
/// unchanged ini can match; [findDuplicates] checks matches again with
/// [modContentPrint]. Our own files and preview images are left out, so
/// setting a preview does not change it.
Future<String> modFingerprint(String folder) => _print(folder, sample: false);

/// Like [modFingerprint], but also reads [_samples] spread-out 4 KB pieces
/// of every other file (all of it if small). Slower; for look-alikes only.
Future<String> modContentPrint(String folder) => _print(folder, sample: true);

const _samples = 16;
const _chunk = 4096;

Future<String> _print(String folder, {required bool sample}) async {
  final files = <(String, File)>[];
  await for (final e in Directory(
    folder,
  ).list(recursive: true, followLinks: false)) {
    if (e is! File) continue;
    final rel = p
        .relative(e.path, from: folder)
        .replaceAll(r'\', '/')
        .toLowerCase();
    final base = p.posix.basename(rel);
    if (base.startsWith('.') ||
        base == 'desktop.ini' ||
        base == 'thumbs.db' ||
        _preview.hasMatch(base)) {
      continue;
    }
    files.add((rel, e));
  }
  files.sort((a, b) => a.$1.compareTo(b.$1));
  final sizes = await Future.wait([for (final (_, f) in files) f.length()]);

  var h = _fnvOffset;
  void add(List<int> bytes) {
    for (final b in bytes) {
      h = (h ^ b) * _fnvPrime;
    }
  }

  for (var i = 0; i < files.length; i++) {
    final (rel, file) = files[i];
    final size = sizes[i];
    add(rel.codeUnits);
    add([0, for (var s = 0; s < 64; s += 8) (size >> s) & 0xff]);
    if (rel.endsWith('.ini') || (sample && size <= _samples * _chunk)) {
      add(await file.readAsBytes());
    } else if (sample) {
      final raf = await file.open();
      try {
        for (var k = 0; k < _samples; k++) {
          await raf.setPosition((size - _chunk) * k ~/ (_samples - 1));
          add(await raf.read(_chunk));
        }
      } finally {
        await raf.close();
      }
    }
  }
  return '${sample ? 's' : 'c'}${files.length}:'
      '${h.toUnsigned(64).toRadixString(16)}';
}

final _preview = RegExp(r'^preview\.(png|jpe?g|webp|gif)$');

// FNV-1a, 64 bit; Dart ints wrap at 64 bits.
const _fnvOffset = -3750763034362895579; // 0xcbf29ce484222325
const _fnvPrime = 0x100000001b3;
