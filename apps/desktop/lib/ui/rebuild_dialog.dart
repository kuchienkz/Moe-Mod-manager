import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_ui/moe_ui.dart';
import 'package:moe_library/moe_library.dart';

import '../state/previews.dart';

/// What the user chose in [askRebuild].
typedef RebuildChoice = ({bool onlyStale, bool savePreviewPng});

/// Asks before building previews. For a whole game ([stale] and [all]
/// given): rebuild every mod, or skip those already up to date. Always:
/// whether mods without an image of their own get the whole-body picture
/// saved as `preview.png` ([withoutImage] of them; hidden when 0). Null if
/// cancelled.
Future<RebuildChoice?> askRebuild(
  BuildContext context, {
  required String title,
  int? stale,
  int? all,
  required int withoutImage,
}) => showDialog<RebuildChoice>(
  context: context,
  builder: (_) => _RebuildDialog(
    title: title,
    stale: stale,
    all: all,
    withoutImage: withoutImage,
  ),
);

class _RebuildDialog extends StatefulWidget {
  const _RebuildDialog({
    required this.title,
    required this.stale,
    required this.all,
    required this.withoutImage,
  });

  final String title;
  final int? stale;
  final int? all;
  final int withoutImage;

  @override
  State<_RebuildDialog> createState() => _RebuildDialogState();
}

class _RebuildDialogState extends State<_RebuildDialog> {
  late bool _onlyStale = (widget.stale ?? 0) > 0;
  bool _savePng = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scope = widget.all != null;
    final nothing = scope && _onlyStale && widget.stale == 0 && !_savePng;
    return AlertDialog(
      title: NamedText(widget.title),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (scope)
              RadioGroup<bool>(
                groupValue: _onlyStale,
                onChanged: (v) => setState(() => _onlyStale = v ?? true),
                child: Column(
                  children: [
                    RadioListTile<bool>(
                      value: true,
                      title: const Text('Skip existing'),
                      subtitle: Text(
                        'Build only missing or out-of-date previews '
                        '(${widget.stale} mods).',
                      ),
                    ),
                    RadioListTile<bool>(
                      value: false,
                      title: const Text('Rebuild all'),
                      subtitle: Text(
                        'Build every mod again (${widget.all} mods). '
                        'Whole-body pictures get new random looks.',
                      ),
                    ),
                  ],
                ),
              ),
            if (widget.withoutImage > 0) ...[
              if (scope) const Divider(),
              CheckboxListTile(
                value: _savePng,
                onChanged: (v) => setState(() => _savePng = v ?? false),
                title: const Text('Save missing preview.png'),
                subtitle: Text(
                  scope
                      ? 'Put the whole-body picture as preview.png in the '
                            '${widget.withoutImage} mods without an image of '
                            'their own. Writes into the mod folders.'
                      : 'Put the whole-body picture as preview.png in the '
                            'mod folder.',
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                child: Text(
                  'Images from the author or set by you are never replaced. '
                  'Replace a saved one any time: the app then leaves it '
                  'alone.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: nothing
              ? null
              : () => Navigator.pop(context, (
                  onlyStale: scope && _onlyStale,
                  savePreviewPng: _savePng,
                )),
          child: const Text('Build'),
        ),
      ],
    );
  }
}

/// Asks, then builds [mod]'s previews.
Future<void> rebuildModPreviews(
  BuildContext context,
  WidgetRef ref,
  String gameId,
  LibraryMod mod,
) async {
  final choice = await askRebuild(
    context,
    title: 'Rebuild previews: ${mod.name}',
    withoutImage: mod.previewPath == null || mod.previewGenerated ? 1 : 0,
  );
  if (choice == null) return;
  ref
      .read(previewsProvider(gameId).notifier)
      .rebuild(mod, savePreviewPng: choice.savePreviewPng);
}

/// Asks, then builds the previews of [game]'s mods.
Future<void> rebuildGamePreviews(
  BuildContext context,
  WidgetRef ref,
  GameDefinition game,
) async {
  final controller = ref.read(previewsProvider(game.id).notifier);
  final n = controller.counts();
  final choice = await askRebuild(
    context,
    title: 'Rebuild previews: ${game.name}',
    stale: n.stale,
    all: n.all,
    withoutImage: n.withoutImage,
  );
  if (choice == null) return;
  controller.rebuildAll(
    onlyStale: choice.onlyStale,
    savePreviewPng: choice.savePreviewPng,
  );
}
