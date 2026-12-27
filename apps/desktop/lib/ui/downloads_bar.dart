import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/downloads.dart';
import '../state/remote_installs.dart';
import '../state/shell.dart';
import '../state/sources.dart';
import 'browse_page.dart';
import 'install_flow.dart';

/// One line about [game]'s downloads: what is downloading, how many wait,
/// how many are ready, with Install all and Show. Hidden when there are
/// none.
class DownloadsBar extends ConsumerWidget {
  const DownloadsBar({super.key, required this.game});

  final GameDefinition game;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = [
      for (final j in ref.watch(downloadQueueProvider))
        if (j.gameId == game.id) j,
    ];
    if (jobs.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final running = jobs
        .where((j) => j.state == DownloadState.downloading)
        .firstOrNull;
    final waiting = jobs.where((j) => j.state == DownloadState.queued).length;
    final ready = jobs.where((j) => j.state == DownloadState.ready).length;
    final failed = jobs.where((j) => j.state == DownloadState.failed).length;
    final parts = [
      if (running != null)
        'Downloading ${running.item.name}'
            '${running.fraction == null ? '' : ' ${(running.fraction! * 100).round()} %'}',
      if (waiting > 0) '$waiting waiting',
      if (ready > 0) '$ready ready to install',
      if (failed > 0) '$failed failed',
    ];
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: failed > 0 && ready == 0 && running == null
            ? scheme.errorContainer
            : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          if (running != null)
            SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: running.fraction,
              ),
            )
          else
            const MoeIcon(MoeIcons.downloaded, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: NamedText(
              parts.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (ready > 0)
            FilledButton.tonal(
              onPressed: () => installReadyDownloads(context, ref, game),
              child: Text(ready == 1 ? 'Install…' : 'Install all…'),
            ),
          TextButton(
            onPressed: () =>
                ref.read(pcPageProvider.notifier).show(PcPage.downloads),
            child: const Text('Show'),
          ),
        ],
      ),
    );
  }
}

/// Installs every ready download of [game], one install dialog each.
Future<void> installReadyDownloads(
  BuildContext context,
  WidgetRef ref,
  GameDefinition game,
) async {
  final ready = [
    for (final j in ref.read(downloadQueueProvider))
      if (j.gameId == game.id && j.state == DownloadState.ready) j,
  ];
  for (final j in ready) {
    if (!context.mounted) return;
    final done = await installDownload(context, ref, game, j);
    // Cancelled: stop asking about the rest.
    if (!done) return;
  }
}

/// Runs the install dialog for [job]'s file. Removes the job once
/// installed; keeps it if the dialog was cancelled. Returns true if
/// installed.
Future<bool> installDownload(
  BuildContext context,
  WidgetRef ref,
  GameDefinition game,
  DownloadJob job,
) async {
  final queue = ref.read(downloadQueueProvider.notifier);
  final archive = job.archive;
  if (archive == null || !await archive.exists()) {
    await queue.remove(job.id);
    if (context.mounted) {
      showError(
        ErrorReport('The downloaded file is gone. Download it again.'),
        context: context,
      );
    }
    return false;
  }
  if (!context.mounted) return false;
  final n = await installPaths(
    context,
    ref,
    game,
    [archive.path],
    name: job.item.name,
    link: job.link,
    images: job.item.images,
  );
  if (n > 0) {
    await queue.installed(
      job.id,
      message: n == 1 ? 'Installed at the PC.' : 'Installed $n mods at the PC.',
    );
  }
  return n > 0;
}

/// Installs a waiting install sent from the phone with the install
/// dialog, or opens its page when nothing was downloaded.
Future<void> installRemoteJob(
  BuildContext context,
  WidgetRef ref,
  GameDefinition game,
  RemoteJob j,
) async {
  final jobs = ref.read(remoteInstallsProvider.notifier);
  final archive = j.archive;
  if (archive == null || !await archive.exists()) {
    // Nothing downloaded (the source needs the browser): show the item.
    final source = sourceById(ref.read(modSourcesProvider), j.link.sourceId);
    if (source == null || !context.mounted) return;
    await jobs.dismiss(j.id);
    if (!context.mounted) return;
    await showSourceItem(context, ref, game, source, j.link.itemId);
    return;
  }
  // The page's pictures, offered as the cover; none if it does not load.
  var images = const <Uri>[];
  final source = sourceById(ref.read(modSourcesProvider), j.link.sourceId);
  if (source != null) {
    try {
      images =
          (await source
                  .item(j.link.itemId)
                  .timeout(const Duration(seconds: 10)))
              .images;
    } catch (_) {}
  }
  if (!context.mounted) return;
  final n = await installPaths(
    context,
    ref,
    game,
    [archive.path],
    link: j.link,
    name: j.title,
    parent: j.folder,
    newCharacter: j.newCharacter,
    images: images,
  );
  await jobs.finishedAtPc(j.id, installed: n > 0);
}
