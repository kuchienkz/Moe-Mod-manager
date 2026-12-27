import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';
import 'package:moe_core/moe_core.dart';

/// What [pickInstallFolder] returns: a folder under Mods, or null for "let
/// the PC pick", and the name of a character to add on the PC.
typedef InstallPlace = ({String? folder, String? newCharacter});

/// Folders a mod can go in: the top (''), every folder that holds mods
/// now (and the folders above them), and the shared list. Case ignored;
/// sorted.
List<String> folderChoices(Iterable<ModSummary> mods, Iterable<String> shared) {
  final byKey = <String, String>{'': ''};
  void add(String f) => byKey.putIfAbsent(f.toLowerCase(), () => f);
  for (final m in mods) {
    final g = m.groupPath;
    if (g == null || g.isEmpty) continue;
    for (var i = g.indexOf('/'); i >= 0; i = g.indexOf('/', i + 1)) {
      add(g.substring(0, i));
    }
    add(g);
  }
  shared.forEach(add);
  return byKey.values.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

/// Asks where under Mods the PC should put the mod called [modName]: a
/// character's folder, another one from [folderChoices], a new one, or the
/// PC's pick. [game] holds the PC's characters; with [canAddCharacter], a
/// new one can be made. Null: cancelled.
Future<InstallPlace?> pickInstallFolder(
  BuildContext context, {
  required String modName,
  required List<ModSummary> mods,
  required GameDefinition game,
  required bool canAddCharacter,
  WidgetBuilder? Function(String characterId)? picture,
}) async {
  final place = await showPlacePicker(
    context,
    modName: modName,
    game: game,
    folders: folderChoices(mods, MasterFolders.bundled(game).paths),
    modFolders: [for (final m in mods) m.groupPath],
    picture: picture,
    letPcPick: true,
    canAddCharacter: canAddCharacter,
    sheet: true,
  );
  return place == null
      ? null
      : (folder: place.folder, newCharacter: place.made?.name);
}
