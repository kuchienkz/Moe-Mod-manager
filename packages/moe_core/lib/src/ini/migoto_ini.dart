/// Minimal reader for 3DMigoto `.ini` files.
///
/// It reads just what the manager needs: sections, `key = value` entries,
/// texture-override hashes (to work out which character a mod replaces) and
/// `[Key*]` sections (hotkeys the mobile remote can show as buttons).
/// It does not evaluate conditions or run anything; [IniSection.lines]
/// keeps every line in order for `VariantWalker`, which does.
final class MigotoIni {
  MigotoIni._(this.sections, this.namespace);

  final List<IniSection> sections;

  /// The name a `namespace = …` line above the first section gives the
  /// file, instead of its path: its variables are `$\namespace\name`.
  final String? namespace;

  static MigotoIni parse(String text) {
    final sections = <IniSection>[];
    IniSection? current;
    String? namespace;
    final lines = text.replaceFirst('﻿', '').split(RegExp(r'\r?\n'));
    // Comments wait here until we know whose they are: the next section's
    // when a header follows, else the current one's.
    final comments = <String>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      if (line.startsWith(';')) {
        final c = line.replaceFirst(RegExp(r'^;+'), '').trim();
        if (c.isNotEmpty) comments.add(c);
        current?.remarks.add(IniLine(c, i + 1));
        continue;
      }

      if (line.startsWith('[') && line.endsWith(']')) {
        current = IniSection(line.substring(1, line.length - 1).trim(), i + 1);
        current.comments.addAll(comments);
        comments.clear();
        sections.add(current);
        continue;
      }

      current?.comments.addAll(comments);
      comments.clear();
      current?.lines.add(IniLine(line, i + 1));
      final eq = line.indexOf('=');
      if (eq <= 0) continue; // Malformed line.
      if (current == null) {
        if (line.substring(0, eq).trim().toLowerCase() == 'namespace') {
          namespace = line.substring(eq + 1).trim();
        }
        continue;
      }
      current.entries.add(
        IniEntry(
          line.substring(0, eq).trim(),
          line.substring(eq + 1).trim(),
          i + 1,
        ),
      );
    }
    return MigotoIni._(sections, namespace);
  }

  /// Lower-case hashes from `[TextureOverride*]` sections.
  Set<String> get textureOverrideHashes => {
    for (final o in textureOverrides) o.hash,
  };

  /// `[TextureOverride*]` sections with a hash.
  List<TextureOverride> get textureOverrides => [
    for (final s in sections)
      if (s.nameLower.startsWith('textureoverride'))
        for (final h in s.valuesOf('hash'))
          TextureOverride(
            section: s.name,
            hash: h.toLowerCase(),
            matchFirstIndex: s.valueOf('match_first_index'),
          ),
  ];

  /// Hotkeys declared in `[Key*]` sections. A Previous/Next pair (two
  /// `cycle` keys walking the same looks in opposite ways) comes back as
  /// one `cycle` key whose [KeyBinding.back] keys are the Previous ones.
  List<KeyBinding> get keyBindings => mergePrevNextKeys(rawKeyBindings);

  /// Every `[Key*]` section as written, in file order, none merged.
  List<KeyBinding> get rawKeyBindings => [
    for (final s in sections)
      if (s.nameLower.startsWith('key') && s.valuesOf('key').isNotEmpty)
        KeyBinding(
          section: s.name,
          keys: s.valuesOf('key'),
          back: s.valuesOf('back'),
          type: s.valueOf('type') ?? 'activate',
          variables: {
            for (final e in s.entries)
              if (e.key.startsWith(r'$'))
                e.key: e.value.split(',').map((v) => v.trim()).toList(),
          },
          notes: s.comments,
          line: s.line,
        ),
  ];
}

/// One `[TextureOverride*]` match.
final class TextureOverride {
  const TextureOverride({
    required this.section,
    required this.hash,
    this.matchFirstIndex,
  });

  final String section;

  /// Lower-case.
  final String hash;

  /// Set when the override targets one part of an index buffer.
  final String? matchFirstIndex;

  /// What two mods must share to replace the same thing. Two overrides of
  /// one index buffer at different `match_first_index` touch different
  /// parts, so they do not clash.
  String get conflictKey =>
      matchFirstIndex == null ? hash : '$hash@$matchFirstIndex';
}

final class IniSection {
  IniSection(this.name, this.line);

  final String name;
  final int line;
  final List<IniEntry> entries = [];

  /// Every non-comment line in order, `if`/`else`/`endif` included.
  final List<IniLine> lines = [];

