import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/master_folders.dart';

/// Folders the shared list dropped that still have files: remove (after a
/// confirmation) or keep each.
class DroppedFoldersBar extends ConsumerWidget {
  const DroppedFoldersBar({super.key, required this.game});

  final GameDefinition game;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dropped = ref.watch(folderSyncProvider(game.id));
    if (dropped.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final sync = ref.read(folderSyncProvider(game.id).notifier);
    return Column(
      children: [
        for (final d in dropped)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
            decoration: BoxDecoration(
              color: scheme.tertiaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const MoeIcon(MoeIcons.folderOff, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'The shared folder list no longer has ${d.path}. '
                    '${d.mods == 0 ? 'It still has files.' : 'It still has ${d.mods == 1 ? '1 mod' : '${d.mods} mods'}.'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: () => _remove(context, ref, d),
                  child: const Text('Remove…'),
                ),
                TextButton(
                  onPressed: () => sync.keep(d.id),
                  child: const Text('Keep'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    DroppedFolder d,
  ) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Remove a folder that is not empty?'),
        content: Text(
          '${d.path} has '
          '${d.mods == 0
              ? 'files in it'
              : d.mods == 1
              ? '1 mod in it'
              : '${d.mods} mods in it'}. '
          'Everything in it goes to the trash. Undo brings it back.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(c).colorScheme.error,
              foregroundColor: Theme.of(c).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Remove folder'),
          ),
        ],
      ),
    );
    if (go != true) return;
    final error = await ref
        .read(folderSyncProvider(game.id).notifier)
        .remove(d.id);
    if (error != null && context.mounted) showError(error, context: context);
  }
}
