import 'package:moe_core/moe_core.dart';

import 'duplicates.dart' show modFingerprint;

/// Where a mod's character came from, strongest first.
enum CharacterSource {
  /// The user picked it.
  user,

  /// A folder above the mod is named after the character.
  container,

  /// The mod's own folder name.
  folder,

  /// Ini file or section names.
  ini,

  /// Hashes shared with mods already sorted.
  hashes,
}

/// One mod as the desktop sees it on disk. [toSummary] gives the shape that
/// is synced to the phone.
final class LibraryMod {
  const LibraryMod({
    required this.id,
    required this.gameId,
    required this.folderName,
    required this.relativePath,
    required this.absolutePath,
    required this.iniFiles,
    required this.hashes,
    required this.keyBindings,
    this.overrideSections = const [],
    this.conflictKeys = const {},
    this.groupRelativePath,
    this.groupEnabled = true,
    this.previewPath,
    this.previewGenerated = false,
    this.fingerprint,
    this.characterId,
    this.characterSource,
    this.source,
    this.rev = 0,
  });

  /// Stable id from the `.mmm.json` sidecar.
  final String id;
  final String gameId;

  /// Folder name on disk now, including any `DISABLED_` prefix.
  final String folderName;

  /// Path under the Mods folder, `/`-separated.
  final String relativePath;
  final String absolutePath;

  /// Container folder this mod sits in, `/`-separated. Null if directly in
  /// the Mods folder.
  final String? groupRelativePath;

  /// False if a container folder above is disabled. 3DMigoto then skips
  /// the mod whatever its own name says.
  final bool groupEnabled;

  /// Ini files 3DMigoto would load, relative to the mod folder.
  final List<String> iniFiles;

  /// Texture override hashes from those ini files.
  final Set<String> hashes;

  /// `[TextureOverride*]` section names, for sorting by name.
  final List<String> overrideSections;

  /// What this mod replaces: hash, or hash@match_first_index. Two active
  /// mods sharing a key clash.
  final Set<String> conflictKeys;

  final List<KeyBinding> keyBindings;

  /// Absolute path of `preview.png` (or jpg/webp/gif), if any.
  final String? previewPath;

  /// [previewPath] is a picture the app built and saved there (marked in
  /// the sidecar), not one from the author or the user.
  final bool previewGenerated;

  /// Content id from file names, sizes and ini text ([modFingerprint]).
  /// Equal fingerprints mean the same files.
  final String? fingerprint;

  /// Character the mod is for, if known.
  final String? characterId;

  /// Why; [CharacterSource.user] also when the user says it has none.
  final CharacterSource? characterSource;

  /// Where the mod was installed from (sidecar `source`), if known.
  final SourceLink? source;

  /// Library revision at which this mod last changed.
  final int rev;

  /// Display name: folder name without the disabled prefix.
  String get name => ModFolderName.enabledName(folderName);

  /// Own switch: the folder is not `DISABLED_`.
  bool get enabled => !ModFolderName.isDisabled(folderName);

  /// Will 3DMigoto load it?
  bool get active => enabled && groupEnabled;

  LibraryMod copyWith({
    int? rev,
    String? folderName,
    String? relativePath,
    String? absolutePath,
    String? previewPath,
    String? Function()? characterId,
    CharacterSource? Function()? characterSource,
    SourceLink? Function()? source,
  }) => LibraryMod(
    id: id,
    gameId: gameId,
    folderName: folderName ?? this.folderName,
    relativePath: relativePath ?? this.relativePath,
    absolutePath: absolutePath ?? this.absolutePath,
    iniFiles: iniFiles,
    hashes: hashes,
    overrideSections: overrideSections,
    conflictKeys: conflictKeys,
    keyBindings: keyBindings,
    groupRelativePath: groupRelativePath,
    groupEnabled: groupEnabled,
    previewPath: previewPath ?? this.previewPath,
    previewGenerated: previewGenerated,
    fingerprint: fingerprint,
    characterId: characterId != null ? characterId() : this.characterId,
    characterSource: characterSource != null
        ? characterSource()
        : this.characterSource,
    source: source != null ? source() : this.source,
    rev: rev ?? this.rev,
  );

  /// True if anything the user can see differs from [other].
  bool sameContentAs(LibraryMod other) =>
      id == other.id &&
      folderName == other.folderName &&
      relativePath == other.relativePath &&
      groupEnabled == other.groupEnabled &&
      previewPath == other.previewPath &&
      previewGenerated == other.previewGenerated &&
      fingerprint == other.fingerprint &&
      characterId == other.characterId &&
      source == other.source &&
      iniFiles.length == other.iniFiles.length &&
      iniFiles.every(other.iniFiles.contains) &&
      conflictKeys.length == other.conflictKeys.length &&
      conflictKeys.containsAll(other.conflictKeys) &&
      keyBindings.length == other.keyBindings.length;

  ModSummary toSummary({
    bool hasUpdate = false,
    bool builtPreview = false,
    Map<String, int> keyState = const {},
    List<LookSummary> looks = const [],
    int? looksStamp,
    ModMenu? menu,
    Map<String, double> menuState = const {},
    int? menuStamp,
  }) => ModSummary(
    id: id,
    gameId: gameId,
    name: name,
    relativePath: relativePath,
    enabled: enabled,
    active: active,
    rev: rev,
    groupPath: groupRelativePath,
    characterId: characterId,
    characterPicked: characterSource == CharacterSource.user,
    keyBindings: keyBindings,
    hasPreview: previewPath != null || builtPreview,
    source: source,
    hasUpdate: hasUpdate,
    keyState: keyState,
    looks: looks,
    looksStamp: looksStamp,
    menu: menu,
    menuState: menuState,
    menuStamp: menuStamp,
  );
}
