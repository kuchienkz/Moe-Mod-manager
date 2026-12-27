import 'package:flutter/services.dart';
import 'package:moe_core/moe_core.dart';

/// Loads the bundled game files into [BuiltinGames]. Call in `main`,
/// after the Flutter binding is up and before `runApp`.
Future<void> loadGames() => BuiltinGames.load(
  (path) => rootBundle.loadString('packages/moe_core/$path'),
);
