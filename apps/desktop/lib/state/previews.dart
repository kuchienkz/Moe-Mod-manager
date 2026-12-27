import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_preview/moe_preview.dart';
import 'package:path/path.dart' as p;

import 'game_library.dart';
import 'settings.dart';

/// Pictures built for one mod, and where they are.
final class ModPreviews {
  const ModPreviews(this.dir, this.set);

  final String dir;
  final PreviewSet set;

  /// The default look, or null if nothing could be drawn.
  String? get basePath => set.base == null ? null : p.join(dir, set.base!);

  String? pathOf(PreviewLook look) =>
      look.file == null ? null : p.join(dir, look.file!);

  Iterable<PreviewLook> _drawn(String section) {
    final s = section.toLowerCase();
    return set.looks.where(
      (l) => l.file != null && l.keySection.toLowerCase() == s,
    );
  }

  /// Look [index] of a key has a picture of its own.
  bool hasLook(String section, int index) =>
      _drawn(section).any((l) => l.index == index);

  /// The picture of look [index] of a key; else its default look's.
  String? lookPath(String section, int index) {
    PreviewLook? base;
    for (final l in _drawn(section)) {
      if (l.index == index && !l.isDefault) return pathOf(l);
      if (l.isDefault) base ??= l;
    }
    return base == null ? null : pathOf(base);
  }
}

final class PreviewsState {
  const PreviewsState({
    this.byMod = const {},
    this.queue = const [],
    this.building,
    this.done = 0,
    this.stale = const {},
  });

  /// Mod id to its built pictures.
  final Map<String, ModPreviews> byMod;

  /// Mod ids waiting to be built, next first.
  final List<String> queue;

  /// Mod id being built now.
  final String? building;

  /// Built since the queue was last empty (for "3 of 10").
  final int done;

  /// Mod ids whose pictures are missing or out of date.
  final Set<String> stale;

  bool get busy => building != null || queue.isNotEmpty;
  int get total => done + queue.length + (building == null ? 0 : 1);

  PreviewsState copyWith({
    Map<String, ModPreviews>? byMod,
    List<String>? queue,
    String? Function()? building,
    int? done,
    Set<String>? stale,
  }) => PreviewsState(
    byMod: byMod ?? this.byMod,
    queue: queue ?? this.queue,
    building: building != null ? building() : this.building,
    done: done ?? this.done,
    stale: stale ?? this.stale,
  );
}

final previewsProvider =
    NotifierProvider.family<PreviewsController, PreviewsState, String>(
      PreviewsController.new,
    );

/// Builds pictures of a game's mods from their meshes and textures, once
/// each: one for the default look and one per hotkey look. Kept in the app
/// data folder (`previews/<game>/<mod id>/<build>/`), never in the mod.
///
/// Building runs when the user asks: [rebuild] for one mod, [rebuildAll]
/// for the game (the user's choice, 2026-12-13); and for a mod just
/// installed or updated, unless the setting `previewsOnInstall` is off. A scan only
/// loads what is on disk and counts mods whose pictures are missing or out
/// of date ([PreviewsState.stale]: files changed, or a preview image of
/// their own came or went; the whole-body picture is only built for mods
/// without one). One mod at a time, in a background isolate.
class PreviewsController extends Notifier<PreviewsState> {
  PreviewsController(this.gameId);

  final String gameId;
  String? _root;
  bool _running = false;
  final Set<String> _forced = {};

  /// Mods to get the whole-body picture as `preview.png` after their build.
  final Set<String> _savePng = {};

  /// Has a preview image of its own (not one the app saved).
  static bool _own(LibraryMod m) =>
      m.previewPath != null && !m.previewGenerated;

  @override
  PreviewsState build() {
    ref.listen(
      gameLibraryProvider(gameId).select((s) => s.scannedAt),
      (_, _) => _sync(),
    );
    // Installed or updated: build its pictures now, if the setting says so.
    final sub = ref.read(gameLibraryProvider(gameId).notifier).installed.listen(
      (mods) {
        if (!(ref.read(settingsProvider).value?.previewsOnInstall ?? true)) {
          return;
        }
        for (final m in mods) {
          rebuild(m);
        }
      },
    );
    ref.onDispose(sub.cancel);
    Future.microtask(_sync);
    return const PreviewsState();
  }

