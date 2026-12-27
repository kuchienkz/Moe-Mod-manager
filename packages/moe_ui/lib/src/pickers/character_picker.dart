import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';

import '../icons/moe_icons.dart';
import 'new_character_dialog.dart';
import 'tile_picker.dart';

/// Result of [showCharacterPicker]: go back to automatic sorting.
const pickAutomatic = '#auto';

/// Lets the user pick a character for the mod called [modName], which has
/// [current] now. Returns a character id, [unassignedOverride] ("no
/// character"), [pickAutomatic], or null if cancelled.
///
/// [byUser]: what it has now was picked by the user, also "no character".
/// [detected] is the character automatic sorting gives it, unless
/// [knowsDetected] is false. [picture] shows one of a character's mods, if
/// one has a picture. [add] adds a character made with "New character…" to
/// the list; its id is then the answer. Without it, none can be made.
/// [sheet]: see [TilePicker.sheet].
Future<String?> showCharacterPicker(
  BuildContext context, {
  required GameDefinition game,
  required String modName,
  required String? current,
  required bool byUser,
  AddCharacter? add,
  String? detected,
  bool knowsDetected = true,
  WidgetBuilder? Function(String characterId)? picture,
  bool sheet = false,
}) => showTilePicker(
  context,
  TilePicker<String>(
    sheet: sheet,
    title: 'Character for $modName',
    hint: 'Search characters',
    nothing: 'No character with that name.',
    marked: byUser,
    tiles: [
      for (final c in charactersByName(game))
        PickTile(
          value: c.id,
          name: c.name,
          terms: c.allNames,
          picture: picture?.call(c.id),
          selected: c.id == current,
        ),
    ],
    choices: [
      PickChoice(
        value: pickAutomatic,
        title: 'Detect automatically',
        text: !knowsDetected
            ? 'From its folder and files.'
            : 'From its folder and files: '
                  '${detected == null ? 'no character found' : game.characterName(detected)}',
        selected: !byUser,
      ),
      PickChoice(
        value: unassignedOverride,
        title: 'No character',
        text: 'For menus, maps and sounds. Goes under Other.',
        selected: byUser && current == null,
      ),
    ],
    actions: [
      if (add != null)
        PickAction(
          icon: MoeIcons.characterAdd,
          label: 'New character…',
          onPressed: (context, name) async => (await showNewCharacterDialog(
            context,
            game: game,
            helper: 'Mods with this name are sorted under it.',
            name: name,
            add: add,
          ))?.id,
        ),
    ],
  ),
);

/// [game]'s characters from A to Z.
List<GameCharacter> charactersByName(GameDefinition game) =>
    [...game.characters]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
