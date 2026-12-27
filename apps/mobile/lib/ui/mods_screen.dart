import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/client.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/dismissed_installs.dart';
import '../state/remote.dart';
import '../state/theme.dart';
import '../state/viewed_game.dart';
import 'attention_screen.dart';
import 'find_screen.dart';
import 'mod_page.dart';
import 'mod_preview.dart';
import 'outbox_sheet.dart';

/// The PC's mods of one game, by character. Switches act at once while
/// online and wait in the outbox while offline.
class ModsScreen extends ConsumerStatefulWidget {
  const ModsScreen({
    super.key,
    required this.games,
    required this.game,
    required this.state,
    required this.client,
    required this.remote,
    required this.onShowDownloads,
  });

  /// Every game set up on the PC, for the menu.
  final List<(GameDefinition, GameState)> games;
  final GameDefinition game;
  final GameState state;
  final SyncClient client;
  final RemoteControl? remote;
  final VoidCallback onShowDownloads;

  @override
  ConsumerState<ModsScreen> createState() => _ModsScreenState();
}

class _ModsScreenState extends ConsumerState<ModsScreen> {
  final _search = TextEditingController();
  bool _onlyOn = false;

  /// Character id on screen ('': none); null: all.
  String? _group;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String? _charName(ModSummary m) =>
      m.characterId == null ? null : widget.game.characterName(m.characterId!);

  /// Every character with mods, by name; mods with none come last.
  Map<String, List<ModSummary>> _groups() {
    final byChar = <String, List<ModSummary>>{};
    for (final m in widget.state.mods) {
      (byChar[m.characterId ?? ''] ??= []).add(m);
    }
    final keys = byChar.keys.toList()
      ..sort((a, b) {
        if (a.isEmpty != b.isEmpty) return a.isEmpty ? 1 : -1;
        return _title(a).toLowerCase().compareTo(_title(b).toLowerCase());
      });
    return {for (final k in keys) k: byChar[k]!};
  }

  String _title(String characterId) =>
      characterId.isEmpty ? 'Other' : widget.game.characterName(characterId);

  @override
  Widget build(BuildContext context) {
    final groups = _groups();
    final q = _search.text.trim().toLowerCase();
    // A search looks at every character.
    final group = q.isEmpty && groups.containsKey(_group) ? _group : null;
    bool matches(ModSummary m) =>
        (!_onlyOn || m.active || (widget.remote?.isPending(m) ?? false)) &&
        (q.isEmpty ||
            m.name.toLowerCase().contains(q) ||
            (_charName(m)?.toLowerCase().contains(q) ?? false));
    final shown = {
      for (final MapEntry(:key, value: mods) in groups.entries)
        if (group == null || key == group)
          if (mods.where(matches).toList() case final some when some.isNotEmpty)
            key: some,
    };

    // Mod id to the names of the mods it conflicts with.
    final names = {for (final m in widget.state.mods) m.id: m.name};
    final clashing = <String, List<String>>{};
    for (final (a, b) in widget.state.conflicts) {
      (clashing[a] ??= []).add(names[b] ?? b);
      (clashing[b] ??= []).add(names[a] ?? a);
    }
    int on(String key) => groups[key]!.where((m) => m.active).length;

    // The top stays put; everything under it scrolls.
    return Column(
      children: [
        _Header(
          games: widget.games,
          game: widget.game,
          state: widget.state,
          client: widget.client,
          remote: widget.remote,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: SearchBox(
                  controller: _search,
                  hint: 'Search mods',
                  onChanged: (_) => setState(() {}),
                  onClear: () => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              OnlyOnButton(
                on: _onlyOn,
                onChanged: (v) => setState(() => _onlyOn = v),
              ),
            ],
          ),
        ),
        Expanded(
          child: CustomScrollView(
            slivers: [
              if (groups.length > 1)
                SliverToBoxAdapter(
                  child: GroupStrip(
                    selected: group,
                    onChanged: (key) => setState(() {
                      _group = key;
                      _search.clear();
                    }),
                    groups: [
                      for (final MapEntry(:key, value: mods) in groups.entries)
                        ModGroup(
                          id: key,
                          title: _title(key),
                          on: on(key),
                          total: mods.length,
                          picture: groupPicture(mods, widget.client),
                        ),
                    ],
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    children: [
                      if (widget.remote case final remote?)
                        _OutboxRow(remote: remote, client: widget.client),
                      _AttentionRow(
                        game: widget.game,
                        state: widget.state,
                        client: widget.client,
                      ),
                      _InstallRows(
                        installs: widget.state.installs,
                        onShow: widget.onShowDownloads,
                      ),
                    ],
                  ),
                ),
              ),
              if (shown.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        widget.state.mods.isEmpty
                            ? 'No mods yet. Find some, and your PC installs '
                                  'them.'
                            : q.isNotEmpty
                            ? 'Nothing matches "${_search.text.trim()}".'
                            : 'No mods are on here.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              for (final MapEntry(:key, value: mods) in shown.entries) ...[
                SliverToBoxAdapter(
                  child: GroupHeading(
                    title: _title(key),
                    on: on(key),
                    total: groups[key]!.length,
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid.builder(
                    gridDelegate: ModCard.gridDelegate,
                    itemCount: mods.length,
                    itemBuilder: (context, i) {
                      final m = mods[i];
                      return _ModTile(
                        key: ValueKey(m.id),
                        mod: m,
                        client: widget.client,
                        remote: widget.remote,
                        clash: switch (clashing[m.id]) {
                          final others? =>
                            'Conflicts with ${others.join(', ')}.',
                          null => null,
                        },
                      );
                    },
                  ),
                ),
              ],
              const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
            ],
          ),
        ),
      ],
    );
  }
}