  Future<String> _gameDir() async => _root ??= p.join(
    (await ref.read(appDataDirProvider.future)).path,
    'previews',
    gameId,
  );

  List<LibraryMod> get _mods => ref.read(gameLibraryProvider(gameId)).mods;

  /// Loads what is on disk and counts what is missing or out of date.
  Future<void> _sync() async {
    final mods = _mods;
    if (mods.isEmpty) return;
    final root = await _gameDir();
    final byMod = <String, ModPreviews>{};
    final stale = <String>[];
    for (final m in mods) {
      final found = await _latest(p.join(root, m.id));
      if (found != null) byMod[m.id] = found;
      if (found == null ||
          !found.set.isCurrentFor(m.fingerprint, ownPreview: _own(m))) {
        stale.add(m.id);
      }
    }
    if (!ref.mounted) return;
    // Pictures of mods that are gone.
    final ids = {for (final m in mods) m.id};
    final dir = Directory(root);
    if (dir.existsSync()) {
      for (final e in dir.listSync().whereType<Directory>()) {
        if (!ids.contains(p.basename(e.path))) {
          await _delete(e);
        }
      }
    }
    state = state.copyWith(byMod: byMod, stale: stale.toSet());
  }

  /// Builds [mod]'s pictures again, even if they are up to date. With
  /// [savePreviewPng], a mod without an image of its own also gets the
  /// whole-body picture as `preview.png` in its folder.
  void rebuild(LibraryMod mod, {bool savePreviewPng = false}) {
    _forced.add(mod.id);
    if (savePreviewPng) _savePng.add(mod.id);
    _enqueue([mod.id], front: true);
  }

  /// For the rebuild dialog: mods missing or out of date, all mods, and
  /// mods without an image of their own.
  ({int stale, int all, int withoutImage}) counts() => (
    stale: state.stale.length,
    all: _mods.length,
    withoutImage: _mods.where((m) => !_own(m)).length,
  );

  /// Builds the game's pictures: every mod, or with [onlyStale] only those
  /// missing or out of date. With [savePreviewPng], mods without an image
  /// of their own get the whole-body picture as `preview.png` (in
  /// [onlyStale] mode, up-to-date mods get it from the picture they have).
  void rebuildAll({bool onlyStale = false, bool savePreviewPng = false}) {
    final mods = _mods;
    final ids = <String>[
      for (final m in mods)
        if (!onlyStale ||
            state.stale.contains(m.id) ||
            (savePreviewPng && m.previewPath == null))
          m.id,
    ];
    if (!onlyStale) _forced.addAll(ids);
    if (savePreviewPng) {
      _savePng.addAll([
        for (final m in mods)
          if (!_own(m)) m.id,
      ]);
    }
    _enqueue(ids);
  }

