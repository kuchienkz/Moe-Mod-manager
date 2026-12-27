import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:moe_core/moe_core.dart';
import 'package:path/path.dart' as p;

import 'image.dart';
import 'mesh.dart';
import 'png.dart';
import 'render.dart';

/// Bump when the pictures would come out different, so old ones are
/// rebuilt.
const previewBuilderVersion = 3;

/// What a look changes, in short.
enum LookKind {
  /// Parts appear.
  on,

  /// Parts go away.
  off,

  /// Same parts, other textures.
  retexture,

  /// Some parts swapped for others.
  swap,

  /// The key's look when nothing was pressed: the parts its other looks
  /// change, as they are by default.
  base;

  static LookKind of(List<DrawChange> changes) {
    final kinds = changes.map((c) => c.kind).toSet();
    if (kinds.length == 1) {
      return switch (kinds.single) {
        DrawChangeKind.shown => on,
        DrawChangeKind.hidden => off,
        DrawChangeKind.changed => retexture,
      };
    }
    return swap;
  }
}

/// One hotkey look and its picture.
final class PreviewLook {
  const PreviewLook({
    required this.ini,
    required this.keySection,
    required this.index,
    required this.label,
    required this.keyLabel,
    required this.sets,
    required this.context,
    required this.kind,
    this.file,
  });

  /// Ini path relative to the mod folder, `/`-separated.
  final String ini;
  final String keySection;

  /// Position in the key's value list.
  final int index;

  /// Readable name, e.g. `Toggle shoes: 0`.
  final String label;

  /// Key to press, e.g. `Ctrl+Down`; null if it has no keyboard key.
  final String? keyLabel;
  final Map<String, double> sets;
  final Map<String, double> context;
  final LookKind kind;

  bool get isDefault => kind == LookKind.base;

  /// Picture file name in the preview folder; null when it could not be
  /// drawn (a texture-only change of the game's own mesh, say).
  final String? file;

  Map<String, Object?> toJson() => {
    'ini': ini,
    'key': keySection,
    'index': index,
    'label': label,
    'keyLabel': keyLabel,
    'sets': sets,
    'context': context,
    'kind': kind.name,
    'file': file,
  };

  factory PreviewLook.fromJson(Map<String, Object?> j) => PreviewLook(
    ini: j['ini']! as String,
    keySection: j['key']! as String,
    index: j['index']! as int,
    label: j['label']! as String,
    keyLabel: j['keyLabel'] as String?,
    sets: _numMap(j['sets']),
    context: _numMap(j['context']),
    kind: LookKind.values.byName(j['kind']! as String),
    file: j['file'] as String?,
  );
}

Map<String, double> _numMap(Object? o) => {
  for (final MapEntry(:key, :value) in (o as Map? ?? const {}).entries)
    key as String: (value as num).toDouble(),
};

/// The pictures built for one mod, as kept in `previews.json`.
final class PreviewSet {
  const PreviewSet({
    required this.fingerprint,
    required this.version,
    required this.builtAt,
    required this.looks,
    this.base,
    this.ownPreview = false,
  });

  static const manifestName = 'previews.json';

  /// The mod's files when built; a different one means rebuild.
  final String? fingerprint;
  final int version;
  final DateTime builtAt;

  /// The whole body with random key values, or null if nothing could be
  /// drawn or the mod has its own preview.
  final String? base;
  final List<PreviewLook> looks;

  /// Built while the mod had its own preview image (so no [base]).
  final bool ownPreview;

  /// Up to date for a mod with these files and preview state.
  bool isCurrentFor(String? fingerprint, {bool ownPreview = false}) =>
      version == previewBuilderVersion &&
      this.fingerprint == fingerprint &&
      this.ownPreview == ownPreview;

  Map<String, Object?> toJson() => {
    'fingerprint': fingerprint,
    'version': version,
    'builtAt': builtAt.toIso8601String(),
    'base': base,
    if (ownPreview) 'ownPreview': true,
    'looks': [for (final l in looks) l.toJson()],
  };

