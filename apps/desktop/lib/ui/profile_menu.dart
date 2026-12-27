import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/game_library.dart';
import 'profiles_dialog.dart';
import 'undo_bar.dart';

/// The profile the mods match now, and a menu to put on another one.
class ProfileMenu extends ConsumerWidget {
  const ProfileMenu({super.key, required this.game});

  final GameDefinition game;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lib = ref.watch(gameLibraryProvider(game.id));
    final theme = Theme.of(context);
    final c = MoeColors.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: c.sub);
    final profiles = [
      for (final p in lib.profiles)
        if (!p.auto) p,
    ];
    final now = profiles
        .where((p) => p.changesFor(lib.mods).isEmpty)
        .firstOrNull;
    final controller = ref.read(gameLibraryProvider(game.id).notifier);

    Future<void> run(
      Future<({int changed, ErrorReport? error})> Function() change,
      String done,
    ) async {
      final r = await change();
      if (!context.mounted) return;
      if (r.error case final error?) {
        showError(error, context: context);
        return;
      }
      final text =
          '$done: ${r.changed} mod${r.changed == 1 ? '' : 's'} changed.';
      if (r.changed > 0) {
        showUndoBar(context, game.id, text);
        return;
      }
      // Nothing changed: no Undo, it would reverse an older change.
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: NamedText(text)));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Profile', style: small),
        const SizedBox(height: 6),
        PopupMenuButton<VoidCallback>(
          tooltip: 'Switch profile',
          constraints: const BoxConstraints(minWidth: 240, maxWidth: 340),
          onSelected: (run) => run(),
          itemBuilder: (_) => [
            for (final p in profiles)
              PopupMenuItem(
                value: p == now
                    ? () {}
                    : () => run(
                        () => controller.applyProfile(p.id),
                        'Profile ${p.name}',
                      ),
                child: Row(
                  children: [
                    Expanded(
                      child: NamedText(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (p == now)
                      MoeIcon(MoeIcons.check, size: 20, color: c.text)
                    else
                      Text(_changes(p, lib.mods), style: small),
                  ],
                ),
              ),
            if (profiles.isNotEmpty) const PopupMenuDivider(),
            PopupMenuItem(
              enabled: lib.mods.any((m) => m.enabled),
              value: () => run(controller.turnAllOff, 'All off'),
              child: const Text('Turn all off'),
            ),
            PopupMenuItem(
              value: () => showProfiles(context, game),
              child: Text(
                profiles.isEmpty ? 'Save as a profile…' : 'Save and edit…',
              ),
            ),
          ],
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.only(left: 14, right: 10),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.line),
            ),
            child: Row(
              children: [
                Expanded(
                  child: NamedText(
                    now?.name ?? (profiles.isEmpty ? 'None yet' : 'Custom'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                MoeIcon(MoeIcons.down, size: 20, color: c.sub),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static String _changes(Profile p, List<LibraryMod> mods) {
    final n = p.changesFor(mods).length;
    return '$n to change';
  }
}
