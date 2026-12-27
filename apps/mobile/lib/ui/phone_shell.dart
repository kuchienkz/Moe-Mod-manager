import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/client.dart';
import 'package:moe_ui/moe_ui.dart';

import '../platform/page.dart';
import '../state/link.dart';
import '../state/remote.dart';
import '../state/viewed_game.dart';
import 'downloads_screen.dart';
import 'find_screen.dart';
import 'just_installed_toasts.dart';
import 'mods_screen.dart';
import 'more_screen.dart';

enum _Tab { mods, find, downloads, more }

/// The app once paired: four pages with a bar at the bottom, or at the left
/// on wide screens.
class PhoneShell extends ConsumerStatefulWidget {
  const PhoneShell({super.key, required this.client});

  final SyncClient client;

  @override
  ConsumerState<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends ConsumerState<PhoneShell> {
  _Tab _tab = _Tab.mods;

  /// Pages opened so far, kept as they were left.
  final _open = <(_Tab, String?)>[];

  void _show(_Tab tab) => setState(() => _tab = tab);

  @override
  Widget build(BuildContext context) {
    final client = widget.client;
    ref.watch(linkTickProvider);
    final remote = ref.watch(remoteProvider).value;
    ref.listen(remoteNoticesProvider, (_, next) {
      if (next case AsyncData(:final value)) {
        if (value.report case final report?) {
          showError(report, context: context);
        } else {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: NamedText(value.text)));
        }
      }
    });
    final games = [
      for (final g in BuiltinGames.all)
        if (client.mirror?.games[g.id] case final state?)
          (gameFrom(g.id, state)!, state),
    ];
    final viewed = ref.watch(viewedGameProvider);
    final now =
        games.where((e) => e.$1.id == viewed).firstOrNull ?? games.firstOrNull;

    final at = (_tab, _tab == _Tab.more ? null : now?.$1.id);
    if (!_open.contains(at)) _open.add(at);
    _open.removeWhere(
      (o) => o.$1 != _Tab.more && o != at && !games.any((e) => e.$1.id == o.$2),
    );

    Widget page((_Tab, String?) o) {
      if (o.$1 == _Tab.more) return MoreScreen(client: client, game: now?.$1);
      final entry = games.where((e) => e.$1.id == o.$2).firstOrNull;
      if (entry == null) return _NoGames(client: client);
      final (game, state) = entry;
      return switch (o.$1) {
        _Tab.find => FindScreen(game: game, client: client),
        _Tab.downloads => DownloadsScreen(game: game, client: client),
        _ => ModsScreen(
          games: games,
          game: game,
          state: state,
          client: client,
          remote: remote,
          onShowDownloads: () => _show(_Tab.downloads),
        ),
      };
    }

    final body = Column(
      children: [
        ..._banners(context, client),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: IndexedStack(
                  index: _open.indexOf(at),
                  sizing: StackFit.expand,
                  children: [
                    for (final o in _open)
                      KeyedSubtree(key: ValueKey(o), child: page(o)),
                  ],
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: JustInstalledToasts(client: client, remote: remote),
              ),
            ],
          ),
        ),
      ],
    );

    final wide = MediaQuery.sizeOf(context).width >= 840;
    final nav = _Nav(
      tab: _tab,
      onTab: _show,
      vertical: wide,
      downloads: now?.$2.downloads.where((d) => d.status.active).length ?? 0,
      // What the phone knows of a PC it lost is old news: nothing moves then.
      downloading:
          client.status == LinkStatus.online &&
          (now?.$2.downloads.any(
                (d) => d.status == DownloadStatus.downloading,
              ) ??
              false),
    );
    // Back on another page returns to the mods before it leaves the app.
    return PopScope(
      canPop: _tab == _Tab.mods,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _show(_Tab.mods);
      },
      child: _RunningGameWatcher(
        games: games,
        viewed: now?.$1.id,
        online: client.status == LinkStatus.online,
        child: Scaffold(
          body: SafeArea(
            bottom: false,
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      nav,
                      Expanded(child: body),
                    ],
                  )
                : body,
          ),
          bottomNavigationBar: wide ? null : nav,
        ),
      ),
    );
  }

  List<Widget> _banners(BuildContext context, SyncClient client) => [
    if (client.status == LinkStatus.unpaired)
      MaterialBanner(
        content: Text(client.error ?? 'The PC no longer knows this phone.'),
        actions: [
          TextButton(
            onPressed: () => ref.read(pairedPcProvider.notifier).unpair(),
            child: const Text('Pair again'),
          ),
        ],
      ),
    if (_newerOnPc(client))
      MaterialBanner(
        leading: const MoeIcon(MoeIcons.update),
        content: Text(
          client.status == LinkStatus.outdated
              ? 'The PC runs a newer version. Reload to update '
                    'this page.'
              : 'A new version of this page is ready on the PC.',
        ),
        actions: [
          FilledButton(onPressed: reloadPage, child: const Text('Reload')),
        ],
      )
    else if (client.status == LinkStatus.outdated)
      MaterialBanner(
        leading: const MoeIcon(MoeIcons.update),
        content: Text(
          client.error ??
              'Update the app: PC and phone speak different '
                  'versions.',
        ),
        actions: [
          TextButton(onPressed: client.start, child: const Text('Try again')),
        ],
      ),
  ];
}

