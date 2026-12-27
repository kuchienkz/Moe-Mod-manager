import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';
import 'package:moe_library/moe_library.dart';

import '../state/previews.dart';

/// [mod]'s picture from the disk: its own, else the one [built] from its
/// meshes. Null if it has neither. Fills its box, unless [whole].
/// [thumb]: for a small square, close on the head.
Widget? modPicture(
  LibraryMod mod,
  String? built, {
  int width = 440,
  bool whole = false,
  bool thumb = false,
}) {
  final own = mod.previewPath;
  final path = own ?? built;
  if (path == null) return null;
  return Image.file(
    File(path),
    // A built picture is the whole body on a clear background: show it all
    // (also when saved as the mod's preview.png).
    fit: thumb
        ? BoxFit.cover
        : whole || own == null || mod.previewGenerated
        ? BoxFit.contain
        : BoxFit.cover,
    alignment: thumb ? const Alignment(0, -0.92) : Alignment.center,
    cacheWidth: width,
    gaplessPlayback: true,
    errorBuilder: (context, _, _) => MoeIcon(
      MoeIcons.pictureBroken,
      size: 40,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// A small picture for a group of [mods]: of one that is on, if it has one.
WidgetBuilder? groupPicture(List<LibraryMod> mods, PreviewsState previews) {
  bool has(LibraryMod m) =>
      m.previewPath != null || previews.byMod[m.id]?.basePath != null;
  final mod =
      mods.where((m) => m.active && has(m)).firstOrNull ??
      mods.where(has).firstOrNull;
  if (mod == null) return null;
  final built = previews.byMod[mod.id]?.basePath;
  return (_) => modPicture(mod, built, width: 160, thumb: true)!;
}

/// Gives a character's id the picture of one of its [mods].
WidgetBuilder? Function(String characterId) characterPictures(
  List<LibraryMod> mods,
  PreviewsState previews,
) {
  final byCharacter = <String, List<LibraryMod>>{};
  for (final m in mods) {
    if (m.characterId case final id?) (byCharacter[id] ??= []).add(m);
  }
  return (id) => groupPicture(byCharacter[id] ?? const [], previews);
}