  factory PreviewSet.fromJson(Map<String, Object?> j) => PreviewSet(
    fingerprint: j['fingerprint'] as String?,
    version: j['version']! as int,
    builtAt: DateTime.parse(j['builtAt']! as String),
    base: j['base'] as String?,
    ownPreview: (j['ownPreview'] as bool?) ?? false,
    looks: [
      for (final l in j['looks']! as List)
        PreviewLook.fromJson((l as Map).cast<String, Object?>()),
    ],
  );

  /// Writes `previews.json` into [dir].
  void save(String dir) => File(p.join(dir, manifestName))
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(toJson()));

  /// Reads `previews.json` in [dir]; null if missing or unreadable.
  static PreviewSet? load(String dir) {
    try {
      final f = File(p.join(dir, manifestName));
      if (!f.existsSync()) return null;
      return PreviewSet.fromJson(
        (jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>(),
      );
    } on Object {
      return null;
    }
  }
}

/// Builds the pictures of one mod into [outDir]: `base.png` (whole body),
/// `look_<n>.png` per hotkey look, and `previews.json`. Old pictures in
/// [outDir] are removed first. Blocking: run it in an isolate.
///
/// The whole-body picture takes a random value for every key ([random];
/// each build rolls again), so the card shows one of the mod's looks. It is
/// skipped when the mod has its own preview ([ownPreview]): that one wins.
///
/// Each look shows only what it changes, in colour, with the rest of the
/// model pale behind it. A look that only removes parts shows them as
/// they were.
PreviewSet buildPreviews({
  required String modDir,
  required List<String> iniFiles,
  required String outDir,
  String? fingerprint,
  bool ownPreview = false,
  Random? random,
  int size = 512,
  int textureSize = 512,
}) {
  random ??= Random();
  final out = Directory(outDir);
  if (out.existsSync()) out.deleteSync(recursive: true);
  out.createSync(recursive: true);

  final inis = <_Ini>[];
  for (final path in iniFiles) {
    final text = File(path).readAsStringSync();
    final walker = VariantWalker(MigotoIni.parse(text));
    inis.add(
      _Ini(
        p.relative(path, from: modDir).replaceAll(r'\', '/'),
        walker,
        MeshLoader(walker, p.dirname(path), textureSize: textureSize),
      ),
    );
  }

  final baseMeshes = <_Ini, List<(DrawCall, MeshPiece)>>{
    for (final ini in inis)
      ini: [
        for (final d in ini.walker.frame(const {}).draws)
          if (ini.loader.load(d) case final m?) (d, m),
      ],
  };
  final all = [for (final l in baseMeshes.values) ...l.map((e) => e.$2)];
  final view = View.auto(all);

  String? base;
  if (!ownPreview && all.isNotEmpty) {
    final items = <RenderItem>[];
    for (final ini in inis) {
      for (final (_, m) in _randomLook(ini, random) ?? baseMeshes[ini]!) {
        items.add(RenderItem(m, Look.full));
      }
    }
    base = 'base.png';
    _write(outDir, base, render(items, size: size, view: view));
  }

  final looks = <PreviewLook>[];
  for (final ini in inis) {
    final variants = ini.walker.variants();
    // Per key: its default look, showing what its other looks change.
    final byKey = <String, List<KeyVariant>>{};
    for (final v in variants) {
      if (v.changes.isEmpty) continue;
      (byKey[v.binding.section] ??= []).add(v);
    }
    for (final vs in byKey.values) {
      final binding = vs.first.binding;
      final changed = {
        for (final v in vs)
          for (final c in v.changes) (c.before ?? c.draw).identity,
      };
      final items = <RenderItem>[
        for (final (d, m) in baseMeshes[ini]!)
          if (changed.contains(d.identity)) RenderItem(m, Look.full),
      ];
      // Nothing in colour when the looks only add parts: the model, pale.
      for (final (d, m) in baseMeshes[ini]!) {
        if (!changed.contains(d.identity)) {
          items.add(RenderItem(m, Look.ghost));
        }
      }
      for (final other in inis) {
        if (other == ini) continue;
        for (final (_, m) in baseMeshes[other]!) {
          items.add(RenderItem(m, Look.ghost));
        }
      }
      String? file;
      if (items.isNotEmpty) {
        file = 'look_${looks.length}.png';
        _write(outDir, file, render(items, size: size, view: view));
      }
      looks.add(
        PreviewLook(
          ini: ini.relPath,
          keySection: binding.section,
          index: binding.lookIndexOf(ini.walker.defaults),
          label: '${binding.label}: default',
          keyLabel: binding.keySpec()?.label,
          sets: const {},
          context: const {},
          kind: LookKind.base,
          file: file,
        ),
      );
    }
    for (final v in variants) {
      if (v.changes.isEmpty) continue;
      // In colour: what the look adds or retextures; parts that only go
      // away are shown as they were.
      final adds = [
        for (final c in v.changes)
          if (c.kind != DrawChangeKind.hidden) c.draw,
      ];
      final focus = adds.isNotEmpty
          ? adds
          : [for (final c in v.changes) c.draw];
      final focusIds = {for (final d in focus) d.identity};
      final items = <RenderItem>[
        for (final d in focus)
          if (ini.loader.load(d) case final m?) RenderItem(m, Look.full),
      ];
      String? file;
      if (items.isNotEmpty) {
        // The rest of this look, pale: other inis as by default, this one
        // as the look draws it.
        for (final other in inis) {
          if (other == ini) continue;
          for (final (_, m) in baseMeshes[other]!) {
            items.add(RenderItem(m, Look.ghost));
          }
        }
        for (final d in v.after.draws) {
          if (focusIds.contains(d.identity)) continue;
          if (ini.loader.load(d) case final m?) {
            items.add(RenderItem(m, Look.ghost));
          }
        }
        file = 'look_${looks.length}.png';
        _write(outDir, file, render(items, size: size, view: view));
      }
      final valueText = v.sets.values.map(_num).join(', ');
      looks.add(
        PreviewLook(
          ini: ini.relPath,
          keySection: v.binding.section,
          index: v.index,
          label: '${v.binding.label}: $valueText',
          keyLabel: v.binding.keySpec()?.label,
          sets: v.sets,
          context: v.context,
          kind: LookKind.of(v.changes),
          file: file,
        ),
      );
    }
  }

  final set = PreviewSet(
    fingerprint: fingerprint,
    version: previewBuilderVersion,
    builtAt: DateTime.now(),
    ownPreview: ownPreview,
    base: base,
    looks: looks,
  );
  File(
    p.join(outDir, PreviewSet.manifestName),
  ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(set.toJson()));
  return set;
}

/// The meshes of [ini] with a random value for each key (and the keys'
/// `run` lists, which work out what to draw). A few tries; null when no
/// roll draws anything (then the default look is used).
List<(DrawCall, MeshPiece)>? _randomLook(_Ini ini, Random random) {
  final bindings = [
    for (final b in ini.walker.ini.keyBindings)
      if (b.variables.isNotEmpty) b,
  ];
  if (bindings.isEmpty) return null;
  for (var attempt = 0; attempt < 4; attempt++) {
    final values = <String, double>{};
    final runs = <String>[];
    for (final b in bindings) {
      final count = b.variables.values.fold(
        0,
        (m, v) => v.length > m ? v.length : m,
      );
      final i = random.nextInt(count);
      b.variables.forEach((name, list) {
        final d = double.tryParse(list[i < list.length ? i : list.length - 1]);
        if (d != null) values[name.toLowerCase()] = d;
      });
      final section = ini.walker.ini.sections
          .where((s) => s.name == b.section)
          .firstOrNull;
      runs.addAll(section?.valuesOf('run') ?? const []);
    }
    final meshes = [
      for (final d in ini.walker.frame(values, runs: runs).draws)
        if (ini.loader.load(d) case final m?) (d, m),
    ];
    if (meshes.isNotEmpty) return meshes;
  }
  return null;
}

String _num(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

void _write(String dir, String name, RgbaImage img) =>
    File(p.join(dir, name)).writeAsBytesSync(encodePng(img));

final class _Ini {
  _Ini(this.relPath, this.walker, this.loader);
  final String relPath;
  final VariantWalker walker;
  final MeshLoader loader;
}
