import 'package:material_ui/material_ui.dart';
import 'package:moe_sync/client.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/outbox.dart';
import '../state/remote.dart';

/// Shows the changes that wait for the PC.
Future<void> showOutbox(
  BuildContext context,
  RemoteControl remote,
  SyncClient client,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  constraints: BoxConstraints(
    maxWidth: 640,
    maxHeight: MediaQuery.sizeOf(context).height * 0.85,
  ),
  builder: (_) => OutboxSheet(remote: remote, client: client),
);

/// The changes that wait for the PC; each can be cancelled.
class OutboxSheet extends StatelessWidget {
  const OutboxSheet({super.key, required this.remote, required this.client});

  final RemoteControl remote;
  final SyncClient client;

  String _name(OutboxItem item) =>
      client.mirror?.games[item.cmd.gameId]?.mods
          .where((m) => m.id == item.cmd.modId)
          .firstOrNull
          ?.name ??
      'Mod no longer on the PC';

  static String _when(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: remote,
      builder: (context, _) {
        final items = remote.outbox.items;
        final installs = remote.outbox.installs;
        final empty = items.isEmpty && installs.isEmpty;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Waiting for ${client.pc.pcName}',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    if (!empty)
                      TextButton(
                        onPressed: remote.cancelAllQueued,
                        child: const Text('Cancel all'),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'These go to the PC the next time the app connects to it.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 8),
              if (empty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Nothing waiting.', textAlign: TextAlign.center),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final q in installs)
                      ListTile(
                        leading: const MoeIcon(MoeIcons.downloads),
                        title: NamedText(
                          q.cmd.title ?? 'Mod ${q.cmd.itemId}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [
                            'Install',
                            if (q.cmd.newCharacter case final c?)
                              'new character $c'
                            else if (q.cmd.folder case final f?)
                              f.isEmpty ? 'Mods folder' : f,
                            _when(q.queuedAt),
                          ].join(' · '),
                        ),
                        trailing: IconButton(
                          tooltip: 'Cancel',
                          icon: const MoeIcon(MoeIcons.close),
                          onPressed: () => remote.cancelQueuedInstall(q),
                        ),
                      ),
                    for (final item in items)
                      ListTile(
                        leading: MoeIcon(
                          item.cmd.enabled
                              ? MoeIcons.switchOn
                              : MoeIcons.switchOff,
                        ),
                        title: Text(
                          _name(item),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${item.cmd.enabled ? 'Turn on' : 'Turn off'} · '
                          '${_when(item.queuedAt)}',
                        ),
                        trailing: IconButton(
                          tooltip: 'Cancel',
                          icon: const MoeIcon(MoeIcons.close),
                          onPressed: () => remote.cancelQueued(item),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}