class _Nav extends StatelessWidget {
  const _Nav({
    required this.tab,
    required this.onTab,
    required this.vertical,
    required this.downloads,
    required this.downloading,
  });

  final _Tab tab;
  final ValueChanged<_Tab> onTab;
  final bool vertical;

  /// Downloads that are not done yet.
  final int downloads;

  /// One of them is coming in now.
  final bool downloading;

  @override
  Widget build(BuildContext context) {
    final buttons = [
      for (final (t, icon, label) in const [
        (_Tab.mods, MoeIcons.mods, 'Mods'),
        (_Tab.find, MoeIcons.find, 'Find'),
        (_Tab.downloads, MoeIcons.downloads, 'Downloads'),
        (_Tab.more, MoeIcons.settings, 'More'),
      ])
        NavButton(
          icon: icon,
          label: label,
          selected: t == tab,
          badge: t == _Tab.downloads ? downloads : 0,
          working: t == _Tab.downloads && downloading,
          onTap: () => onTab(t),
        ),
    ];
    return Material(
      color: MoeColors.of(context).rail,
      child: vertical
          ? SizedBox(
              width: 92,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 16, 8, 16),
                children: [
                  for (final b in buttons)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: b,
                    ),
                ],
              ),
            )
          : SafeArea(
              top: false,
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Row(
                      children: [for (final b in buttons) Expanded(child: b)],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _NoGames extends StatelessWidget {
  const _NoGames({required this.client});

  final SyncClient client;

  @override
  Widget build(BuildContext context) {
    if (client.status == LinkStatus.unpaired ||
        client.status == LinkStatus.outdated) {
      return const SizedBox.shrink(); // The banner says it.
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: client.mirror != null
            ? const Text(
                'No game set up on the PC yet. Open Moe Mod Manager there and '
                'choose a Mods folder.',
                textAlign: TextAlign.center,
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  const Text('Waiting for the PC…'),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: client.retryNow,
                    child: const Text('Try now'),
                  ),
                ],
              ),
      ),
    );
  }
}

/// A web page whose build differs from the one the PC serves now, or that
/// the PC refused for its protocol version: reloading fetches the new one.
bool _newerOnPc(SyncClient client) {
  if (!kIsWeb) return false;
  if (client.status == LinkStatus.outdated) return true;
  final mine = pageBuild();
  final pcs = client.webBuild;
  return mine != null && pcs != null && mine != pcs;
}

/// Shows the game that runs on the PC: at once the first time the PC
/// answers, and with a question when a game starts later. A "no" holds
/// until that game stops.
class _RunningGameWatcher extends ConsumerStatefulWidget {
  const _RunningGameWatcher({
    required this.games,
    required this.viewed,
    required this.online,
    required this.child,
  });

  final List<(GameDefinition, GameState)> games;

  /// The game on screen.
  final String? viewed;
  final bool online;
  final Widget child;

  @override
  ConsumerState<_RunningGameWatcher> createState() =>
      _RunningGameWatcherState();
}

class _RunningGameWatcherState extends ConsumerState<_RunningGameWatcher> {
  /// Running games last seen online; null until then.
  Set<String>? _running;
  final Set<String> _declined = {};
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_RunningGameWatcher old) {
    super.didUpdateWidget(old);
    _schedule();
  }

  void _schedule() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    // The app wears the accent of the game on screen.
    if (widget.viewed case final id? when id != ref.read(viewedGameProvider)) {
      ref.read(viewedGameProvider.notifier).set(id);
    }
    _check();
  });

  Future<void> _check() async {
    if (!mounted || !widget.online || widget.games.isEmpty) return;
    final now = {
      for (final (g, state) in widget.games)
        if (state.running) g.id,
    };
    final before = _running;
    _running = now;
    _declined.retainAll(now);
    if (before == null) {
      // App start: show the running game without asking.
      if (now.isNotEmpty && !now.contains(widget.viewed)) {
        ref.read(viewedGameProvider.notifier).set(now.first);
      }
      return;
    }
    for (final id in now.difference(before)) {
      if (_asking || id == widget.viewed || _declined.contains(id)) continue;
      final game = widget.games.firstWhere((e) => e.$1.id == id).$1;
      _asking = true;
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('${game.name} started'),
          content: const Text('Show its mods?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Show'),
            ),
          ],
        ),
      );
      _asking = false;
      if (!mounted) return;
      if (ok ?? false) {
        if (widget.games.any((e) => e.$1.id == id)) {
          ref.read(viewedGameProvider.notifier).set(id);
        }
      } else {
        _declined.add(id);
      }
      return;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
