import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/client.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/link.dart';
import '../state/remote.dart';
import '../state/sources.dart';
import 'find_screen.dart';
import 'mod_page.dart';
import 'mod_preview.dart';

/// Conflicts, waiting installs, updates and duplicates of one game, as the
/// PC lists them too. What is done here happens on the PC.
class AttentionScreen extends ConsumerStatefulWidget {
  const AttentionScreen({
    super.key,
    required this.gameId,
    required this.client,
  });

  final String gameId;
  final SyncClient client;

  @override
  ConsumerState<AttentionScreen> createState() => _AttentionScreenState();
}

class _AttentionScreenState extends ConsumerState<AttentionScreen> {
  /// [Attention.key]s with an answer on its way to the PC.
  final _busy = <String>{};

  Future<void> _run(
    Attention item,
    Future<ErrorReport?> Function() action,
  ) async {
    if (!_busy.add(item.key)) return;
    setState(() {});
    final error = await action();
    if (!mounted) return;
    setState(() => _busy.remove(item.key));
    if (error != null) showError(error, context: context);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(linkTickProvider);
    final remote = ref.watch(remoteProvider).value;
    final state = widget.client.mirror?.games[widget.gameId];
    final game = gameFrom(widget.gameId, state);
    final items = state == null || game == null
        ? const <Attention>[]
        : attentionOf(state, characterName: game.characterName);
    final theme = Theme.of(context);
    final c = MoeColors.of(context);
    final quiet = theme.textTheme.bodyMedium?.copyWith(color: c.sub);
    final online = remote?.online ?? false;

    return Scaffold(
      appBar: AppBar(title: const Text('Needs attention')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MoeIcon(MoeIcons.allGood, size: 48, color: c.sub),
                      const SizedBox(height: 12),
                      Text('All good', style: theme.textTheme.titleMedium),
                      Text('Nothing needs a look.', style: quiet),
                    ],
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        online
                            ? 'What you pick here happens on '
                                  '${widget.client.pc.pcName}.'
                            : '${widget.client.pc.pcName} is offline. '
                                  'Switches wait for it; the rest needs it '
                                  'back.',
                        style: quiet,
                      ),
                    ),
                    for (final item in items)
                      AttentionCard(
                        key: ValueKey(item.key),
                        item: item,
                        picture: switch (item.mod) {
                          final m? when m.hasPreview => ModPreview(
                            mod: m,
                            client: widget.client,
                          ),
                          _ => null,
                        },
                        actions: _actions(item, game!, remote, online),
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  List<AttentionAction> _actions(
    Attention item,
    GameDefinition game,
    RemoteControl? remote,
    bool online,
  ) {
    final free = remote != null && !_busy.contains(item.key);
    VoidCallback? live(Future<ErrorReport?> Function(RemoteControl r) f) =>
        free && online ? () => _run(item, () => f(remote)) : null;
    // Switches also work while the PC is away: they wait in the outbox.
    VoidCallback? turnOff(ModSummary m) => free && remote.shownEnabled(m)
        ? () => _run(item, () => remote.setEnabled(m, false))
        : null;
    VoidCallback? remove(ModSummary m) => free && online
        ? () => _run(item, () async {
            await deleteModAsking(context, remote, m);
            return null;
          })
        : null;

    switch (item) {
      case ConflictAttention(:final a, :final b):
        return [
          (label: 'Keep ${a.name}', run: turnOff(b)),
          (label: 'Keep ${b.name}', run: turnOff(a)),
          (
            label: 'Allow both',
            run: live(
              (r) => r.keepMods(game.id, [a.id, b.id], duplicates: false),
            ),
          ),
        ];
      case InstallAttention(:final download):
        // Risky files and folders are looked at on the PC.
        return [
          (
            label: 'Discard',
            run: live((r) => r.discardInstall(game.id, download.id)),
          ),
        ];
      case UpdateAttention(:final mod):
        final link = mod.source;
        final source = sourceById(
          ref.read(modSourcesProvider),
          link?.sourceId ?? '',
        );
        if (link == null || source == null) return const [];
        return [
          (
            label: 'Update…',
            run: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => SourceItemScreen(
                  game: game,
                  client: widget.client,
                  source: source,
                  itemId: link.itemId,
                ),
              ),
            ),
          ),
        ];
      case DuplicateAttention(:final mods, :final spare):
        return [
          if (spare != null)
            (label: 'Remove the spare copy…', run: remove(spare))
          else
            for (final m in mods) (label: 'Remove ${m.name}…', run: remove(m)),
          (
            label: mods.length == 2 ? 'Keep both' : 'Keep all',
            run: live(
              (r) => r.keepMods(game.id, [
                for (final m in mods) m.id,
              ], duplicates: true),
            ),
          ),
        ];
    }
  }
}
