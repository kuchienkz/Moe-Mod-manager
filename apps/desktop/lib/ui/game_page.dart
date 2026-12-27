import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/attention.dart';
import '../state/errors.dart';
import '../state/game_bridge.dart';
import '../state/game_library.dart';
import '../state/previews.dart';
import '../state/running_games.dart';
import '../state/settings.dart';
import '../state/shell.dart';
import '../state/sources.dart';
import '../state/sync.dart';
import 'browse_page.dart';
import 'dropped_folders_bar.dart';
import 'install_flow.dart';
import 'looks_dialog.dart';
import 'mod_dialogs.dart';
import 'mod_panel.dart';
import 'mod_picture.dart';
import 'profile_menu.dart';
import 'profiles_dialog.dart';
import 'rebuild_dialog.dart';
import 'undo_bar.dart';

enum _GroupBy { character, folder }

String _count(int n, String what) => '$n $what${n == 1 ? '' : 's'}';

/// One game: setup if no Mods folder yet, otherwise the mod grid.
class GamePage extends ConsumerWidget {
  const GamePage({super.key, required this.game});

  final GameDefinition game;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return switch (settings) {
      AsyncData(:final value) when value.modsRoots[game.id] == null => _Setup(
        game: game,
      ),
      AsyncData() => _Library(game: game),
      AsyncError(:final error, :final stackTrace) => Center(
        child: ErrorNotice(
          reportOf(
            error,
            stackTrace,
            where: 'Load settings',
            message: 'Could not load the settings: ${briefError(error)}',
          ),
          center: true,
        ),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

Future<void> _pickFolder(WidgetRef ref, GameDefinition game) async {
  final current = ref.read(settingsProvider).value?.modsRoots[game.id];
  final path = await getDirectoryPath(
    confirmButtonText: 'Use this folder',
    initialDirectory: current ?? detectModsRoot(game),
  );
  if (path != null) {
    await ref.read(settingsProvider.notifier).setModsRoot(game.id, path);
  }
}

class _Setup extends ConsumerWidget {
  const _Setup({required this.game});

  final GameDefinition game;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detected = detectModsRoot(game);
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MoeIcon(
              MoeIcons.folder,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(game.name, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(
              'Choose the ${game.importer} Mods folder, usually '
              r'XXMI Launcher\'
              '${game.importer}'
              r'\Mods.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            if (detected != null) ...[
              FilledButton.icon(
                onPressed: () => ref
                    .read(settingsProvider.notifier)
                    .setModsRoot(game.id, detected),
                icon: const MoeIcon(MoeIcons.sparkle),
                label: const Text('Use detected folder'),
              ),
              const SizedBox(height: 4),
              Text(detected, style: theme.textTheme.bodySmall),
              const SizedBox(height: 16),
            ],
            OutlinedButton.icon(
              onPressed: () => _pickFolder(ref, game),
              icon: const MoeIcon(MoeIcons.folder),
              label: const Text('Choose folder…'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Library extends ConsumerStatefulWidget {
  const _Library({required this.game});

  final GameDefinition game;

  @override
  ConsumerState<_Library> createState() => _LibraryState();
}

class _LibraryState extends ConsumerState<_Library> {
  final _search = TextEditingController();
  bool _onlyOn = false;
  _GroupBy _groupBy = _GroupBy.character;

  /// Key of the character or folder on screen; null: all.
  String? _group;

  /// The mod last opened. Until then, or once it is gone, the first shown.
  String? _selected;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  GameLibraryController get _controller =>
      ref.read(gameLibraryProvider(widget.game.id).notifier);

  void _report(ErrorReport? error) {
    if (error == null || !mounted) return;
    showError(error, context: context);
  }

  String? _characterName(LibraryMod m) => m.characterId == null
      ? null
      : ref.read(gameProvider(widget.game.id)).characterName(m.characterId!);

  /// Splits [mods] into headed sections by folder or by character.
  List<_Section> _sections(List<LibraryMod> mods) {
    if (_groupBy == _GroupBy.folder) {
      // Mods arrive sorted by folder, so folders are runs.
      final sections = <_Section>[];
      for (final m in mods) {
        if (sections.isEmpty ||
            sections.last.key != (m.groupRelativePath ?? '')) {
          final segments = m.groupRelativePath?.split('/') ?? const <String>[];
          sections.add(
            _Section(
              key: m.groupRelativePath ?? '',
              title: segments.isEmpty ? 'Mods folder' : segments.last,
              subtitle: segments.length > 1
                  ? segments.sublist(0, segments.length - 1).join(' / ')
                  : null,
            ),
          );
        }
        sections.last.mods.add(m);
      }
      return sections;
    }

    final byChar = <String, _Section>{};
    for (final m in mods) {
      final key = m.characterId ?? '';
      byChar
          .putIfAbsent(
            key,
            () => _Section(
              key: key,
              title: key.isEmpty ? 'Other' : _characterName(m)!,
              subtitle: key.isEmpty
                  ? 'Right-click a mod to set its character'
                  : null,
            ),
          )
          .mods
          .add(m);
    }
    final sections = byChar.values.toList()
      ..sort((a, b) {
        if (a.key.isEmpty != b.key.isEmpty) return a.key.isEmpty ? 1 : -1;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    for (final s in sections) {
      s.mods.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    }
    return sections;
  }

  static const _archiveTypes = XTypeGroup(
    label: 'Mod archives',
    extensions: ['zip', '7z', 'rar'],
  );

  /// Installs each of [paths] (archives or folders), one dialog at a time.
  Future<void> _install(List<String> paths) =>
      installPaths(context, ref, widget.game, paths);

  Future<void> _pickArchives() async {
    final files = await openFiles(
      acceptedTypeGroups: const [_archiveTypes],
      confirmButtonText: 'Install',
    );
    await _install([for (final f in files) f.path]);
  }

  Future<void> _pickModFolder() async {
    final dir = await getDirectoryPath(
      confirmButtonText: 'Install this folder',
    );
    if (dir != null) await _install([dir]);
  }

  /// Every action for [mod], as a menu at a global position.
  Future<void> _showModMenu(LibraryMod mod, Offset at) async {
    final picked = await showMenu<ModAction>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: [
        PopupMenuItem(
          value: ModAction.toggle,
          child: Text(mod.enabled ? 'Turn off' : 'Turn on'),
        ),
        const PopupMenuItem(
          value: ModAction.character,
          child: Text('Set character…'),
        ),
        const PopupMenuItem(
          value: ModAction.preview,
          child: Text('Set preview…'),
        ),
        const PopupMenuItem(value: ModAction.looks, child: Text('Looks…')),
        const PopupMenuItem(
          value: ModAction.rebuild,
          child: Text('Rebuild previews…'),
        ),
        const PopupMenuDivider(),
        if (mod.source != null) ...[
          PopupMenuItem(
            value: ModAction.item,
            child: Text(
              ref
                      .read(modUpdatesProvider(widget.game.id))
                      .updates
                      .containsKey(mod.id)
                  ? 'Update…'
                  : 'Show mod page here…',
            ),
          ),
          const PopupMenuItem(
            value: ModAction.page,
            child: Text('Open mod page'),
          ),
          const PopupMenuItem(
            value: ModAction.unlink,
            child: Text('Unlink mod page'),
          ),
        ] else
          const PopupMenuItem(
            value: ModAction.link,
            child: Text('Link mod page…'),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: ModAction.open, child: Text('Open folder')),
        const PopupMenuItem(value: ModAction.remove, child: Text('Remove…')),
      ],
    );
    if (picked != null && mounted) await _act(mod, picked);
  }

  Future<void> _act(LibraryMod mod, ModAction action) async {
    switch (action) {
      case ModAction.toggle:
        await _setEnabled(mod, !mod.enabled);
      case ModAction.character:
        final c = await showCharacterPicker(
          context,
          game: ref.read(gameProvider(widget.game.id)),
          modName: mod.name,
          current: mod.characterId,
          byUser: _controller.hasPickedCharacter(mod),
          add: _controller.addCharacter,
          detected: _controller.detectedCharacter(mod),
          picture: characterPictures(
            ref.read(gameLibraryProvider(widget.game.id)).mods,
            ref.read(previewsProvider(widget.game.id)),
          ),
        );
        if (c == null) return;
        await _controller.setCharacter(mod, c == pickAutomatic ? null : c);
      case ModAction.preview:
        final file = await openFile(
          acceptedTypeGroups: const [
            XTypeGroup(
              label: 'Images',
              extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif'],
            ),
          ],
          confirmButtonText: 'Use as preview',
        );
        if (file != null) _report(await _controller.setPreview(mod, file.path));
      case ModAction.looks:
        await showLooks(context, widget.game.id, mod);
      case ModAction.rebuild:
        await rebuildModPreviews(context, ref, widget.game.id, mod);
      case ModAction.item:
        final link = mod.source!;
        final source = sourceById(ref.read(modSourcesProvider), link.sourceId);
        if (source == null) {
          _report(ErrorReport('Unknown mod source: ${link.sourceId}'));
        } else {
          await showSourceItem(context, ref, widget.game, source, link.itemId);
        }
      case ModAction.page:
        final link = mod.source!;
        final source = sourceById(ref.read(modSourcesProvider), link.sourceId);
        if (source != null) await openInBrowser(source.pageUrl(link.itemId));
      case ModAction.unlink:
        _report(await _controller.setSourceLink(mod, null));
      case ModAction.link:
        final link = await _askLink(mod);
        if (link == null) return;
        _report(await _controller.setSourceLink(mod, link));
        await ref.read(modUpdatesProvider(widget.game.id).notifier).check();
      case ModAction.open:
        _openInExplorer(mod.absolutePath);
      case ModAction.remove:
        if (await confirmRemove(context, mod)) {
          _report(await _controller.remove(mod));
        }
    }
  }

  /// Undoes the last change. Undoing an install or update throws the new
  /// files away, so that asks first.
  Future<void> _undo() async {
    final ops = await ref.read(modOpsProvider.future);
    final op = ops.undoable(gameId: widget.game.id);
    if (op == null || !mounted) return;
    if (op.undoDiscards) {
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Undo "${op.label}"?'),
          content: const Text(
            'The files it installed are deleted. A mod it replaced comes '
            'back.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Undo'),
            ),
          ],
        ),
      );
      if (go != true) return;
    }
    _report(await _controller.undo());
  }

  void _goTo(PcPage page) => ref.read(pcPageProvider.notifier).show(page);

  /// Turns [mod] on or off, and says which others that turned off.
  Future<void> _setEnabled(LibraryMod mod, bool on) async {
    final id = widget.game.id;
    final before = {
      for (final m in ref.read(gameLibraryProvider(id)).mods)
        if (m.enabled && m.id != mod.id) m.id,
    };
    final error = await _controller.setEnabled(mod, on);
    if (!mounted) return;
    if (error != null) {
      _report(error);
      return;
    }
    final off = [
      for (final m in ref.read(gameLibraryProvider(id)).mods)
        if (!m.enabled && before.contains(m.id)) m.name,
    ];
    if (off.isEmpty) return;
    showUndoBar(
      context,
      id,
      '${mod.name} is on. Turned off ${off.join(', ')}: '
      '${off.length == 1 ? 'it changes' : 'they change'} the same parts.',
    );
  }

  /// Brings the game to the front and presses its reload key.
  Future<void> _reload() async {
    final bridge = ref.read(gameBridgeProvider);
    final outcome = await bridge.reload(widget.game.id, toFront: true);
    final key = await bridge.reloadKey(widget.game.id);
    final why = GameBridge.explain(outcome, key.label);
    if (why == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(why)));
  }

  /// Asks for the page [mod] came from. The link's date is today's state
  /// of the page: the user is taken to have that version.
  Future<SourceLink?> _askLink(LibraryMod mod) async {
    final sources = ref.read(modSourcesProvider);
    final text = TextEditingController();
    String? error;
    final link = await showDialog<SourceLink>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setDialog) {
          void submit() {
            final l = linkFromUrl(sources, widget.game.id, text.text);
            if (l == null) {
              setDialog(() => error = 'That is not a mod page link.');
            } else {
              Navigator.pop(c, l);
            }
          }

          return AlertDialog(
            title: NamedText('Link ${mod.name}'),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Paste the page you got this mod from. The app then '
                    'tells you when the page has a newer version.',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: text,
                    autofocus: true,
                    onSubmitted: (_) => submit(),
                    decoration: InputDecoration(
                      hintText: 'https://gamebanana.com/mods/…',
                      errorText: error,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
              FilledButton(onPressed: submit, child: const Text('Link')),
            ],
          );
        },
      ),
    );
    text.dispose();
    if (link == null) return null;
    return withBaseline(sources, link);
  }

  /// The panel of one mod; follows its changes.
  Widget _panel(String? modId) => Consumer(
    builder: (context, ref, _) {
      final id = widget.game.id;
      final lib = ref.watch(gameLibraryProvider(id));
      final mod = lib.mods.where((m) => m.id == modId).firstOrNull;
      if (mod == null) {
        return Center(
          child: lib.scanning ? null : const Text('No mod selected.'),
        );
      }
      final names = {for (final m in lib.mods) m.id: m.name};
      return ModPanel(
        key: ValueKey(mod.id),
        gameId: id,
        mod: mod,
        characterName: _characterName(mod),
        conflictsWith: [
          for (final other in lib.conflictsByMod[mod.id] ?? const [])
            names[other] ?? other,
        ],
        hasUpdate: ref
            .watch(modUpdatesProvider(id))
            .updates
            .containsKey(mod.id),
        builtPreviewPath: ref
            .watch(previewsProvider(id))
            .byMod[mod.id]
            ?.basePath,
        onToggle: (v) => _setEnabled(mod, v),
        onAction: (a) => _act(mod, a),
        onMenu: (at) => _showModMenu(mod, at),
        onConflicts: () {
          // From the dialog, where there is no room for the panel.
          if (ModalRoute.of(context) is PopupRoute) Navigator.pop(context);
          _goTo(PcPage.attention);
        },
      );
    },
  );

  /// Opens [mod] in the panel, or in a dialog where there is no room for one.
  void _open(LibraryMod mod, {required bool beside}) {
    setState(() => _selected = mod.id);
    if (beside) return;
    showDialog<void>(
      context: context,
      builder: (c) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 720),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(c),
                    icon: const MoeIcon(MoeIcons.close),
                  ),
                ),
              ),
              Expanded(child: _panel(mod.id)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final lib = ref.watch(gameLibraryProvider(game.id));
    final previews = ref.watch(previewsProvider(game.id));
    final theme = Theme.of(context);
    final c = MoeColors.of(context);

    // Mods arrive sorted by folder, so both ways to group are cheap.
    final groups = _sections(lib.mods);
    final query = _search.text.trim().toLowerCase();
    // A search looks everywhere.
    final group = query.isEmpty && groups.any((g) => g.key == _group)
        ? _group
        : null;
    bool matches(LibraryMod m) =>
        (!_onlyOn || m.active) &&
        (query.isEmpty ||
            m.name.toLowerCase().contains(query) ||
            m.relativePath.toLowerCase().contains(query) ||
            (_characterName(m)?.toLowerCase().contains(query) ?? false));
    final sections = [
      for (final g in groups)
        if (group == null || g.key == group)
          if (g.where(matches) case final shown when shown.mods.isNotEmpty)
            shown,
    ];
    final selected = lib.mods.any((m) => m.id == _selected)
        ? _selected
        : sections.firstOrNull?.mods.first.id;

    void pick(String? key) => setState(() {
      _group = key;
      _search.clear();
    });
    final entries = [
      for (final g in groups)
        ModGroup(
          id: g.key,
          title: g.title,
          on: g.on,
          total: g.mods.length,
          picture: groupPicture(g.mods, previews),
        ),
    ];

    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TopBar(
            game: game,
            search: _search,
            onSearch: () => setState(() {}),
            onlyOn: _onlyOn,
            onOnlyOn: (v) => setState(() => _onlyOn = v),
            onReload: _reload,
            onUndo: _undo,
            onInstall: _pickArchives,
            more: _more(lib),
          ),
          DroppedFoldersBar(game: game),
          if (lib.error != null)
            _Banner(
              color: theme.colorScheme.errorContainer,
              text: lib.error!.message,
              report: lib.error,
            ),
          if (lib.issues.isNotEmpty)
            _Banner(
              color: theme.colorScheme.tertiaryContainer,
              text:
                  '${lib.issues.length} problem(s) while scanning: '
                  '${lib.issues.take(3).join('; ')}',
            ),
          if (previews.busy)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: Row(
                children: [
                  const SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Building pictures, ${previews.done + 1} of '
                    '${previews.total}',
                    style: theme.textTheme.bodySmall?.copyWith(color: c.sub),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: lib.mods.isEmpty
                ? lib.scanning
                      ? const Center(child: CircularProgressIndicator())
                      : _NoMods(
                          onInstall: _pickArchives,
                          onFind: () => _goTo(PcPage.find),
                        )
                : LayoutBuilder(
                    builder: (context, box) {
                      // The panel, and room for two cards beside it. The
                      // list of characters goes first when it gets tight.
                      final beside = box.maxWidth >= ModPanel.width + 460;
                      final list = box.maxWidth >= ModPanel.width + 460 + 236;
                      final cards = _cards(
                        lib,
                        previews,
                        sections,
                        selected: beside ? selected : null,
                        onOpen: (m) => _open(m, beside: beside),
                      );
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (list)
                            SizedBox(
                              width: 236,
                              child: Padding(
                                padding: const EdgeInsets.only(left: 16),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _groupSwitch(),
                                    const SizedBox(height: 12),
                                    Expanded(
                                      child: GroupList(
                                        groups: entries,
                                        selected: group,
                                        onChanged: pick,
                                        on: lib.activeCount,
                                        total: lib.mods.length,
                                      ),
                                    ),
                                    ProfileMenu(game: game),
                                    const SizedBox(height: 16),
                                  ],
                                ),
                              ),
                            ),
                          Expanded(
                            child: list
                                ? cards
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      GroupStrip(
                                        groups: entries,
                                        selected: group,
                                        onChanged: pick,
                                      ),
                                      Expanded(child: cards),
                                    ],
                                  ),
                          ),
                          if (beside)
                            Container(
                              width: ModPanel.width,
                              decoration: BoxDecoration(
                                border: Border(left: BorderSide(color: c.line)),
                              ),
                              child: _panel(selected),
                            ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _groupSwitch() => SegmentedButton<_GroupBy>(
    showSelectedIcon: false,
    style: SegmentedButton.styleFrom(
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 6),
    ),
    segments: const [
      ButtonSegment(
        value: _GroupBy.character,
        label: Text('Characters', maxLines: 1),
      ),
      ButtonSegment(
        value: _GroupBy.folder,
        label: Text('Folders', maxLines: 1),
      ),
    ],
    selected: {_groupBy},
    onSelectionChanged: (s) => _groupMods(s.single),
  );

  void _groupMods(_GroupBy by) => setState(() {
    _groupBy = by;
    _group = null;
  });

  Widget _cards(
    GameLibraryState lib,
    PreviewsState previews,
    List<_Section> sections, {
    required String? selected,
    required ValueChanged<LibraryMod> onOpen,
  }) {
    final updates = ref.watch(modUpdatesProvider(widget.game.id)).updates;
    final conflictsByMod = lib.conflictsByMod;
    final names = {for (final m in lib.mods) m.id: m.name};
    final quiet = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: MoeColors.of(context).sub);

    if (sections.isEmpty) {
      final searching = _search.text.trim().isNotEmpty;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              searching
                  ? 'Nothing matches "${_search.text.trim()}".'
                  : 'No mods are on here.',
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => setState(() {
                _search.clear();
                _onlyOn = false;
              }),
              child: Text(searching ? 'Clear search' : 'Show all'),
            ),
          ],
        ),
      );
    }

    return CustomScrollView(
      slivers: [
        for (final section in sections) ...[
          SliverToBoxAdapter(
            child: GroupHeading(
              title: section.title,
              note: section.subtitle,
              on: section.on,
              total: section.total,
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            sliver: SliverGrid.builder(
              gridDelegate: ModCard.gridDelegate,
              itemCount: section.mods.length,
              itemBuilder: (context, i) {
                final mod = section.mods[i];
                final clash = conflictsByMod[mod.id];
                return ModCard(
                  key: ValueKey(mod.id),
                  name: mod.name,
                  characterId: mod.characterId,
                  facts: modFacts(
                    character: _groupBy == _GroupBy.character
                        ? null
                        : _characterName(mod),
                    folderOff: !mod.groupEnabled,
                    keys: mod.keyBindings.length,
                    folder: mod.groupRelativePath,
                  ),
                  picture: modPicture(mod, previews.byMod[mod.id]?.basePath),
                  path: mod.relativePath,
                  enabled: mod.enabled,
                  active: mod.active,
                  folderOff: !mod.groupEnabled,
                  selected: mod.id == selected,
                  clash: clash == null || clash.isEmpty
                      ? null
                      : 'Conflicts with '
                            '${clash.map((id) => names[id] ?? id).join(', ')}.',
                  hasUpdate: updates.containsKey(mod.id),
                  onOpen: () => onOpen(mod),
                  onToggle: (v) => _setEnabled(mod, v),
                  onMenu: (at) => _showModMenu(mod, at),
                );
              },
            ),
          ),
        ],
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Text(
              [
                '${lib.modsRoot}',
                if (lib.ignoredFolders.isNotEmpty)
                  '${_count(lib.ignoredFolders.length, 'folder')} without a mod in '
                      '${lib.ignoredFolders.length == 1 ? 'it' : 'them'}',
                if (!previews.busy && previews.stale.isNotEmpty)
                  '${_count(previews.stale.length, 'mod')} without current pictures '
                      '(More, Rebuild previews)',
              ].join(' · '),
              style: quiet,
            ),
          ),
        ),
      ],
    );
  }

  /// The menu with what is needed less often.
  Widget _more(GameLibraryState lib) {
    final game = widget.game;
    return PopupMenuButton<VoidCallback>(
      tooltip: 'More',
      icon: const MoeIcon(MoeIcons.more),
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: _pickModFolder,
          child: const Text('Install from a folder…'),
        ),
        PopupMenuItem(
          value: () {
            _goTo(PcPage.attention);
            ref.read(modUpdatesProvider(game.id).notifier).check();
          },
          child: const Text('Check for updates'),
        ),
        PopupMenuItem(
          value: () => showProfiles(context, game),
          child: const Text('Profiles…'),
        ),
        PopupMenuItem(
          value: () => _groupMods(
            _groupBy == _GroupBy.folder ? _GroupBy.character : _GroupBy.folder,
          ),
          child: Text(
            _groupBy == _GroupBy.folder
                ? 'Group by character'
                : 'Group by folder',
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          enabled: !lib.scanning,
          value: _controller.rescan,
          child: const Text('Rescan'),
        ),
        PopupMenuItem(
          value: () => rebuildGamePreviews(context, ref, game),
          child: const Text('Rebuild previews…'),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          enabled: lib.modsRoot != null,
          value: () => _openInExplorer(lib.modsRoot!),
          child: const Text('Open Mods folder'),
        ),
        PopupMenuItem(
          value: () => _pickFolder(ref, game),
          child: const Text('Change Mods folder…'),
        ),
        PopupMenuItem(
          value: () =>
              ref.read(settingsProvider.notifier).setModsRoot(game.id, null),
          child: const Text('Forget Mods folder'),
        ),
      ],
    );
  }
}

