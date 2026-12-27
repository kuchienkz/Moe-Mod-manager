import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sources/moe_sources.dart';
import 'package:moe_sync/client.dart';
import 'package:moe_ui/moe_ui.dart';

import '../demo/demo_pictures.dart';
import '../platform/page.dart';
import '../state/link.dart';
import '../state/outbox.dart';
import '../state/remote.dart';
import '../state/sources.dart';
import 'folder_picker.dart';
import 'mod_preview.dart';

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: NamedText(text)));

/// Mods of [game] at a mod source, browsed from the phone. "Send to PC"
/// asks the PC to download and install one.
class FindScreen extends ConsumerStatefulWidget {
  const FindScreen({super.key, required this.game, required this.client});

  final GameDefinition game;
  final SyncClient client;

  @override
  ConsumerState<FindScreen> createState() => _FindScreenState();
}

class _FindScreenState extends ConsumerState<FindScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  ModSource? _source;
  SourceSort _sort = SourceSort.popular;
  final _items = <SourceItemSummary>[];
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  ErrorReport? _error;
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

  /// Looks for what is typed, best match first.
  void _find() {
    final empty = _search.text.trim().isEmpty;
    if (!empty && _sort == SourceSort.popular) {
      _sort = SourceSort.relevance;
    } else if (empty && _sort == SourceSort.relevance) {
      _sort = SourceSort.popular;
    }
    _reload();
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
      // Hidden mature mods can leave a page nearly empty.
      final mature = ref.read(matureProvider).value?.showing ?? false;
      final visible = mature
          ? _items.length
          : _items.where((i) => !i.mature).length;
      if (visible < 10 && _hasMore && _page < 4) await _loadMore();
    } catch (e, s) {
      if (!mounted || gen != _gen) return;
      setState(() {
        _error = ErrorReport.from(
          e,
          s,
          where: 'Browse mods',
          data: {
            'source': source.id,
            'game': widget.game.id,
            'query': _search.text,
            'page': _page + 1,
          },
        );
        _loading = false;
        _hasMore = false;
      });
    }
  }

  Future<void> _pasteLink() async {
    final source = _source;
    if (source == null) return;
    final clip = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!mounted) return;
    final text = TextEditingController(
      text: source.itemIdFromUrl(clip) != null ? clip.trim() : '',
    );
    final id = await showDialog<String>(
      context: context,
      builder: (c) {
        String? error;
        return StatefulBuilder(
          builder: (c, setDialog) {
            void go() {
              final id = source.itemIdFromUrl(text.text);
              if (id == null) {
                setDialog(() => error = 'That is not a mod page link.');
              } else {
                Navigator.pop(c, id);
              }
            }

            return AlertDialog(
              title: const Text('Open a mod page'),
              content: TextField(
                controller: text,
                autofocus: true,
                onSubmitted: (_) => go(),
                decoration: InputDecoration(
                  hintText: '${source.pageUrl('0')}'.replaceFirst(
                    RegExp(r'0$'),
                    '…',
                  ),
                  errorText: error,
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Cancel'),
                ),
                FilledButton(onPressed: go, child: const Text('Open')),
              ],
            );
          },
        );
      },
    );
    text.dispose();
    if (id != null && mounted) _open(id);
  }

  void _open(String itemId) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => SourceItemScreen(
        game: widget.game,
        client: widget.client,
        source: _source!,
        itemId: itemId,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    ref.watch(linkTickProvider);
    final source = _source;
    final theme = Theme.of(context);
    final matureSetting = ref.watch(matureProvider).value;
    final mature = matureSetting?.showing ?? false;
    final matureOffered = matureSetting?.unlocked ?? false;
    final shown = [
      for (final i in _items)
        if (mature || !i.mature) i,
    ];
    final hidden = _items.length - shown.length;
    final state = widget.client.mirror?.games[widget.game.id];
    final installed = {
      for (final m in state?.mods ?? const <ModSummary>[])
        if (m.source case final l? when l.sourceId == source?.id) l.itemId: m,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Find mods'),
        actions: [
          IconButton(
            tooltip: 'Open a mod page link',
            onPressed: source == null ? null : _pasteLink,
            icon: const MoeIcon(MoeIcons.link),
          ),
          PopupMenuButton<Object>(
            onSelected: (v) {
              if (v is SourceSort) {
                _sort = v;
                _reload();
              } else if (v == 'mature') {
                ref.read(matureProvider.notifier).setShow(!mature);
              }
            },
            itemBuilder: (_) => [
              for (final s in source?.sorts ?? const <SourceSort>[])
                if (s != SourceSort.relevance || _search.text.trim().isNotEmpty)
                  CheckedPopupMenuItem(
                    value: s,
                    checked: s == _sort,
                    child: Text(_sortName(s)),
                  ),
              if (matureOffered) ...[
                const PopupMenuDivider(),
                CheckedPopupMenuItem(
                  value: 'mature',
                  checked: mature,
                  child: const Text('Show mature mods'),
                ),
              ],
            ],
          ),
        ],
      ),
      body: source == null
          ? const Center(child: Text('No mod source has this game yet.'))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: SearchBox(
                    controller: _search,
                    hint: 'Search by name or character',
                    onSubmitted: (_) => _find(),
                    onClear: _find,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    '${widget.game.name} · ${_sortName(_sort)} · from ${source.name}'
                    '${hidden > 0 && matureOffered ? ' · $hidden mature hidden' : ''}',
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
                      : GridView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 220,
                                mainAxisSpacing: 10,
                                crossAxisSpacing: 10,
                                childAspectRatio: 0.78,
                              ),
                          itemCount: shown.length + (_hasMore ? 1 : 0),
                          itemBuilder: (context, i) {
                            if (i == shown.length) {
                              return const Center(
                                child: CircularProgressIndicator(),
                              );
                            }
                            final item = shown[i];
                            final mod = installed[item.id];
                            return _ItemTile(
                              client: widget.client,
                              item: item,
                              badge: mod == null
                                  ? null
                                  : mod.hasUpdate
                                  ? 'Update'
                                  : 'Installed',
                              onTap: () => _open(item.id),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}

String _sortName(SourceSort s) => switch (s) {
  SourceSort.relevance => 'Best match',
  SourceSort.popular => 'Most liked',
  SourceSort.newest => 'Newest',
  SourceSort.updated => 'Recently updated',
};

class _ItemTile extends StatelessWidget {
  const _ItemTile({
    required this.client,
    required this.item,
    required this.badge,
    required this.onTap,
  });

  final SyncClient client;
  final SourceItemSummary item;
  final String? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final thumb = item.thumbnailUrl;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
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
                    sourcePicture(
                      thumb,
                      sourceUrlViaPc(thumb, client.session),
                      fit: BoxFit.cover,
                      cacheWidth: 400,
                      errorBuilder: (_, _, _) =>
                          ColoredBox(color: scheme.surfaceContainerHighest),
                    ),
                  if (badge case final b?)
                    Positioned(
                      top: 4,
                      left: 4,
                      child: _Tag(
                        text: b,
                        color: b == 'Update'
                            ? scheme.tertiaryContainer
                            : scheme.secondaryContainer,
                      ),
                    ),
                  if (item.mature)
                    Positioned(
                      top: 4,
                      right: 4,
                      child: _Tag(text: 'Mature', color: scheme.errorContainer),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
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
                      if (item.likes case final l?)
                        '$l ${l == 1 ? 'like' : 'likes'}',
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

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(text, style: Theme.of(context).textTheme.labelSmall),
  );
}

/// One item of a mod source: pictures, files, "Send to PC".
class SourceItemScreen extends ConsumerStatefulWidget {
  const SourceItemScreen({
    super.key,
    required this.game,
    required this.client,
    required this.source,
    required this.itemId,
  });

  final GameDefinition game;
  final SyncClient client;
  final ModSource source;
  final String itemId;

  @override
  ConsumerState<SourceItemScreen> createState() => _SourceItemScreenState();
}

class _SourceItemScreenState extends ConsumerState<SourceItemScreen> {
  late final Future<SourceItem> _item = widget.source.item(widget.itemId);
  bool _allFiles = false;
  final _sending = <String>{};

  Future<void> _send(SourceItem item, SourceFile file) async {
    final remote = ref.read(remoteProvider).value;
    if (remote == null) return;
    if (item.gameId != null && item.gameId != widget.game.id) {
      final other = BuiltinGames.byId(item.gameId!)?.name ?? item.gameId;
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Another game?'),
          content: Text(
            'This mod is for $other. The PC will wait for you to decide.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Send anyway'),
            ),
          ],
        ),
      );
      if (go != true) return;
    }
    // Where it goes. An update stays where the installed copy is, so only
    // ask for a mod not here yet.
    var place = (folder: null as String?, newCharacter: null as String?);
    final state = widget.client.mirror?.games[widget.game.id];
    final mods = state?.mods ?? const <ModSummary>[];
    final installed = mods.any(
      (m) =>
          m.source?.sourceId == widget.source.id && m.source?.itemId == item.id,
    );
    if (!installed) {
      if (!mounted) return;
      final game = gameFrom(widget.game.id, state) ?? widget.game;
      final picked = await pickInstallFolder(
        context,
        modName: item.name,
        mods: mods,
        game: game,
        // A PC that does not send its characters cannot add one.
        canAddCharacter: state?.characters.isNotEmpty ?? false,
        picture: characterPictures(mods, widget.client),
      );
      if (picked == null || !mounted) return;
      place = picked;
    }
    if (!remote.online) {
      await remote.queueInstall(
        gameId: widget.game.id,
        sourceId: widget.source.id,
        itemId: item.id,
        fileId: file.id,
        title: item.name,
        folder: place.folder,
        newCharacter: place.newCharacter,
      );
      if (!mounted) return;
      _snack(
        context,
        'Queued. It goes to ${widget.client.pc.pcName} when the PC is back.',
      );
      return;
    }
    setState(() => _sending.add(file.id));
    final error = await remote.sendInstall(
      gameId: widget.game.id,
      sourceId: widget.source.id,
      itemId: item.id,
      fileId: file.id,
      title: item.name,
      folder: place.folder,
      newCharacter: place.newCharacter,
    );
    if (!mounted) return;
    setState(() => _sending.remove(file.id));
    if (error != null) {
      showError(error, context: context);
    } else {
      _snack(
        context,
        'Sent to ${widget.client.pc.pcName}. Progress shows in the library.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(linkTickProvider);
    final theme = Theme.of(context);
    final remote = ref.watch(remoteProvider).value;
    final online = remote?.online ?? false;
    final state = widget.client.mirror?.games[widget.game.id];
    final installed = [
      for (final m in state?.mods ?? const <ModSummary>[])
        if (m.source case final l?
            when l.sourceId == widget.source.id && l.itemId == widget.itemId)
          m,
    ];
    final installedFiles = {for (final m in installed) ?m.source?.fileId};
    final job = state?.installs
        .where(
          (j) => j.sourceId == widget.source.id && j.itemId == widget.itemId,
        )
        .firstOrNull;

    return Scaffold(
      appBar: AppBar(title: const Text('Mod')),
      body: FutureBuilder<SourceItem>(
        future: _item,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: ErrorNotice(
                  ErrorReport.from(
                    snap.error!,
                    snap.stackTrace,
                    where: 'Open mod page',
                    data: {'source': widget.source.id, 'item': widget.itemId},
                  ),
                  center: true,
                  style: const TextStyle(),
                ),
              ),
            );
          }
          final item = snap.data;
          if (item == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final sorted = newestFirst(item.files);
          final files = _allFiles ? sorted : sorted.take(3).toList();
          // A mature mod opened by its link while they are hidden.
          final hidePictures =
              item.mature &&
              !(ref.watch(matureProvider).value?.showing ?? false);
          return ListView(
            children: [
              if (hidePictures)
                const AspectRatio(
                  aspectRatio: 16 / 10,
                  child: Center(
                    child: Text('Pictures hidden: marked as mature.'),
                  ),
                )
              else if (item.images.isNotEmpty)
                AspectRatio(
                  aspectRatio: 16 / 10,
                  child: ColoredBox(
                    color: Colors.black,
                    child: PageView(
                      children: [
                        for (final u in item.images)
                          sourcePicture(
                            u,
                            sourceUrlViaPc(u, widget.client.session),
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => const Center(
                              child: MoeIcon(MoeIcons.pictureBroken),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NamedText(item.name, style: theme.textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      [
                        ?item.category,
                        if (item.author case final a?) 'by $a',
                        if (item.version case final v?) 'version $v',
                        if (item.likes case final l?)
                          '$l ${l == 1 ? 'like' : 'likes'}',
                        if (item.images.length > 1)
                          '${item.images.length} pictures, swipe',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                    if (installed.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: NamedText(
                          installed.any((m) => m.hasUpdate)
                              ? 'On the PC as ${installed.first.name}; this '
                                    'page has a newer version.'
                              : 'On the PC as ${installed.first.name}.',
                        ),
                      ),
                    if (remote != null)
                      ListenableBuilder(
                        listenable: remote,
                        builder: (context, _) => _QueuedLine(
                          remote: remote,
                          queued: remote.outbox.installFor(
                            widget.game.id,
                            widget.source.id,
                            widget.itemId,
                          ),
                          files: item.files,
                        ),
                      ),
                    if (job != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'PC: ${installJobText(job)}',
                          style: TextStyle(color: theme.colorScheme.tertiary),
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text('Files', style: theme.textTheme.titleSmall),
                    if (item.files.isEmpty)
                      const Text('No files to download on this page.'),
                    for (final (i, f) in files.indexed)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                f.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (i == 0 && sorted.length > 1) ...[
                              const SizedBox(width: 6),
                              _LatestBadge(),
                            ],
                          ],
                        ),
                        isThreeLine: true,
                        subtitle: Text(
                          [
                            [
                              if (f.version case final v?)
                                v.toLowerCase().startsWith('v') ? v : 'v$v',
                              ?f.description,
                            ].join(' · '),
                            [
                              if (installedFiles.contains(f.id)) 'installed',
                              if (f.size case final s?) _size(s),
                              if (f.addedAt case final a?)
                                a.toLocal().toString().substring(0, 10),
                            ].join(' · '),
                          ].where((l) => l.isNotEmpty).join('\n'),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: _sending.contains(f.id)
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : FilledButton.tonal(
                                onPressed: remote == null
                                    ? null
                                    : () => _send(item, f),
                                child: Text(
                                  online ? 'Send to PC' : 'Queue for PC',
                                ),
                              ),
                      ),
                    if (item.files.length > 3 && !_allFiles)
                      TextButton(
                        onPressed: () => setState(() => _allFiles = true),
                        child: Text('${item.files.length - 3} older file(s)'),
                      ),
                    if (!online)
                      Text(
                        '${widget.client.pc.pcName} is offline. Queued mods '
                        'go to it when it is back, and it installs them as '
                        'usual.',
                        style: theme.textTheme.bodySmall,
                      ),
                    if (item.description.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text('About', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 4),
                      SelectableText(item.description),
                    ],
                    const SizedBox(height: 16),
                    Text(
                      'From ${widget.source.name}: ${item.pageUrl}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// "Queued for the PC" with a Cancel button, when this page has an
/// install waiting.
class _QueuedLine extends StatelessWidget {
  const _QueuedLine({
    required this.remote,
    required this.queued,
    required this.files,
  });

  final RemoteControl remote;
  final QueuedInstall? queued;
  final List<SourceFile> files;

  @override
  Widget build(BuildContext context) {
    final q = queued;
    if (q == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final file = files.where((f) => f.id == q.cmd.fileId).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          MoeIcon(
            MoeIcons.waiting,
            size: 18,
            color: theme.colorScheme.tertiary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Queued for ${remote.client.pc.pcName}'
              '${file == null ? '' : ': ${file.name}'}',
              style: TextStyle(color: theme.colorScheme.tertiary),
            ),
          ),
          TextButton(
            onPressed: () => remote.cancelQueuedInstall(q),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
}

/// One line for an install the PC runs for the phone.
String installJobText(RemoteInstall j) => switch (j.state) {
  RemoteInstallState.downloading =>
    'downloading${j.progress == null ? '' : ' ${j.progress} %'}',
  RemoteInstallState.installing => 'installing',
  RemoteInstallState.waiting => j.message ?? 'waiting at the PC',
  RemoteInstallState.done => j.message ?? 'installed',
  RemoteInstallState.failed => 'failed: ${j.message ?? 'unknown error'}',
};

String _size(int bytes) {
  if (bytes < 1 << 20) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';
}

class _LatestBadge extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        'Latest',
        style: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onPrimaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
