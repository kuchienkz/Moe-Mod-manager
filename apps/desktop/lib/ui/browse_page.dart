import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_sources/moe_sources.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/downloads.dart';
import '../state/errors.dart';
import '../state/game_library.dart';
import '../state/settings.dart';
import '../state/shell.dart';
import '../state/sources.dart';
import 'downloads_bar.dart';
import 'page_frame.dart';

/// Mods of one game at a mod source: search, sort, open an item, install.
class BrowsePage extends ConsumerStatefulWidget {
  const BrowsePage({super.key, required this.game});

  final GameDefinition game;

  @override
  ConsumerState<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends ConsumerState<BrowsePage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  ModSource? _source;
  SourceSort _sort = SourceSort.popular;
  final _items = <SourceItemSummary>[];
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  ErrorReport? _error;

  /// The Mature switch while this page is open; null follows the setting
  /// "Always show mature content".
  bool? _matureNow;

  bool get _showMature =>
      _matureNow ??
      (ref.read(settingsProvider).value?.alwaysShowMature ?? false);

  /// Bumped on every new search, so late pages of an old one are dropped.
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _source = ref
        .read(modSourcesProvider)
        .where((s) => s.supportsGame(widget.game.id))
        .firstOrNull;
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 600) _loadMore();
    });
    _reload();
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _reload() {
    _gen++;
    setState(() {
      _items.clear();
      _page = 0;
      _hasMore = true;
      _error = null;
      _loading = false;
    });
    _loadMore();
  }

  Future<void> _loadMore() async {
    final source = _source;
    if (source == null || _loading || !_hasMore) return;
    final gen = _gen;
    setState(() => _loading = true);
    try {
      final page = await source.browse(
        widget.game.id,
        query: _search.text,
        sort: _sort,
        page: _page + 1,
      );
      if (!mounted || gen != _gen) return;
      final seen = {for (final i in _items) i.id};
      setState(() {
        _items.addAll(page.items.where((i) => !seen.contains(i.id)));
        _page = page.page;
        _hasMore = page.hasMore;
        _loading = false;
      });
      // Hidden mature mods can leave a page nearly empty: fetch a little
      // more, but only a few pages per search.
      final visible = _showMature
          ? _items.length
          : _items.where((i) => !i.mature).length;
      if (visible < 12 && _hasMore && _page < 4) await _loadMore();
    } catch (e, s) {
      if (!mounted || gen != _gen) return;
      setState(() {
        _error = reportOf(
          e,
          s,
          where: 'Browse mods',
          data: {
            'source': source.id,
            'game': widget.game.id,
            'query': _search.text,
            'sort': _sort.name,
            'page': _page + 1,
          },
        );
        _loading = false;
        _hasMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // The page stays open behind the others: leaving it ends the switch.
    ref.listen(pcPageProvider, (_, page) {
      if (page != PcPage.find && _matureNow != null) {
        setState(() => _matureNow = null);
      }
    });
    final game = widget.game;
    final source = _source;
    final theme = Theme.of(context);
    final bool alwaysMature = ref.watch(
      settingsProvider.select((s) => s.value?.alwaysShowMature ?? false),
    );
    final showMature = _matureNow ?? alwaysMature;
    final mods = ref.watch(gameLibraryProvider(game.id)).mods;
    final updates = ref.watch(modUpdatesProvider(game.id)).updates;
    final installed = <String, LibraryMod>{
      for (final m in mods)
        if (m.source case final l? when l.sourceId == source?.id) l.itemId: m,
    };
    final shown = [
      for (final i in _items)
        if (showMature || !i.mature) i,
    ];
    final hidden = _items.length - shown.length;

    if (source == null) {
      return const Center(child: Text('No mod site has this game yet.'));
    }

    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: PageHeading(
              title: 'Find mods',
              text: 'For ${game.name}, from ${source.name}.',
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Row(
              children: [
                Expanded(
                  child: SearchBox(
                    controller: _search,
                    hint: 'Search by name or character',
                    onSubmitted: (_) {
                      if (_search.text.trim().isNotEmpty &&
                          _sort == SourceSort.popular) {
                        _sort = SourceSort.relevance;
                      }
                      _reload();
                    },
                    onClear: () {
                      if (_sort == SourceSort.relevance) {
                        _sort = SourceSort.popular;
                      }
                      _reload();
                    },
                  ),
                ),
                const SizedBox(width: 12),
                DropdownButton<SourceSort>(
                  value: _sort,
                  underline: const SizedBox(),
                  borderRadius: BorderRadius.circular(12),
                  onChanged: (v) {
                    if (v == null) return;
                    _sort = v;
                    _reload();
                  },
                  items: [
                    for (final s in source.sorts)
                      if (s != SourceSort.relevance ||
                          _search.text.trim().isNotEmpty)
                        DropdownMenuItem(
                          value: s,
                          child: Text(switch (s) {
                            SourceSort.relevance => 'Best match',
                            SourceSort.popular => 'Most liked',
                            SourceSort.newest => 'Newest',
                            SourceSort.updated => 'Recently updated',
                          }),
                        ),
                  ],
                ),
                const SizedBox(width: 12),
                FilterChip(
                  label: const Text('Mature'),
                  tooltip:
                      'Show mods marked as mature (until you leave; '
                      'Settings can show them always)',
                  selected: showMature,
                  onSelected: (v) => setState(() => _matureNow = v),
                ),
              ],
            ),
          ),
          DownloadsBar(game: game),
          if (hidden > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                '$hidden mature mod(s) hidden',
                style: theme.textTheme.bodySmall,
              ),
            ),
          Expanded(
            child: shown.isEmpty
                ? Center(
                    child: _loading
                        ? const CircularProgressIndicator()
                        : _error != null
                        ? Padding(
                            padding: const EdgeInsets.all(24),
                            child: ErrorNotice(
                              _error!,
                              center: true,
                              style: const TextStyle(),
                            ),
                          )
                        : const Text('Nothing found.'),
                  )
                : CustomScrollView(
                    controller: _scroll,
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
                        sliver: SliverGrid.builder(
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 260,
                                mainAxisSpacing: 12,
                                crossAxisSpacing: 12,
                                childAspectRatio: 0.8,
                              ),
                          itemCount: shown.length,
                          itemBuilder: (context, i) {
                            final item = shown[i];
                            final mod = installed[item.id];
                            return _ItemCard(
                              item: item,
                              installed: mod != null,
                              hasUpdate:
                                  mod != null && updates.containsKey(mod.id),
                              onOpen: () => showSourceItem(
                                context,
                                ref,
                                game,
                                source,
                                item.id,
                              ),
                            );
                          },
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 24),
                          child: Center(
                            child: _loading
                                ? const CircularProgressIndicator()
                                : _error != null
                                ? ErrorNotice(_error!, center: true)
                                : _hasMore
                                ? TextButton(
                                    onPressed: _loadMore,
                                    child: const Text('Load more'),
                                  )
                                : Text(
                                    'That is all.',
                                    style: theme.textTheme.bodySmall,
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.item,
    required this.installed,
    required this.hasUpdate,
    required this.onOpen,
  });

  final SourceItemSummary item;
  final bool installed;
  final bool hasUpdate;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final thumb = item.thumbnailUrl;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (thumb == null)
                    ColoredBox(color: scheme.surfaceContainerHighest)
                  else
                    Image.network(
                      thumb.toString(),
                      fit: BoxFit.cover,
                      cacheWidth: 520,
                      errorBuilder: (_, _, _) =>
                          ColoredBox(color: scheme.surfaceContainerHighest),
                    ),
                  if (installed)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(hasUpdate ? 'Update' : 'Installed'),
                        backgroundColor: hasUpdate
                            ? scheme.tertiaryContainer
                            : scheme.secondaryContainer,
                      ),
                    ),
                  if (item.mature)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Chip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Mature'),
                        backgroundColor: scheme.errorContainer,
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NamedText(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  Text(
                    [
                      ?item.category,
                      if (item.author case final a?) 'by $a',
                      if (item.likes case final l?) '♥ $l',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows one item of [source]: pictures, text, files with Install buttons,
/// and its web page.
Future<void> showSourceItem(
  BuildContext context,
  WidgetRef ref,
  GameDefinition game,
  ModSource source,
  String itemId,
) => showDialog<void>(
  context: context,
  builder: (_) => _ItemDialog(
    game: game,
    source: source,
    itemId: itemId,
    // Installs run on the caller's context: the dialog closes first.
    host: context,
    ref: ref,
  ),
);

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({
    required this.game,
    required this.source,
    required this.itemId,
    required this.host,
    required this.ref,
  });

  final GameDefinition game;
  final ModSource source;
  final String itemId;
  final BuildContext host;
  final WidgetRef ref;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  late final Future<SourceItem> _item = widget.source.item(widget.itemId);
  final _pages = PageController();
  int _image = 0;
  bool _allFiles = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// Adds [file] to the download queue; the dialog stays open.
  Future<void> _download(SourceItem item, SourceFile file) async {
    final ref = widget.ref;
    final game = widget.game;
    if (item.gameId != null && item.gameId != game.id) {
      final other = BuiltinGames.byId(item.gameId!)?.name ?? item.gameId;
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Another game?'),
          content: Text('This mod is for $other, not ${game.name}.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Install anyway'),
            ),
          ],
        ),
      );
      if (go != true) return;
    }
    if (!mounted) return;
    ref
        .read(downloadQueueProvider.notifier)
        .add(gameId: game.id, source: widget.source, item: item, file: file);
  }

  /// Closes the dialog and installs a finished download.
  Future<void> _installReady(DownloadJob job) async {
    // A second click while the dialog closes would close another one.
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
    final host = widget.host;
    Navigator.pop(context);
    if (host.mounted) {
      await installDownload(host, widget.ref, widget.game, job);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: MediaQuery.sizeOf(context).width * 0.9 > 960
            ? 960
            : MediaQuery.sizeOf(context).width * 0.9,
        height: MediaQuery.sizeOf(context).height * 0.85 > 640
            ? 640
            : MediaQuery.sizeOf(context).height * 0.85,
        child: FutureBuilder<SourceItem>(
          future: _item,
          builder: (context, snap) {
            if (snap.hasError) {
              return _ErrorPane(
                report: reportOf(
                  snap.error!,
                  snap.stackTrace,
                  where: 'Open mod page',
                  data: {'source': widget.source.id, 'item': widget.itemId},
                ),
                onOpenPage: () =>
                    openInBrowser(widget.source.pageUrl(widget.itemId)),
              );
            }
            final item = snap.data;
            if (item == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 5, child: _gallery(item, theme)),
                Expanded(flex: 4, child: _details(item, theme)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _gallery(SourceItem item, ThemeData theme) {
    final scheme = theme.colorScheme;
    if (item.images.isEmpty) {
      return ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: const Center(child: MoeIcon(MoeIcons.pictureOff)),
      );
    }
    void go(int i) => _pages.animateToPage(
      i,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        children: [
          PageView.builder(
            controller: _pages,
            itemCount: item.images.length,
            onPageChanged: (i) => setState(() => _image = i),
            itemBuilder: (_, i) => Image.network(
              item.images[i].toString(),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  const Center(child: MoeIcon(MoeIcons.pictureBroken)),
            ),
          ),
          if (item.images.length > 1) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton.filledTonal(
                onPressed: _image == 0 ? null : () => go(_image - 1),
                icon: const MoeIcon(MoeIcons.left),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: IconButton.filledTonal(
                onPressed: _image == item.images.length - 1
                    ? null
                    : () => go(_image + 1),
                icon: const MoeIcon(MoeIcons.right),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  '${_image + 1} / ${item.images.length}',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _details(SourceItem item, ThemeData theme) {
    final installedFiles = {
      for (final m in widget.ref.read(gameLibraryProvider(widget.game.id)).mods)
        if (m.source case final l?
            when l.sourceId == widget.source.id && l.itemId == item.id)
          ?l.fileId,
    };
    final small = theme.textTheme.bodySmall;
    final facts = [
      ?item.category,
      if (item.author case final a?) 'by $a',
      if (item.version case final v?) 'version $v',
      if (item.updatedAt case final u?) 'updated ${_date(u)}',
      if (item.likes case final l?) '♥ $l',
      if (item.downloads case final d?) '$d downloads',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              NamedText(item.name, style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(facts.join(' · '), style: small),
              if (item.mature)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Marked as mature on ${widget.source.name}.',
                    style: small?.copyWith(color: theme.colorScheme.error),
                  ),
                ),
              const SizedBox(height: 16),
              Text('Files', style: theme.textTheme.titleSmall),
              if (item.files.isEmpty)
                const Text('No files to download here. Open the page.'),
              Consumer(
                builder: (context, ref, _) {
                  final jobs = {
                    for (final j in ref.watch(downloadQueueProvider))
                      if (j.source.id == widget.source.id) j.file.id: j,
                  };
                  final files = newestFirst(item.files);
                  final queue = ref.read(downloadQueueProvider.notifier);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, f)
                          in (_allFiles ? files : files.take(3)).indexed)
                        _FileRow(
                          file: f,
                          latest: i == 0 && files.length > 1,
                          installed: installedFiles.contains(f.id),
                          canInstall: widget.source.supportsDirectDownload,
                          job: jobs[f.id],
                          onDownload: () => _download(item, f),
                          onInstall: _installReady,
                          onCancel: (j) => queue.cancel(j.id),
                        ),
                    ],
                  );
                },
              ),
              if (item.files.length > 3 && !_allFiles)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _allFiles = true),
                    child: Text('${item.files.length - 3} older file(s)'),
                  ),
                ),
              if (item.description.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('About', style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                SelectableText(item.description),
              ],
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'From ${widget.source.name}',
                  style: small,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton.icon(
                onPressed: () => openInBrowser(item.pageUrl),
                icon: const MoeIcon(MoeIcons.openOutside),
                label: const Text('Open page'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({
    required this.file,
    required this.latest,
    required this.installed,
    required this.canInstall,
    required this.job,
    required this.onDownload,
    required this.onInstall,
    required this.onCancel,
  });

  final SourceFile file;

  /// The newest of several files.
  final bool latest;
  final bool installed;
  final bool canInstall;

  /// The file's download, if it is in the queue.
  final DownloadJob? job;
  final VoidCallback onDownload;
  final void Function(DownloadJob job) onInstall;
  final void Function(DownloadJob job) onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall;
    final scan = file.scanResult;
    final version = file.version;
    final subtitle = [
      if (version != null)
        version.toLowerCase().startsWith('v') ? version : 'v$version',
      ?file.description,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(file.name, overflow: TextOverflow.ellipsis),
                    ),
                    if (latest) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'Latest',
                          style: small?.copyWith(
                            color: scheme.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                Text(
                  [
                    if (file.size case final s?) _size(s),
                    if (file.addedAt case final a?) _date(a),
                    if (installed) 'installed',
                    if (scan != null && scan != 'clean') 'virus scan: $scan',
                  ].join(' · '),
                  style: small,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (canInstall) _action(context),
        ],
      ),
    );
  }

  Widget _action(BuildContext context) {
    final j = job;
    if (j == null) {
      return FilledButton.tonal(
        onPressed: onDownload,
        child: Text(installed ? 'Download again' : 'Download'),
      );
    }
    return switch (j.state) {
      DownloadState.queued || DownloadState.downloading => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              value: j.state == DownloadState.queued ? 0 : j.fraction,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            j.state == DownloadState.queued
                ? 'Waiting'
                : j.fraction == null
                ? 'Downloading'
                : '${(j.fraction! * 100).round()} %',
          ),
          IconButton(
            tooltip: 'Cancel',
            onPressed: () => onCancel(j),
            icon: const MoeIcon(MoeIcons.close),
          ),
        ],
      ),
      DownloadState.ready => FilledButton(
        onPressed: () => onInstall(j),
        child: const Text('Install…'),
      ),
      DownloadState.failed => Tooltip(
        message: j.error?.message ?? 'Download failed',
        child: OutlinedButton(
          onPressed: onDownload,
          child: const Text('Retry'),
        ),
      ),
    };
  }
}

class _ErrorPane extends StatelessWidget {
  const _ErrorPane({required this.report, required this.onOpenPage});

  final ErrorReport report;
  final VoidCallback onOpenPage;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ErrorNotice(report, center: true, style: const TextStyle()),
          const SizedBox(height: 12),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton.icon(
                onPressed: onOpenPage,
                icon: const MoeIcon(MoeIcons.openOutside),
                label: const Text('Open page'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _size(int bytes) {
  if (bytes < 1 << 20) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';
}

String _date(DateTime d) {
  final l = d.toLocal();
  return '${l.year}-${l.month.toString().padLeft(2, '0')}-'
      '${l.day.toString().padLeft(2, '0')}';
}
