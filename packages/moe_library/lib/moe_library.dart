/// Desktop-side mod library: scanning, journaled enable/disable with undo,
/// installs, Mods folder watching. Uses dart:io.
library;

export 'src/conflicts.dart';
export 'src/duplicates.dart';
export 'src/ids.dart' show newUuid;
export 'src/file_watcher.dart';
export 'src/install/archive_tool.dart';
export 'src/install/install_safety.dart';
export 'src/install/installer.dart';
export 'src/install/unattended.dart';
export 'src/library_mod.dart';
export 'src/library_user_data.dart';
export 'src/mod_classifier.dart';
export 'src/mod_ops.dart';
export 'src/mod_scanner.dart';
export 'src/mods_watcher.dart';
export 'src/profiles.dart';
export 'src/sidecar.dart';