/// The game with its menu, and Reload; or Reconnect while the PC is away.
class _Header extends ConsumerWidget {
  const _Header({
    required this.games,
    required this.game,
    required this.state,
    required this.client,
    required this.remote,
  });

  final List<(GameDefinition, GameState)> games;
  final GameDefinition game;
  final GameState state;
  final SyncClient client;
  final RemoteControl? remote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remote = this.remote;
    final choice =
        ref.watch(phoneThemeProvider).value?.choice ?? const ThemeChoice();
    final brightness = Theme.of(context).brightness;
    final style = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 54),
      padding: const EdgeInsets.symmetric(horizontal: 14),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: GameMenu(
              gameId: game.id,
              onChanged: ref.read(viewedGameProvider.notifier).set,
              status: linkText(client, running: state.running),
              footer: 'Add more games on your PC.',
              games: [
                for (final (g, s) in games)
                  (
                    game: g,
                    note: gameNote(
                      running: s.running,
                      on: s.mods.where((m) => m.active).length,
                    ),
                    colors: choice.colors(brightness, g),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (client.status == LinkStatus.online && remote != null)
            ListenableBuilder(
              listenable: remote,
              builder: (context, _) => OutlinedButton.icon(
                style: style,
                onPressed: () async {
                  final error = await remote.reload(game.id);
                  if (error != null && context.mounted) {
                    showError(error, context: context);
                  }
                },
                icon: remote.isReloading(game.id)
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const MoeIcon(MoeIcons.reload, size: 18),
                label: const Text('Reload'),
              ),
            )
          else
            OutlinedButton(
              style: style,
              onPressed: client.retryNow,
              child: const Text('Reconnect'),
            ),
        ],
      ),
    );
  }
}

/// How things are with the PC: `Running, PC connected`.
String linkText(SyncClient client, {bool running = false}) {
  String time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';
  return switch (client.status) {
    LinkStatus.online => running ? 'Running, PC connected' : 'PC connected',
    LinkStatus.connecting => 'Connecting…',
    LinkStatus.unpaired => 'Not paired',
    LinkStatus.outdated => 'Needs an update',
    _ => switch (client.syncedAt) {
      final at? => 'PC offline, last sync ${time(at)}',
      null => 'PC offline',
    },
  };
}

/// Something to know, above the mods; opens more about it.
class _NoticeRow extends StatelessWidget {
  const _NoticeRow({
    required this.icon,
    required this.color,
    required this.text,
    required this.onTap,
    this.onHide,
    this.working = false,
  });

  final MoeIconData icon;
  final Color color;
  final String text;
  final VoidCallback onTap;
  final VoidCallback? onHide;

