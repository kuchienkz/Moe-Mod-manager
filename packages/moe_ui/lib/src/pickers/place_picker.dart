import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';

import '../icons/moe_icons.dart';
import 'character_picker.dart';
import 'new_character_dialog.dart';
import 'tile_picker.dart';

/// A folder under Mods ('' is the top; null: "let the PC pick"), and the
/// character to add with it, if it was made in the picker.
typedef ModPlace = ({String? folder, GameCharacter? made});

String folderLabel(String folder) =>
    folder.isEmpty ? 'Mods folder (top)' : folder.replaceAll('/', ' / ');

/// The folders mods are in ([modFolders], one per mod, null at the top) and
/// those above them, in lower case.
Set<String> foldersInUse(Iterable<String?> modFolders) => {
  for (final g in modFolders)
    if (g != null && g.isNotEmpty) ...{
      for (var i = g.indexOf('/'); i >= 0; i = g.indexOf('/', i + 1))
        g.substring(0, i).toLowerCase(),
      g.toLowerCase(),
    },
};

/// Lets the user pick where a mod goes: a tile per character, for its
/// folder ([characterFolders]), then the rest of [folders]. [current] is
/// the folder now. [modFolders] has the folder of each mod there is.
/// [letPcPick] also offers that; [canAddCharacter], to make a new one.
/// [sheet]: see [TilePicker.sheet]. Null if cancelled.
Future<ModPlace?> showPlacePicker(
  BuildContext context, {
  required String modName,
  required GameDefinition game,
  required List<String> folders,
  required List<String?> modFolders,
  String? current,
  WidgetBuilder? Function(String characterId)? picture,
  bool letPcPick = false,
  bool canAddCharacter = true,
  bool sheet = false,
}) {
  final matcher = CharacterMatcher(game.characters);
  final homes = characterFolders(game, folders, modFolders);
  final taken = {for (final f in homes.values) f.toLowerCase()};
  final used = foldersInUse(modFolders);
  bool isNew(String f) => !used.contains(f.toLowerCase());
  bool selected(String f) => f.toLowerCase() == current?.toLowerCase();
  // The shared folder of a character whose mods are kept elsewhere.
  final spare = {
    for (final c in game.characters)
      MasterFolders.characterFolder(c.name).toLowerCase(),
  };
  bool hidden(String f) =>
      f.isEmpty ||
      taken.contains(f.toLowerCase()) ||
      (isNew(f) && !selected(f) && spare.contains(f.toLowerCase()));

  /// Under the tile's name. The small tiles of a sheet leave out what goes
  /// without saying.
  String? detail(String f, {GameCharacter? of}) {
    if (sheet) {
      if (of != null) {
        final usual = MasterFolders.characterFolder(of.name).toLowerCase();
        return f.toLowerCase() == usual ? null : folderLabel(f);
      }
      final up = f.lastIndexOf('/');
      return up < 0 ? null : folderLabel(f.substring(0, up));
    }
    if (isNew(f)) return '${folderLabel(f)} · new';
    return of == null && !f.contains('/') ? null : folderLabel(f);
  }

  return showTilePicker(
    context,
    TilePicker<ModPlace>(
      sheet: sheet,
      title: modName.isEmpty ? 'Put it in' : 'Put $modName in',
      hint: 'Search characters and folders',
      nothing: 'No character or folder with that name.',
      first: letPcPick
          ? const PickChoice(
              value: (folder: null, made: null),
              title: 'Let the PC pick',
              text: 'From the mod\'s files.',
              selected: false,
            )
          : null,
      tiles: [
        for (final c in charactersByName(game))
          PickTile(
            value: (folder: homes[c.id]!, made: null),
            name: c.name,
            detail: detail(homes[c.id]!, of: c),
            terms: c.allNames,
            picture: picture?.call(c.id),
            selected: selected(homes[c.id]!),
          ),
      ],
      moreTitle: 'Other folders',
      more: [
        for (final f in folders)
          if (!hidden(f))
            PickTile(
              value: (folder: f, made: null),
              name: f.split('/').last,
              detail: detail(f),
              // By its character too, but not by "Characters": nearly all
              // are in there.
              terms: [
                for (final s in f.split('/'))
                  if (s != MasterFolders.charactersFolder || s == f) s,
                if (matcher.folderCharacter(f) case final id?)
                  ...?game.characterById(id)?.allNames,
              ],
              icon: MoeIcons.folder,
              selected: selected(f),
            ),
      ],
      choices: [
        PickChoice(
          value: (folder: '', made: null),
          title: folderLabel(''),
          text: 'Next to the folders, not in one.',
          selected: current?.isEmpty ?? false,
        ),
      ],
      actions: [
        if (canAddCharacter)
          PickAction(
            icon: MoeIcons.characterAdd,
            label: 'New character…',
            onPressed: (context, name) async {
              final c = await showNewCharacterDialog(
                context,
                game: game,
                helper:
                    'Added when the mod goes in. Mods with this name are '
                    'sorted under it.',
                name: _withoutCharacters(name),
              );
              return c == null
                  ? null
                  : (folder: MasterFolders.characterFolder(c.name), made: c);
            },
          ),
        PickAction(
          icon: MoeIcons.folderAdd,
          label: 'New folder…',
          onPressed: (context, name) async {
            final path = await showDialog<String>(
              context: context,
              builder: (_) => _NewFolderDialog(
                start: name.isNotEmpty
                    ? name
                    : current == null || current.isEmpty
                    ? ''
                    : '$current/',
              ),
            );
            return path == null ? null : (folder: path, made: null);
          },
        ),
      ],
    ),
  );
}

