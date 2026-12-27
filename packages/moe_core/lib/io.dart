/// Loads the shipped game files from disk, for tests and command-line
/// tools. The apps read them as assets instead (`loadGames` in moe_ui).
library;

import 'dart:io';

import 'moe_core.dart';

/// Finds `packages/moe_core` from the current folder upwards and loads the
/// game files into [BuiltinGames].
Future<void> loadGamesFromDisk() async {
  for (var dir = Directory.current.absolute; ; dir = dir.parent) {
    final core = '${dir.path}/packages/moe_core';
    if (Directory('$core/games').existsSync()) {
      return BuiltinGames.load((path) => File('$core/$path').readAsString());
    }
    if (dir.parent.path == dir.path) {
      throw StateError('Run this from inside the Moe Mod Manager repository.');
    }
  }
}