/// Search, what needs a look, the game's state with Reload, and Install.
class _TopBar extends ConsumerWidget {
  const _TopBar({
    required this.game,
    required this.search,
    required this.onSearch,
    required this.onlyOn,
    required this.onOnlyOn,
    required this.onReload,
    required this.onUndo,
    required this.onInstall,
    required this.more,
  });

  final GameDefinition game;
  final TextEditingController search;
  final VoidCallback onSearch;
  final bool onlyOn;
  final ValueChanged<bool> onOnlyOn;
  final VoidCallback onReload;
  final VoidCallback onUndo;
  final VoidCallback onInstall;
  final Widget more;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = MoeColors.of(context);
    final attention = ref.watch(attentionProvider(game.id)).length;
    final undo = ref.watch(
      gameLibraryProvider(game.id).select((s) => s.undoLabel),
    );
    final running = ref.watch(
      runningGamesProvider.select((s) => s.contains(game.id)),
    );
    ref.watch(syncChangesProvider);
    final phone =
        ref.watch(syncServerProvider).value?.sessions.isNotEmpty ?? false;
    final status =
        '${game.short} ${running ? 'running' : 'not running'}'
        '${phone ? ', phone connected' : ''}';
    final outlined = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 14),
    );

    return LayoutBuilder(
      builder: (context, box) {
        // Larger text needs more room for the same words.
        final room = box.maxWidth / MediaQuery.textScalerOf(context).scale(1);
        final full = room >= 1180;
        final words = room >= 760;
        // Too narrow for the search between the buttons: a row of its own.
        final oneRow = room >= 620;
        final searchBox = SearchBox(
          controller: search,
          hint: 'Search mods or characters',
          onChanged: (_) => onSearch(),
          onClear: onSearch,
        );
        final bar = Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    if (oneRow) ...[
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 380),
                          child: searchBox,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    OnlyOnButton(on: onlyOn, onChanged: onOnlyOn),
                    const SizedBox(width: 10),
                  ],
                ),
              ),
              if (attention > 0) ...[
                Tooltip(
                  message: full ? '' : attentionLabel(attention),
                  child: OutlinedButton.icon(
                    style: outlined,
                    onPressed: () => ref
                        .read(pcPageProvider.notifier)
                        .show(PcPage.attention),
                    icon: MoeIcon(
                      MoeIcons.warning,
                      size: 20,
                      color: c.warn,
                      semanticLabel: full ? null : 'Needs attention',
                    ),
                    label: Text(
                      full ? attentionLabel(attention) : '$attention',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              if (full)
                _Status(
                  text: status,
                  running: running,
                  phone: phone,
                  onReload: running ? onReload : null,
                )
              else
                PlayOnPress(
                  builder: (context, trigger, wrap) => IconButton(
                    tooltip: running ? 'Reload ($status)' : status,
                    onPressed: wrap(running ? onReload : null),
                    icon: MoeIcon(MoeIcons.reload, trigger: trigger),
                  ),
                ),
              const SizedBox(width: 4),
              PlayOnPress(
                builder: (context, trigger, wrap) => IconButton(
                  tooltip: undo == null ? 'Nothing to undo' : 'Undo: $undo',
                  onPressed: wrap(undo == null ? null : onUndo),
                  icon: MoeIcon(MoeIcons.undo, trigger: trigger),
                ),
              ),
              more,
              const SizedBox(width: 6),
              if (words)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                  ),
                  onPressed: onInstall,
                  icon: const MoeIcon(MoeIcons.install, size: 20),
                  label: const Text('Install mod'),
                )
              else
                IconButton.filled(
                  tooltip: 'Install mod',
                  onPressed: onInstall,
                  icon: const MoeIcon(MoeIcons.install),
                ),
            ],
          ),
        );
        if (oneRow) return bar;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            bar,
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: searchBox,
            ),
          ],
        );
      },
    );
  }
}