/// `Foo` from a typed `Characters/Foo`: they mean the same.
String _withoutCharacters(String name) {
  const prefix = '${MasterFolders.charactersFolder}/';
  return name.toLowerCase().startsWith(prefix.toLowerCase())
      ? name.substring(prefix.length)
      : name;
}

/// The folder of each of [game]'s characters, by id: of those in [folders]
/// named after it, the one with most of its mods, else its shared one
/// (`Characters/<Name>`).
Map<String, String> characterFolders(
  GameDefinition game,
  Iterable<String> folders,
  Iterable<String?> modFolders,
) {
  final matcher = CharacterMatcher(game.characters);
  final mods = <String, int>{};
  for (final g in modFolders) {
    if (g != null) {
      mods.update(g.toLowerCase(), (n) => n + 1, ifAbsent: () => 1);
    }
  }
  final best = <String, ({String folder, int mods})>{};
  for (final f in folders) {
    final id = matcher.folderCharacter(f);
    if (id == null) continue;
    final n = mods[f.toLowerCase()] ?? 0;
    if (n > (best[id]?.mods ?? 0)) best[id] = (folder: f, mods: n);
  }
  final spelled = {for (final f in folders) f.toLowerCase(): f};
  return {
    for (final c in game.characters)
      c.id:
          best[c.id]?.folder ??
          spelled[MasterFolders.characterFolder(c.name).toLowerCase()] ??
          MasterFolders.characterFolder(c.name),
  };
}

/// Asks for a folder path inside the Mods folder; pops it, cleaned.
class _NewFolderDialog extends StatefulWidget {
  const _NewFolderDialog({required this.start});

  /// What the field starts with.
  final String start;

  @override
  State<_NewFolderDialog> createState() => _NewFolderDialogState();
}

class _NewFolderDialogState extends State<_NewFolderDialog> {
  late final _text = TextEditingController(text: widget.start);
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    final path = MasterFolders.cleanPath(_text.text);
    String? error;
    if (path == null) {
      error = 'Use letters, numbers and spaces; / for a folder inside another.';
    } else if (path.split('/').any(ModFolderName.isDisabled)) {
      error = 'Names starting with DISABLED turn the mods inside off.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, path);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New folder'),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: _text,
          autofocus: true,
          onSubmitted: (_) => _done(),
          decoration: InputDecoration(
            labelText: 'Folder',
            hintText: 'Characters/Ellen',
            helperText: 'In the Mods folder. Made when the mod goes in.',
            errorText: _error,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _done, child: const Text('Save')),
      ],
    );
  }
}
