import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/client.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/link.dart';
import '../state/outbox.dart';
import '../state/remote.dart';

/// The PC's downloads for one game, as the PC lists them (queue first,
/// then the finished ones), with this phone's installs still waiting to
/// be sent. Retry and Clear go to the PC, so both apps show the same.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key, required this.game, required this.client});

  final GameDefinition game;
  final SyncClient client;

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  final _busy = <String>{};

  Future<void> _run(String key, Future<ErrorReport?> Function() action) async {
    setState(() => _busy.add(key));
    final error = await action();
    if (!mounted) return;
    setState(() => _busy.remove(key));
    if (error != null) showError(error, context: context);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(linkTickProvider);
    final remote = ref.watch(remoteProvider).value;
    if (remote == null) {
      return _scaffold(context, null);
    }
    return ListenableBuilder(
      listenable: remote,
      builder: (context, _) => _scaffold(context, remote),
    );
  }

  Widget _scaffold(BuildContext context, RemoteControl? remote) {
    final theme = Theme.of(context);
    final online = remote?.online ?? false;
    final pc = widget.client.pc.pcName;
    final all =
        widget.client.mirror?.games[widget.game.id]?.downloads ??
        const <DownloadInfo>[];
    final active = [
      for (final d in all)
        if (d.status.active) d,
    ];
    final finished = [
      for (final d in all)
        if (!d.status.active) d,
    ];
    final waiting = [
      for (final q in remote?.outbox.installs ?? const <QueuedInstall>[])
        if (q.cmd.gameId == widget.game.id) q,
    ];
    final empty = all.isEmpty && waiting.isEmpty;

    Widget header(String text, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
      child: Row(
        children: [
          Expanded(child: Text(text, style: theme.textTheme.titleSmall)),
          ?trailing,
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Downloads')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (!online)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                '$pc is not connected. This list is from the last time it '
                'was; Retry and Clear work when it is back.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          if (empty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'No downloads yet. Send a mod to the PC from Find.',
                textAlign: TextAlign.center,
              ),
            ),
          if (waiting.isNotEmpty && remote != null) ...[
            header('Waiting to be sent to $pc'),
            for (final q in waiting)
              ListTile(
                leading: const MoeIcon(MoeIcons.waiting),
                title: NamedText(
                  q.cmd.title ?? 'Mod ${q.cmd.itemId}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text('queued on this phone · ${_when(q.queuedAt)}'),
                trailing: IconButton(
                  tooltip: 'Cancel',
                  icon: const MoeIcon(MoeIcons.close),
                  onPressed: () => remote.cancelQueuedInstall(q),
                ),
              ),
          ],
          if (active.isNotEmpty) ...[
            header('Queue'),
            for (final d in active) _row(context, d, remote, online),
          ],
          if (finished.isNotEmpty) ...[
            header(
              'Completed',
              trailing: remote == null
                  ? null
                  : TextButton(
                      onPressed:
                          online &&
                              !_busy.contains('clear') &&
                              finished.any(
                                (d) => d.status == DownloadStatus.done,
                              )
                          ? () => _run(
                              'clear',
                              () => remote.clearDownloads(widget.game.id),
                            )
                          : null,
                      child: const Text('Clear'),
                    ),
            ),
            for (final d in finished) _row(context, d, remote, online),
          ],
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    DownloadInfo d,
    RemoteControl? remote,
    bool online,
  ) {
    final theme = Theme.of(context);
    final failed = d.status == DownloadStatus.failed;
    final busy = _busy.contains(d.id);
    return ListTile(
      leading: MoeIcon(
        switch (d.status) {
          DownloadStatus.queued => MoeIcons.waiting,
          DownloadStatus.downloading => MoeIcons.downloads,
          DownloadStatus.installing => MoeIcons.install,
          DownloadStatus.ready || DownloadStatus.waiting => MoeIcons.pc,
          DownloadStatus.done => MoeIcons.done,
          DownloadStatus.failed => MoeIcons.error,
        },
        color: failed ? theme.colorScheme.error : null,
        lit: d.status == DownloadStatus.downloading,
        loop: online && d.status == DownloadStatus.downloading,
      ),
      title: NamedText(d.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              if (d.origin == DownloadOrigin.pc) 'from the PC',
              ?d.fileName,
              downloadStatusText(d),
              _when(d.at),
            ].join(' · '),
            maxLines: failed ? 3 : 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (d.status == DownloadStatus.downloading)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: LinearProgressIndicator(
                value: d.progress == null ? null : d.progress! / 100,
              ),
            ),
          if (failed && d.detail != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const MoeIcon(MoeIcons.copy, size: 16),
                label: const Text('Copy detail'),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.maybeOf(context);
                  await Clipboard.setData(
                    ClipboardData(
                      text: const JsonEncoder.withIndent('  ')
                          .convert(d.detail),
                    ),
                  );
                  messenger?.showSnackBar(
                    const SnackBar(content: Text('Copied.')),
                  );
                },
              ),
            ),
        ],
      ),
      trailing: failed && remote != null
          ? busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton(
                    onPressed: online
                        ? () => _run(
                            d.id,
                            () => remote.retryDownload(widget.game.id, d.id),
                          )
                        : null,
                    child: const Text('Retry'),
                  )
          : null,
    );
  }

  static String _when(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }
}
