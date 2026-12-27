import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_ui/moe_ui.dart';

import '../dev/key_press_test_panel.dart';
import '../dev/toast_test_panel.dart';
import '../platform/app_window.dart';
import '../state/downloads.dart';
import '../state/game_bridge.dart';
import '../state/game_library.dart';
import '../state/remote_installs.dart';
import '../state/running_games.dart';
import '../state/settings.dart';
import '../state/shell.dart';
import '../state/sync.dart';
import '../state/viewed_game.dart';
import 'attention_page.dart';
import 'browse_page.dart';
import 'downloads_page.dart';
import 'game_page.dart';
import 'install_flow.dart';
import 'page_frame.dart';
import 'phone_page.dart';
import 'settings_page.dart';

/// The window: a rail with the game and the pages, and the page on screen.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  /// Pages opened so far, kept as they were left.
  final _open = <(PcPage, String?)>[];
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    // Tell the window what minimizing does, now and on every change.
    ref.listenManual(settingsProvider.select((s) => s.value?.minimizeToTray), (
      _,
      on,
    ) {
      if (on != null) AppWindow.setMinimizeToTray(on);
    }, fireImmediately: true);
  }

  Widget _page((PcPage, String?) at) {
    final (page, gameId) = at;
    final game = BuiltinGames.byId(gameId ?? '');
    return switch (page) {
      PcPage.mods => GamePage(game: game!),
      PcPage.find => BrowsePage(game: game!),
      PcPage.downloads => DownloadsPage(game: game!),
      PcPage.attention => AttentionPage(game: game!),
      PcPage.settings => const SettingsPage(),
      PcPage.phone => const PhonePage(),
      PcPage.tools => const SingleChildScrollView(
        child: PageColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeading(
                title: 'Test tools',
                text: 'Check the in-game notice and key presses.',
                back: PcPage.settings,
              ),
              ToastTestPanel(),
              KeyPressTestPanel(),
            ],
          ),
        ),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    // Start the phone link with the app, not when its page opens.
    ref.watch(syncServerProvider);
    // Starts the elevated key helper if the user turned it on (UAC).
    ref.watch(elevatedHelperProvider);
    final page = ref.watch(pcPageProvider);
    final gameId = ref.watch(viewedGameProvider);
    final game = BuiltinGames.byId(gameId ?? '');
    final at = (page, page.perGame ? gameId : null);
    if (!_open.contains(at)) _open.add(at);
    final canDrop =
        gameId != null &&
        ref.watch(gameLibraryProvider(gameId).select((s) => s.modsRoot)) !=
            null;

    // Files dropped anywhere go to the game on screen.
    return DropTarget(
      enable: canDrop,
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: (d) {
        setState(() => _dragging = false);
        installPaths(context, ref, game!, [for (final f in d.files) f.path]);
      },
      child: Stack(
        children: [
          Scaffold(
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _Rail(),
                Expanded(
                  child: IndexedStack(
                    index: _open.indexOf(at),
                    sizing: StackFit.expand,
                    children: [
                      for (final o in _open)
                        KeyedSubtree(key: ValueKey(o), child: _page(o)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_dragging && game != null)
            Positioned.fill(child: _DropHint(game: game)),
        ],
      ),
    );
  }
}

class _Rail extends ConsumerWidget {
  const _Rail();

  static const _pages = [
    (PcPage.mods, MoeIcons.mods, 'Mods'),
    (PcPage.find, MoeIcons.find, 'Find'),
    (PcPage.downloads, MoeIcons.downloads, 'Downloads'),
    (PcPage.settings, MoeIcons.settings, 'Settings'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final root = ref.watch(pcPageProvider.select((p) => p.root));
    final gameId = ref.watch(viewedGameProvider);
    final running = ref.watch(runningGamesProvider);
    final choice =
        ref.watch(settingsProvider.select((s) => s.value?.theme)) ??
        const ThemeChoice();
    final downloading =
        ref.watch(
          downloadQueueProvider.select(
            (jobs) => jobs.any(
              (j) => j.gameId == gameId && j.state == DownloadState.downloading,
            ),
          ),
        ) ||
        ref.watch(
          remoteInstallsProvider.select(
            (jobs) => jobs.any(
              (j) =>
                  j.gameId == gameId &&
                  j.state == RemoteInstallState.downloading,
            ),
          ),
        );
    final waiting =
        ref
            .watch(downloadQueueProvider)
            .where((j) => j.gameId == gameId)
            .length +
        ref
            .watch(remoteInstallsProvider)
            .where(
              (j) => j.gameId == gameId && j.state != RemoteInstallState.done,
            )
            .length;

    return Container(
      width: 92,
      color: MoeColors.of(context).rail,
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: MoeLogo(size: 44)),
          const SizedBox(height: 16),
          GameMenu(
            compact: true,
            gameId: gameId,
            onChanged: ref.read(viewedGameProvider.notifier).set,
            games: [
              for (final g in BuiltinGames.all)
                (
                  game: g,
                  note:
                      ref.watch(
                            gameLibraryProvider(g.id).select((s) => s.modsRoot),
                          ) ==
                          null
                      ? 'Not set up yet'
                      : gameNote(
                          running: running.contains(g.id),
                          on: ref.watch(
                            gameLibraryProvider(g.id)
                                .select((s) => s.activeCount),
                          ),
                        ),
                  colors: choice.colors(theme.brightness, g),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Expanded(
            child: ListView(
              children: [
                for (final (page, icon, label) in _pages)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: NavButton(
                      icon: icon,
                      label: label,
                      selected: root == page,
                      badge: page == PcPage.downloads ? waiting : 0,
                      working: page == PcPage.downloads && downloading,
                      onTap: () => ref.read(pcPageProvider.notifier).show(page),
                    ),
                  ),
              ],
            ),
          ),
          const Center(
            child: IconButton(
              tooltip: 'Minimize to tray',
              onPressed: AppWindow.hideToTray,
              icon: MoeIcon(MoeIcons.toTray),
            ),
          ),
        ],
      ),
    );
  }
}

/// Over everything while files are dragged onto the window.
class _DropHint extends StatelessWidget {
  const _DropHint({required this.game});

  final GameDefinition game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = MoeColors.of(context);
    return IgnorePointer(
      child: Container(
        margin: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: c.card.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.accent, width: 2),
        ),
        alignment: Alignment.center,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MoeIcon(MoeIcons.install, size: 64, color: c.text),
              const SizedBox(height: 12),
              Text(
                'Drop to install into ${game.name}',
                style: theme.textTheme.headlineSmall,
              ),
              Text(
                'zip, 7z, rar or a mod folder',
                style: theme.textTheme.bodyMedium?.copyWith(color: c.sub),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
