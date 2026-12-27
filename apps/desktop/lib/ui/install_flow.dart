import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_ui/moe_ui.dart';
import 'package:path/path.dart' as p;

import '../state/errors.dart';
import '../state/game_library.dart';
import '../state/master_folders.dart';
import '../state/previews.dart';
import '../state/sources.dart';
import 'install_dialog.dart';
import 'mod_picture.dart';

final _busy = <String>{};

/// Installs each of [paths] (archives or folders) into [game], one dialog
/// at a time. [link] is where they were downloaded from, [name] the title
/// there, suggested as the folder name; [parent] the folder (under Mods)
/// to suggest instead of the one worked out from the files;
/// [newCharacter] is added if the mod goes in its folder. [images], the
/// pictures on the mod's page, are offered as its cover. Returns how many
/// were installed; 0 if an install for this game is already running.
Future<int> installPaths(
  BuildContext context,
  WidgetRef ref,
  GameDefinition game,
  List<String> paths, {
  SourceLink? link,
  String? name,
  String? parent,
  GameCharacter? newCharacter,
  List<Uri> images = const [],
}) async {
  if (paths.isEmpty || !_busy.add(game.id)) return 0;
  final controller = ref.read(gameLibraryProvider(game.id).notifier);
  final sources = ref.read(modSourcesProvider);
  void report(ErrorReport error) {
    if (context.mounted) showError(error, context: context);
  }

  var installed = 0;
  try {
    for (final path in paths) {
      if (!context.mounted) return installed;
      final InstallPlan plan;
      try {
        plan = await withProgress(
          context,
          'Unpacking ${p.basename(path)}…',
          () => controller.prepareInstall(path, from: link),
        );
      } catch (e, s) {
        report(
          reportOf(
            e,
            s,
            where: 'Prepare install',
            data: {'game': game.id, 'source': path},
          ),
        );
        continue;
      }
      if (!context.mounted) {
        await controller.discardInstall(plan);
        return installed;
      }
      final done = await showInstallDialog(
        context,
        game: ref.read(gameProvider(game.id)),
        plan: plan,
        library: ref.read(gameLibraryProvider(game.id)).mods,
        link: link,
        name: name == null ? null : InstallSafety.folderName(name),
        parent: parent,
        newCharacter: newCharacter,
        sourceName: link == null
            ? null
            : sourceById(sources, link.sourceId)?.name,
        parseLink: (url) => linkFromUrl(sources, game.id, url),
        sharedFolders: [
          ...ref.read(masterFoldersProvider(game.id)).paths,
          for (final c in ref.read(gameLibraryProvider(game.id)).ownCharacters)
            MasterFolders.characterFolder(c.name),
        ],
        images: images,
        picture: characterPictures(
          ref.read(gameLibraryProvider(game.id)).mods,
          ref.read(previewsProvider(game.id)),
        ),
        onInstall: (choice, cover, newCharacter) async {
          var c = choice;
          if (c.source case final l? when l.updatedAt == null) {
            c = InstallChoice(
              name: c.name,
              parent: c.parent,
              replace: c.replace,
              includeRisky: c.includeRisky,
              enabled: c.enabled,
              source: await withBaseline(sources, l),
            );
          }
          final error = await controller.commitInstall(
            plan,
            c,
            newCharacter: newCharacter,
          );
          if (error == null && cover != null) {
            await _applyCover(ref, game.id, c, cover, report);
          }
          return error;
        },
      );
      if (done) {
        installed++;
      } else {
        await controller.discardInstall(plan);
      }
    }
  } finally {
    _busy.remove(game.id);
  }
  // A new or changed link: see where it stands now.
  if (installed > 0 && context.mounted) {
    await ref.read(modUpdatesProvider(game.id).notifier).check();
  }
  return installed;
}

/// Gives the mods [choice] installed the [cover] picked in the dialog: the
/// page picture as their preview, or the built 3D picture as `preview.png`.
Future<void> _applyCover(
  WidgetRef ref,
  String gameId,
  InstallChoice choice,
  InstallCover cover,
  void Function(ErrorReport error) report,
) async {
  final mods = installedBy(ref.read(gameLibraryProvider(gameId)).mods, choice);
  if (cover.image case final url?) {
    final error = await ref
        .read(gameLibraryProvider(gameId).notifier)
        .setPreviewFromUrl(mods, url);
    if (error != null) report(error);
  } else {
    final previews = ref.read(previewsProvider(gameId).notifier);
    for (final m in mods) {
      previews.rebuild(m, savePreviewPng: true);
    }
  }
}