  /// Comment text (no `;`) just above the header and inside the section.
  final List<String> comments = [];

  /// The comments below the header with their lines, as written (those
  /// just above the next header too).
  final List<IniLine> remarks = [];

  String get nameLower => name.toLowerCase();

  /// Every value for [key] (keys are case-insensitive; some, like `key`,
  /// may repeat).
  List<String> valuesOf(String key) {
    final k = key.toLowerCase();
    return [
      for (final e in entries)
        if (e.key.toLowerCase() == k) e.value,
    ];
  }

  String? valueOf(String key) {
    final values = valuesOf(key);
    return values.isEmpty ? null : values.first;
  }
}

/// One trimmed line of a section, as written.
final class IniLine {
  const IniLine(this.text, this.line);

  final String text;
  final int line;
}

final class IniEntry {
  const IniEntry(this.key, this.value, this.line);

  final String key;
  final String value;
  final int line;
}

/// A `[Key*]` section: what to press and what it changes.
final class KeyBinding {
  const KeyBinding({
    required this.section,
    required this.keys,
    required this.back,
    required this.type,
    required this.variables,
    this.notes = const [],
    this.backSection,
    this.previous,
    this.file,
    this.line,
  });

  /// Section name, e.g. `KeySwapOutfit`. Best label we have.
  final String section;

  /// Raw key specs, e.g. `no_modifiers ctrl VK_F5` or `x`.
  final List<String> keys;

  /// Raw specs for the reverse direction of a `cycle`.
  final List<String> back;

  /// `activate`, `hold`, `toggle` or `cycle`.
  final String type;

  /// Variables the key sets, e.g. `{r'$swapvar': ['0', '1', '2']}`.
  final Map<String, List<String>> variables;

  /// The section's comments, e.g. `Toggle hat on/off`.
  final List<String> notes;

  /// Set when the `back` keys come from a separate Previous section
  /// (e.g. `KeyPrevOutfit`) merged into this one.
  final String? backSection;

  /// The Previous section merged into this one, as written ([backSection]
  /// is its name). Null from PCs older than this field.
  final KeyBinding? previous;

  /// The ini file it is in, relative to the mod folder (`/`-separated).
  final String? file;

  /// Line of the section header in [file], from 1.
  final int? line;

  KeyBinding copyWith({
    List<String>? back,
    String? backSection,
    KeyBinding? previous,
  }) => KeyBinding(
    section: section,
    keys: keys,
    back: back ?? this.back,
    type: type,
    variables: variables,
    notes: notes,
    backSection: backSection ?? this.backSection,
    previous: previous ?? this.previous,
    file: file,
    line: line,
  );

  /// The same key, said to be in [file] (and its [previous] too).
  KeyBinding inFile(String file) => KeyBinding(
    section: section,
    keys: keys,
    back: back,
    type: type,
    variables: variables,
    notes: notes,
    backSection: backSection,
    previous: previous?.inFile(file),
    file: file,
    line: line,
  );

  /// The sections as written: this one, and the Previous one merged into
  /// it as a key of its own.
  List<KeyBinding> get asWritten {
    final prev = previous;
    if (prev == null) return [this];
    // Merging put the Previous keys after this section's own `back` keys.
    final ownBack = back.length >= prev.keys.length
        ? back.sublist(0, back.length - prev.keys.length)
        : back;
    return [
      KeyBinding(
        section: section,
        keys: keys,
        back: ownBack,
        type: type,
        variables: variables,
        notes: notes,
        file: file,
        line: line,
      ),
      prev,
    ];
  }

  Map<String, Object?> toJson() => {
    'section': section,
    'keys': keys,
    'back': back,
    'type': type,
    'variables': variables,
    if (notes.isNotEmpty) 'notes': notes,
    if (backSection != null) 'backSection': backSection,
    if (previous case final p?) 'previous': p.toJson(),
    'file': ?file,
    'line': ?line,
  };

  factory KeyBinding.fromJson(Map<String, Object?> json) => KeyBinding(
    section: json['section']! as String,
    keys: (json['keys']! as List).cast<String>(),
    back: (json['back']! as List).cast<String>(),
    type: json['type']! as String,
    variables: {
      for (final MapEntry(:key, :value)
          in (json['variables']! as Map<String, Object?>).entries)
        key: (value! as List).cast<String>(),
    },
    notes: (json['notes'] as List?)?.cast<String>() ?? const [],
    backSection: json['backSection'] as String?,
    previous: switch (json['previous']) {
      final Map<Object?, Object?> p => KeyBinding.fromJson(
        p.cast<String, Object?>(),
      ),
      _ => null,
    },
    file: json['file'] as String?,
    line: json['line'] as int?,
  );
}

