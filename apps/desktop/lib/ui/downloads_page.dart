import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/download_history.dart';
import '../state/downloads.dart';
import '../state/remote_installs.dart';
import '../state/sources.dart';
import 'downloads_bar.dart';
import 'page_frame.dart';

/// The queue (downloads from this PC and installs sent from the phone, one
/// download at a time) and the completed ones. The phone lists the same:
/// Clear and Retry there change this page too.
class DownloadsPage extends ConsumerWidget {
  const DownloadsPage({super.key, required this.game});

  final GameDefinition game;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(downloadQueueProvider);
    final phone = ref.watch(remoteInstallsProvider);
    final done = ref.watch(downloadHistoryProvider)[game.id] ?? const [];
    final all = downloadList(
      game.id,
      queue: queue,
      phone: phone,
      history: done,
    );
    final active = [
      for (final d in all)
        if (d.status != DownloadStatus.done) d,
    ];
    final theme = Theme.of(context);
    final history = ref.read(downloadHistoryProvider.notifier);
    final ready = queue
        .where((j) => j.gameId == game.id && j.state == DownloadState.ready)
        .length;

    Widget heading(String text, {Widget? action}) => Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 4),
      child: Row(
        children: [
          Expanded(child: Text(text, style: theme.textTheme.titleMedium)),
          ?action,
        ],
      ),
    );

    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: MoeColors.of(context).sub,
    );
    Widget nothing(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Text(text, style: quiet),
    );

    return Material(
      type: MaterialType.transparency,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          for (final child in [
            PageHeading(
              title: 'Downloads',
              text:
                  'For ${game.name}, from this PC and from the phone, one at '
                  'a time.',
            ),
            heading(
              'Queue',
              action: ready > 1
                  ? TextButton(
                      onPressed: () =>
                          installReadyDownloads(context, ref, game),
                      child: const Text('Install all…'),
                    )
                  : null,
            ),
            if (active.isEmpty) nothing('Nothing downloading.'),
            for (final d in active) _Row(game: game, info: d),
            const Divider(height: 32),
            heading(
              'Completed',
              action: TextButton.icon(
                onPressed: done.isEmpty
                    ? null
                    : () => history.clearCompleted(game.id),
                icon: const MoeIcon(MoeIcons.clearList),
                label: const Text('Clear'),
              ),
            ),
            if (done.isEmpty) nothing('No completed downloads.'),
            for (final d in done) _Row(game: game, info: d),
          ])
            PageColumn(child: child),
        ],
      ),
    );
  }
}

/// One download: what, from where, how far, and what can be done.
class _Row extends ConsumerWidget {
  const _Row({required this.game, required this.info});

  final GameDefinition game;
  final DownloadInfo info;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final d = info;
    final own = d.origin == DownloadOrigin.pc
        ? ref
              .watch(downloadQueueProvider)
              .where((j) => j.id == d.id)
              .firstOrNull
        : null;
    final phone = d.origin == DownloadOrigin.phone
        ? ref
              .watch(remoteInstallsProvider)
              .where((j) => j.id == d.id)
              .firstOrNull
        : null;
    final report = own?.error ?? phone?.report;
    final source = sourceById(ref.watch(modSourcesProvider), d.sourceId);

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Tooltip(
        message: d.origin == DownloadOrigin.pc
            ? 'From this PC'
            : 'Sent from the phone',
        child: MoeIcon(
          d.origin == DownloadOrigin.pc ? MoeIcons.pc : MoeIcons.phone,
        ),
      ),
      title: NamedText(d.title, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [?d.fileName, downloadStatusText(d), _when(d.at)].join(' · '),
            style: small,
            overflow: TextOverflow.ellipsis,
          ),
          if (d.status == DownloadStatus.downloading)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: LinearProgressIndicator(
                value: d.progress == null ? null : d.progress! / 100,
              ),
            ),
          if (report != null &&
              report.hasDetail &&
              d.status == DownloadStatus.failed)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => copyErrorDetail(
                  report,
                  messenger: ScaffoldMessenger.maybeOf(context),
                ),
                icon: const MoeIcon(MoeIcons.copy, size: 16),
                label: const Text('Copy detail'),
              ),
            ),
        ],
      ),
      trailing: Wrap(
        spacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (own != null && own.state == DownloadState.ready)
            FilledButton.tonal(
              onPressed: () => installDownload(context, ref, game, own),
              child: const Text('Install…'),
            ),
          if (phone != null && phone.state == RemoteInstallState.waiting)
            FilledButton.tonal(
              onPressed: () => installRemoteJob(context, ref, game, phone),
              child: const Text('Install…'),
            ),
          if (d.canRetry) ...[
            if (source != null)
              TextButton(
                onPressed: () => openInBrowser(source.pageUrl(d.itemId)),
                child: const Text('Open page'),
              ),
            FilledButton.tonal(
              onPressed: () => ref
                  .read(downloadHistoryProvider.notifier)
                  .retry(game.id, d.id),
              child: const Text('Retry'),
            ),
          ],
          if (own != null)
            IconButton(
              tooltip: own.active ? 'Cancel' : 'Remove',
              onPressed: () =>
                  ref.read(downloadQueueProvider.notifier).cancel(own.id),
              icon: const MoeIcon(MoeIcons.close),
            ),
          if (phone != null &&
              (phone.state == RemoteInstallState.waiting ||
                  phone.state == RemoteInstallState.failed))
            IconButton(
              tooltip: 'Remove',
              onPressed: () =>
                  ref.read(remoteInstallsProvider.notifier).dismiss(phone.id),
              icon: const MoeIcon(MoeIcons.close),
            ),
        ],
      ),
    );
  }
}

String _when(DateTime t) {
  final local = t.toLocal();
  final d = DateTime.now().difference(local);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  return local.toString().substring(0, 16);
}