  /// Still going on: the icon moves.
  final bool working;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: c.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.line),
        ),
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                const SizedBox(width: 14),
                MoeIcon(icon, size: 20, color: color, loop: working),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: NamedText(
                      text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                ),
                if (onHide case final onHide?)
                  IconButton(
                    tooltip: 'Hide',
                    onPressed: onHide,
                    icon: const MoeIcon(MoeIcons.close, size: 18),
                  )
                else ...[
                  MoeIcon(MoeIcons.right, color: c.sub),
                  const SizedBox(width: 10),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// `3 changes waiting for MY-PC`.
class _OutboxRow extends StatelessWidget {
  const _OutboxRow({required this.remote, required this.client});

  final RemoteControl remote;
  final SyncClient client;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: remote,
    builder: (context, _) {
      final n = remote.outbox.length;
      if (n == 0) return const SizedBox.shrink();
      return _NoticeRow(
        icon: MoeIcons.waiting,
        working: true,
        color: MoeColors.of(context).info,
        text: '$n change${n == 1 ? '' : 's'} waiting for ${client.pc.pcName}',
        onTap: () => showOutbox(context, remote, client),
      );
    },
  );
}

class _AttentionRow extends StatelessWidget {
  const _AttentionRow({
    required this.game,
    required this.state,
    required this.client,
  });

  final GameDefinition game;
  final GameState state;
  final SyncClient client;

  @override
  Widget build(BuildContext context) {
    final n = attentionOf(state, characterName: game.characterName).length;
    if (n == 0) return const SizedBox.shrink();
    return _NoticeRow(
      icon: MoeIcons.warning,
      color: MoeColors.of(context).warn,
      text: attentionLabel(n),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => AttentionScreen(gameId: game.id, client: client),
        ),
      ),
    );
  }
}

/// Installs sent from the phone that run now or failed. The Downloads page
/// has them all; hiding a failed one hides it on this phone only.
class _InstallRows extends ConsumerWidget {
  const _InstallRows({required this.installs, required this.onShow});

  final List<RemoteInstall> installs;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(dismissedInstallsProvider);
    final c = MoeColors.of(context);
    return Column(
      children: [
        for (final j in installs)
          if (j.state == RemoteInstallState.downloading ||
              j.state == RemoteInstallState.installing)
            _NoticeRow(
              icon: MoeIcons.downloads,
              working: true,
              color: c.info,
              text: '${j.title}: ${installJobText(j)}',
              onTap: onShow,
            )
          else if (j.state == RemoteInstallState.failed &&
              !hidden.contains(j.id))
            _NoticeRow(
              icon: MoeIcons.error,
              color: c.error,
              text: '${j.title}: ${installJobText(j)}',
              onTap: onShow,
              onHide: () =>
                  ref.read(dismissedInstallsProvider.notifier).dismiss([j.id]),
            ),
      ],
    );
  }
}

class _ModTile extends StatelessWidget {
  const _ModTile({
    super.key,
    required this.mod,
    required this.client,
    required this.remote,
    this.clash,
  });

  final ModSummary mod;
  final SyncClient client;
  final RemoteControl? remote;

  /// What it conflicts with, or null.
  final String? clash;

  @override
  Widget build(BuildContext context) {
    final remote = this.remote;
    if (remote == null) return _build(context, null);
    return ListenableBuilder(
      listenable: remote,
      builder: (context, _) => _build(context, remote),
    );
  }

  Future<void> _flip(BuildContext context, RemoteControl remote) async {
    final error = await remote.setEnabled(mod, !remote.shownEnabled(mod));
    if (error != null && context.mounted) showError(error, context: context);
  }

  Widget _build(BuildContext context, RemoteControl? remote) {
    final enabled = remote?.shownEnabled(mod) ?? mod.enabled;
    final queued = remote?.isQueued(mod) ?? false;
    final folderOff = mod.enabled && !mod.active;
    return ModCard(
      name: mod.name,
      characterId: mod.characterId,
      facts: modFacts(
        folderOff: folderOff,
        keys: mod.keyBindings.length,
        folder: mod.groupPath,
      ),
      picture: mod.hasPreview ? ModPreview(mod: mod, client: client) : null,
      enabled: enabled,
      active: enabled && !folderOff,
      folderOff: folderOff,
      clash: clash,
      hasUpdate: mod.hasUpdate,
      waiting: queued,
      busy: !queued && (remote?.isPending(mod) ?? false),
      onOpen: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) =>
              ModPage(gameId: mod.gameId, modId: mod.id, client: client),
        ),
      ),
      onToggle: remote == null ? null : (_) => _flip(context, remote),
    );
  }
}