/// One `[Key*]` section as written in a mod's ini files, and how to press
/// it from the merged list the PC knows ([MigotoIni.keyBindings]).
typedef RawKey = ({KeyBinding key, KeyBinding pressAs, bool reverse});

/// The sections of [merged] as written: merged Previous/Next pairs split
/// apart, in the order of their files (as first met) and lines. A
/// Previous section is pressed as its Next key going back.
List<RawKey> rawKeysOf(List<KeyBinding> merged) {
  final all = <RawKey>[
    for (final m in merged)
      for (final k in m.asWritten)
        (key: k, pressAs: m, reverse: identical(k, m.previous)),
  ];
  final fileOrder = <String?, int>{};
  for (final r in all) {
    fileOrder.putIfAbsent(r.key.file, () => fileOrder.length);
  }
  final order = List.generate(all.length, (i) => i)
    ..sort((i, j) {
      final a = all[i].key, b = all[j].key;
      final f = fileOrder[a.file]!.compareTo(fileOrder[b.file]!);
      if (f != 0) return f;
      if ((a.line, b.line) case (final la?, final lb?) when la != lb) {
        return la.compareTo(lb);
      }
      return i.compareTo(j);
    });
  return [for (final i in order) all[i]];
}

final _prevWord = RegExp(r'prev|back|left', caseSensitive: false);
final _nextWord = RegExp(r'next|forward|right', caseSensitive: false);

/// Folds each Previous key into its Next key (see [MigotoIni.keyBindings]).
///
/// Two `cycle` keys pair up when they set the same variables and one walks
/// the other's looks backwards (`0,1,2,3` and `3,2,1,0`, or any rotation of
/// that). With two looks both orders match, so then the names must say
/// which is which (`Prev`/`Next`). The Previous one is the key whose name
/// says so; else the later one in the file.
List<KeyBinding> mergePrevNextKeys(List<KeyBinding> keys) {
  final out = [...keys];
  final used = <int>{};
  for (var i = 0; i < out.length; i++) {
    if (used.contains(i)) continue;
    for (var j = i + 1; j < out.length; j++) {
      if (used.contains(j)) continue;
      final a = out[i], b = out[j];
      if (a.backSection != null || b.backSection != null) continue;
      final looks = _reversedLooks(a, b);
      if (looks == null) continue;
      final aPrev =
          _prevWord.hasMatch(a.section) && !_nextWord.hasMatch(a.section);
      final bPrev =
          _prevWord.hasMatch(b.section) && !_nextWord.hasMatch(b.section);
      if (looks == 2 && aPrev == bPrev) continue;
      final (next, prev, ni, pi) = aPrev && !bPrev
          ? (b, a, j, i)
          : (a, b, i, j);
      out[ni] = next.copyWith(
        back: [...next.back, ...prev.keys],
        backSection: prev.section,
        previous: prev,
      );
      used.add(pi);
      break;
    }
  }
  return [
    for (var i = 0; i < out.length; i++)
      if (!used.contains(i)) out[i],
  ];
}

/// The look count when [b] walks [a]'s looks backwards, else null.
int? _reversedLooks(KeyBinding a, KeyBinding b) {
  if (a.type.toLowerCase() != 'cycle' || b.type.toLowerCase() != 'cycle') {
    return null;
  }
  final names = a.variables.keys.map((k) => k.toLowerCase()).toSet();
  if (names.isEmpty ||
      b.variables.length != names.length ||
      !b.variables.keys.every((k) => names.contains(k.toLowerCase()))) {
    return null;
  }
  final order = names.toList()..sort();
  List<String> looksOf(KeyBinding k) {
    final vars = {
      for (final e in k.variables.entries) e.key.toLowerCase(): e.value,
    };
    final n = vars.values.fold(0, (m, v) => v.length > m ? v.length : m);
    return [
      for (var i = 0; i < n; i++)
        [
          for (final name in order)
            if (vars[name]!.isEmpty)
              ''
            else
              vars[name]![i < vars[name]!.length ? i : vars[name]!.length - 1],
        ].join(','),
    ];
  }

  final la = looksOf(a), lb = looksOf(b).reversed.toList();
  final n = la.length;
  if (n < 2 || lb.length != n || la.toSet().length != n) return null;
  for (var shift = 0; shift < n; shift++) {
    var same = true;
    for (var k = 0; k < n && same; k++) {
      same = la[k] == lb[(k + shift) % n];
    }
    if (same) return n;
  }
  return null;
}
