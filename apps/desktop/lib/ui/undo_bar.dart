import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/game_library.dart';

/// Says what the last change of [gameId] did, with Undo for that change.
/// The bar goes away by itself, and at once when something else changes or
/// the change is undone elsewhere: its Undo never reverses another change.
void showUndoBar(BuildContext context, String gameId, String text) {
  final provider = gameLibraryProvider(gameId);
  final container = ProviderScope.containerOf(context, listen: false);
  final op = container.read(provider).undoOp;
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        // A bar with an action stays until used unless told otherwise.
        persist: false,
        content: _UndoBarText(gameId: gameId, opId: op?.opId, text: text),
        action: op == null
            ? null
            : SnackBarAction(
                label: 'Undo',
                onPressed: () async {
                  if (container.read(provider).undoOp?.opId != op.opId) return;
                  final error = await container.read(provider.notifier).undo();
                  if (error != null) {
                    // ignore: use_build_context_synchronously, showError checks it.
                    showError(error, context: context);
                  }
                },
              ),
      ),
    );
}

class _UndoBarText extends ConsumerWidget {
  const _UndoBarText({
    required this.gameId,
    required this.opId,
    required this.text,
  });

  final String gameId;
  final String? opId;
  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(gameLibraryProvider(gameId).select((s) => s.undoOp?.opId), (
      _,
      now,
    ) {
      if (now != opId) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    });
    return NamedText(text);
  }
}