  void _enqueue(
    List<String> ids, {
    bool front = false,
    Map<String, ModPreviews>? byMod,
  }) {
    final rest = [
      for (final id in state.queue)
        if (!ids.contains(id)) id,
    ];
    final fresh = [
      for (final id in ids)
        if (id != state.building) id,
    ];
    state = state.copyWith(
      byMod: byMod,
      queue: front ? [...fresh, ...rest] : [...rest, ...fresh],
      done: state.busy ? null : 0,
    );
    unawaited(_run());
  }

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    var wrotePng = false;
    try {
      while (ref.mounted && state.queue.isNotEmpty) {
        final id = state.queue.first;
        state = state.copyWith(
          queue: state.queue.sublist(1),
          building: () => id,
        );
        final mod = _mods.where((m) => m.id == id).firstOrNull;
        ModPreviews? built;
        if (mod != null) {
          built = await _build(mod);
          if (_savePng.remove(id) && built?.basePath != null && !_own(mod)) {
            wrotePng = await _savePreviewPng(mod, built!.basePath!) || wrotePng;
          }
        }
        if (!ref.mounted) return;
        state = state.copyWith(
          byMod: built == null ? null : {...state.byMod, id: built},
          building: () => null,
          done: state.done + 1,
          stale: {...state.stale}..remove(id),
        );
      }
    } finally {
      _running = false;
      _savePng.clear(); // Marks of mods that were not built this time.
    }
    if (wrotePng && ref.mounted) {
      // preview.png may hold a new picture at the same path.
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      await ref.read(gameLibraryProvider(gameId).notifier).rescan();
    }
  }

  /// Copies [picture] into [mod]'s folder as `preview.png` and marks it in
  /// the sidecar as the app's own. Replaces only a preview the app saved
  /// before. Returns whether it wrote.
  Future<bool> _savePreviewPng(LibraryMod mod, String picture) async {
    try {
      if (mod.previewPath case final old? when mod.previewGenerated) {
        await File(old).delete();
      } else if (mod.previewPath != null) {
        return false; // The author's or the user's image: never touched.
      }
      final target = File(p.join(mod.absolutePath, 'preview.png'));
      await File(picture).copy(target.path);
      await updateSidecar(
        mod.absolutePath,
        generatedPreviewKey,
        generatedPreviewMark(target),
      );
      return true;
    } on FileSystemException {
      return false; // Read-only or in use: the built picture still shows.
    }
  }

  Future<ModPreviews?> _build(LibraryMod mod) async {
    final modDir = p.join(await _gameDir(), mod.id);
    final forced = _forced.remove(mod.id);
    final current = state.byMod[mod.id];
    final ownPreview = _own(mod);
    if (!forced &&
        current != null &&
        current.set.isCurrentFor(mod.fingerprint, ownPreview: ownPreview)) {
      return current;
    }
    // A new folder per build, so no picture cache shows an old one.
    final out = p.join(modDir, '${DateTime.now().millisecondsSinceEpoch}');
    final modPath = mod.absolutePath;
    final inis = [
      for (final i in mod.iniFiles) p.joinAll([modPath, ...i.split('/')]),
    ];
    final fingerprint = mod.fingerprint;
    try {
      final set = await _buildInIsolate(
        modPath,
        inis,
        out,
        fingerprint,
        ownPreview,
      );
      final dir = Directory(modDir);
      for (final e in dir.listSync().whereType<Directory>()) {
        if (e.path != out) await _delete(e);
      }
      return ModPreviews(out, set);
    } catch (_) {
      // A mod the builder cannot read keeps what it had; its picture is
      // just missing. Remember the attempt so it is not retried each scan.
      await _delete(Directory(out));
      final empty = PreviewSet(
        fingerprint: fingerprint,
        version: previewBuilderVersion,
        builtAt: DateTime.now(),
        ownPreview: ownPreview,
        looks: const [],
      );
      try {
        Directory(out).createSync(recursive: true);
        empty.save(out);
        return ModPreviews(out, empty);
      } on FileSystemException {
        return current;
      }
    }
  }

  static Future<ModPreviews?> _latest(String modDir) async {
    final dir = Directory(modDir);
    if (!dir.existsSync()) return null;
    final builds = dir.listSync().whereType<Directory>().toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    for (final b in builds) {
      final set = PreviewSet.load(b.path);
      if (set != null) return ModPreviews(b.path, set);
    }
    return null;
  }

  static Future<void> _delete(Directory d) async {
    try {
      if (d.existsSync()) await d.delete(recursive: true);
    } on FileSystemException {
      // In use (a picture open somewhere); next sync tries again.
    }
  }
}

/// Top level, so the isolate gets only these arguments.
Future<PreviewSet> _buildInIsolate(
  String modDir,
  List<String> inis,
  String out,
  String? fingerprint,
  bool ownPreview,
) => Isolate.run(
  () => buildPreviews(
    modDir: modDir,
    iniFiles: inis,
    outDir: out,
    fingerprint: fingerprint,
    ownPreview: ownPreview,
  ),
);