/// `ZZZ running, phone connected` with the Reload button.
class _Status extends StatelessWidget {
  const _Status({
    required this.text,
    required this.running,
    required this.phone,
    required this.onReload,
  });

  final String text;
  final bool running;
  final bool phone;
  final VoidCallback? onReload;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    return Container(
      height: 44,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                MoeIcon(
                  phone ? MoeIcons.phone : MoeIcons.game,
                  size: 18,
                  color: running ? c.ok : c.sub,
                ),
                const SizedBox(width: 8),
                Text(
                  text,
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(color: running ? c.text : c.sub),
                ),
              ],
            ),
          ),
          PlayOnPress(
            builder: (context, trigger, wrap) => TextButton.icon(
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                backgroundColor: c.card,
                shape: const RoundedRectangleBorder(),
              ),
              onPressed: wrap(onReload),
              icon: MoeIcon(MoeIcons.reload, size: 18, trigger: trigger),
              label: const Text('Reload'),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoMods extends StatelessWidget {
  const _NoMods({required this.onInstall, required this.onFind});

  final VoidCallback onInstall;
  final VoidCallback onFind;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = MoeColors.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MoeIcon(MoeIcons.mods, size: 56, color: c.sub),
          const SizedBox(height: 12),
          Text('No mods yet', style: text.titleMedium),
          Text(
            'Drop an archive or a folder here, or find one online.',
            style: text.bodyMedium?.copyWith(color: c.sub),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton(
                onPressed: onInstall,
                child: const Text('Install mod'),
              ),
              const SizedBox(width: 8),
              OutlinedButton(onPressed: onFind, child: const Text('Find mods')),
            ],
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.color, required this.text, this.report});

  final Color color;
  final String text;

  /// Adds a "Copy detail" button.
  final ErrorReport? report;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
            child: NamedText(
              text,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (report case final report?)
            TextButton.icon(
              onPressed: () => copyErrorDetail(
                report,
                messenger: ScaffoldMessenger.maybeOf(context),
              ),
              icon: const MoeIcon(MoeIcons.copy, size: 16),
              label: const Text('Copy detail'),
            ),
        ],
      ),
    );
  }
}

void _openInExplorer(String path) {
  // Explorer exits with 1 even on success; nothing to check.
  Process.run('explorer.exe', [path]);
}

/// Mods of one character or folder.
class _Section {
  _Section({required this.key, required this.title, this.subtitle, this.of});

  final String key;
  final String title;
  final String? subtitle;
  final List<LibraryMod> mods = [];

  /// The whole group, when this is what a search left of it.
  final _Section? of;

  int get on => (of ?? this).mods.where((m) => m.active).length;
  int get total => (of ?? this).mods.length;

  _Section where(bool Function(LibraryMod) test) =>
      _Section(key: key, title: title, subtitle: subtitle, of: this)
        ..mods.addAll(mods.where(test));
}
