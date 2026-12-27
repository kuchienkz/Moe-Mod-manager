import '../ini/migoto_ini.dart';
import '../menu/mod_menu.dart';
import 'source_link.dart';

/// What the desktop knows about one mod, in the shape it is synced to mobile.
///
/// [id] is stable across renames: it comes from the `.mmm.json` sidecar the
/// desktop writes in each mod folder, never from the folder path.
final class ModSummary {
  const ModSummary({
    required this.id,
    required this.gameId,
    required this.name,
    required this.relativePath,
    required this.enabled,
    bool? active,
    required this.rev,
    this.groupPath,
    this.category,
    this.characterId,
    this.characterPicked = false,
    this.keyBindings = const [],
    this.hasPreview = false,
    this.source,
    this.hasUpdate = false,
    this.keyState = const {},
    this.looks = const [],
    this.looksStamp,
    this.menu,
    this.menuState = const {},
    this.menuStamp,
  }) : active = active ?? enabled;

  final String id;
  final String gameId;

  /// Display name (folder name without the disabled prefix, unless renamed).
  final String name;

  /// Path under the game's Mods folder, as it is on disk now.
  final String relativePath;

  /// The mod's own switch (folder not `DISABLED`).
  final bool enabled;

  /// Whether 3DMigoto loads it: [enabled] and no disabled folder above.
  final bool active;

  /// Folder holding the mod, `/`-separated; null at the top.
  final String? groupPath;

  /// Desktop state revision at which this mod last changed. Used to detect
  /// conflicts for deferred commands.
  final int rev;

  final String? category;

  /// Character the mod is for (a [GameCharacter] id), if known.
  final String? characterId;

  /// The user chose [characterId], or that there is none; else the PC
  /// worked it out. An older PC does not say.
  final bool characterPicked;
  final List<KeyBinding> keyBindings;
  final bool hasPreview;

  /// The mod page it was installed from, if known.
  final SourceLink? source;

  /// The PC found a newer version on [source].
  final bool hasUpdate;

  /// The look each `[Key*]` section is on (section name to position in its
  /// value lists; -1: none matches), where the PC knows it.
  final Map<String, int> keyState;

  /// Pictures the PC built of the key looks.
  final List<LookSummary> looks;

  /// When [looks] were built (ms since epoch); a new one means new
  /// pictures.
  final int? looksStamp;

  /// The menu the mod draws in the game, if it has one the PC can read.
  final ModMenu? menu;

  /// What each item of [menu] is set to ([MenuItem.id] to value).
  final Map<String, double> menuState;

  /// Changes when the pictures of [menu] do.
  final int? menuStamp;

  /// The look picture of [section] at [index], if built. -1 (or a look
  /// without its own picture) gives the key's default picture.
  LookSummary? lookOf(String section, int index) {
    final s = section.toLowerCase();
    LookSummary? base;
    for (final l in looks) {
      if (l.section.toLowerCase() != s) continue;
      if (l.index == index) return l;
      if (l.isDefault) base = l;
    }
    return base;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'gameId': gameId,
    'name': name,
    'relativePath': relativePath,
    'enabled': enabled,
    'active': active,
    'rev': rev,
    'groupPath': groupPath,
    'category': category,
    'characterId': characterId,
    if (characterPicked) 'characterPicked': true,
    'keyBindings': [for (final k in keyBindings) k.toJson()],
    'hasPreview': hasPreview,
    if (source case final s?) 'source': s.toJson(),
    if (hasUpdate) 'hasUpdate': true,
    if (keyState.isNotEmpty) 'keyState': keyState,
    if (looks.isNotEmpty) 'looks': [for (final l in looks) l.toJson()],
    'looksStamp': ?looksStamp,
    if (menu case final m?) 'menu': m.toJson(),
    if (menuState.isNotEmpty) 'menuState': menuState,
    'menuStamp': ?menuStamp,
  };

  factory ModSummary.fromJson(Map<String, Object?> json) => ModSummary(
    id: json['id']! as String,
    gameId: json['gameId']! as String,
    name: json['name']! as String,
    relativePath: json['relativePath']! as String,
    enabled: json['enabled']! as bool,
    active: json['active'] as bool?,
    rev: json['rev']! as int,
    groupPath: json['groupPath'] as String?,
    category: json['category'] as String?,
    characterId: json['characterId'] as String?,
    characterPicked: (json['characterPicked'] as bool?) ?? false,
    keyBindings: [
      for (final k in (json['keyBindings'] as List?) ?? const [])
        KeyBinding.fromJson(k as Map<String, Object?>),
    ],
    hasPreview: (json['hasPreview'] as bool?) ?? false,
    source: SourceLink.fromJson(json['source']),
    hasUpdate: (json['hasUpdate'] as bool?) ?? false,
    keyState: {
      for (final MapEntry(:key, :value)
          in ((json['keyState'] as Map?) ?? const {}).entries)
        key as String: value as int,
    },
    looks: [
      for (final l in (json['looks'] as List?) ?? const [])
        LookSummary.fromJson((l as Map).cast<String, Object?>()),
    ],
    looksStamp: json['looksStamp'] as int?,
    menu: switch (json['menu']) {
      final Map<Object?, Object?> m => ModMenu.fromJson(
        m.cast<String, Object?>(),
      ),
      _ => null,
    },
    menuState: {
      for (final MapEntry(:key, :value)
          in ((json['menuState'] as Map?) ?? const {}).entries)
        key as String: (value as num).toDouble(),
    },
    menuStamp: json['menuStamp'] as int?,
  );
}

/// One built picture of a key look, as the phone sees it. Fetched from
/// the PC with the section and index.
final class LookSummary {
  const LookSummary({
    required this.section,
    required this.index,
    this.isDefault = false,
  });

  /// The `[Key*]` section.
  final String section;

  /// Position in the key's value lists; -1 for a default look that is not
  /// in them (a `toggle` when off).
  final int index;

  /// The key's look when nothing was pressed.
  final bool isDefault;

  Map<String, Object?> toJson() => {
    'section': section,
    'index': index,
    if (isDefault) 'default': true,
  };

  factory LookSummary.fromJson(Map<String, Object?> json) => LookSummary(
    section: json['section']! as String,
    index: json['index']! as int,
    isDefault: (json['default'] as bool?) ?? false,
  );
}
