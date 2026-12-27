import 'package:material_ui/material_ui.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_ui/moe_ui.dart';

/// Asks before moving [mod] to the trash. Returns true if confirmed.
Future<bool> confirmRemove(BuildContext context, LibraryMod mod) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: NamedText('Remove ${mod.name}?'),
      content: Text(
        'The folder moves to the trash in the Mods folder. Undo brings it '
        'back; after ${Installer.trashDays} days it is deleted.\n\n'
        '${mod.relativePath}',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  return ok ?? false;
}
