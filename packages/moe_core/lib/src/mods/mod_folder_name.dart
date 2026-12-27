/// Enable/disable by folder name, the 3DMigoto convention.
///
/// 3DMigoto skips any file or folder whose name starts with `DISABLED`
/// (case-insensitive). We write `DISABLED_` and accept the common variants
/// (`disabled `, `DISABLED-`, `Disabled`) when reading.
abstract final class ModFolderName {
  static const disabledPrefix = 'DISABLED_';

  static final _prefix = RegExp(r'^disabled[ _-]?', caseSensitive: false);

  static bool isDisabled(String name) =>
      name.toLowerCase().startsWith('disabled');

  /// The name the folder has when enabled.
  static String enabledName(String name) => name.replaceFirst(_prefix, '');

  /// The name the folder has when disabled. Normalizes old prefixes.
  static String disabledName(String name) =>
      '$disabledPrefix${enabledName(name)}';

  /// Name for the folder in the given state.
  static String forState(String name, {required bool enabled}) =>
      enabled ? enabledName(name) : disabledName(name);
}
