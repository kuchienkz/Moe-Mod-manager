import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_preview/moe_preview.dart';

import '../state/previews.dart';
import 'rebuild_dialog.dart';

/// The pictures built for [mod]: its default look and each hotkey look,
/// with the key to press.
Future<void> showLooks(BuildContext context, String gameId, LibraryMod mod) =>
    showDialog<void>(
      context: context,
      builder: (_) => _LooksDialog(gameId: gameId, mod: mod),
    );

class _LooksDialog extends ConsumerWidget {
  const _LooksDialog({required this.gameId, required this.mod});

  final String gameId;
  final LibraryMod mod;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(previewsProvider(gameId));
    final built = state.byMod[mod.id];
    final building = state.building == mod.id || state.queue.contains(mod.id);
    final theme = Theme.of(context);

    Widget body;
    if (built == null) {
      body = _Message(
        building ? 'Building the pictures…' : 'No pictures yet.',
        busy: building,
      );
    } else if (built.basePath == null && built.set.looks.isEmpty) {
      body = const _Message(
        'Nothing to draw: this mod has no meshes the builder can read '
        '(texture-only and shader mods, for example).',
      );
    } else {
      final tiles = <Widget>[
        if (built.basePath case final base?)
          _Tile(path: base, title: 'Whole body', note: 'Random look'),
        for (final look in built.set.looks)
          _Tile(
            path: built.pathOf(look),
            title: look.label,
            keyLabel: look.keyLabel,
            note: _note(look),
          ),
      ];
      body = GridView.extent(
        maxCrossAxisExtent: 220,
        childAspectRatio: 0.78,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        padding: const EdgeInsets.all(4),
        children: tiles,
      );
    }

    return AlertDialog(
      title: Row(
        children: [
          Expanded(child: NamedText('Looks: ${mod.name}')),
          if (building)
            const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
      content: SizedBox(width: 760, height: 520, child: body),
      actions: [
        if (built != null)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              'Built ${_ago(built.set.builtAt)}',
              style: theme.textTheme.bodySmall,
            ),
          ),
        TextButton(
          onPressed: building
              ? null
              : () => rebuildModPreviews(context, ref, gameId, mod),
          child: const Text('Rebuild previews…'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }

  static String? _note(PreviewLook look) {
    final parts = [
      switch (look.kind) {
        LookKind.on => 'Adds this',
        LookKind.off => 'Takes this away',
        LookKind.retexture => 'New colours',
        LookKind.swap => 'Swaps parts',
        LookKind.base => 'Before any press',
      },
      if (look.context.isNotEmpty)
        'shown with ${look.context.entries.map((e) => '${e.key.substring(1)} = ${_num(e.value)}').join(', ')}',
      if (look.file == null) 'no picture',
    ];
    return parts.join(' · ');
  }

  static String _num(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : '$v';

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return '${d.inDays} days ago';
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.path,
    required this.title,
    this.keyLabel,
    this.note,
  });

  final String? path;
  final String title;
  final String? keyLabel;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      color: scheme.surfaceContainerHigh,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: path == null
                ? MoeIcon(
                    MoeIcons.pictureOff,
                    size: 36,
                    color: scheme.onSurfaceVariant,
                  )
                : Image.file(
                    File(path!),
                    fit: BoxFit.contain,
                    cacheWidth: 440,
                    errorBuilder: (_, _, _) =>
                        MoeIcon(MoeIcons.pictureBroken, color: scheme.error),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    if (keyLabel case final k?)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: scheme.outline),
                        ),
                        child: Text(k, style: theme.textTheme.labelSmall),
                      ),
                  ],
                ),
                if (note case final n?)
                  Text(
                    n,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text, {this.busy = false});

  final String text;
  final bool busy;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (busy) ...[
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
        ],
        Text(text, textAlign: TextAlign.center),
      ],
    ),
  );
}
