import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_sync/client.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/just_installed.dart';
import '../state/remote.dart';

/// Notes at the top of the screen for installs the PC just finished, with
/// "Apply now" to turn the new mod on. They stack, go after a while, and
/// can be swiped away or closed.
class JustInstalledToasts extends StatefulWidget {
  const JustInstalledToasts({
    super.key,
    required this.client,
    required this.remote,
  });

  final SyncClient client;
  final RemoteControl? remote;

  /// How long a note stays.
  static const shownFor = Duration(seconds: 5);

  @override
  State<JustInstalledToasts> createState() => _JustInstalledToastsState();
}

class _JustInstalledToastsState extends State<JustInstalledToasts> {
  final _tracker = JustInstalledTracker();
  final _shown = <JustInstalled>[];
  final _timers = <String, Timer>{};
  StreamSubscription<void>? _sub;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(JustInstalledToasts old) {
    super.didUpdateWidget(old);
    if (!identical(old.client, widget.client)) _listen();
  }

  void _listen() {
    _sub?.cancel();
    _sub = widget.client.changes.listen((_) => _check());
    _check();
  }

  void _check() {
    final fresh = _tracker.update(widget.client.mirror);
    if (!mounted) return;
    // Rebuilt either way: "Apply now" follows the mods' state.
    setState(() {
      for (final t in fresh) {
        _shown.add(t);
        _timers[t.key] = Timer(JustInstalledToasts.shownFor, () => _hide(t));
      }
    });
  }

  void _hide(JustInstalled t) {
    _timers.remove(t.key)?.cancel();
    if (!mounted) return;
    setState(() => _shown.removeWhere((s) => s.key == t.key));
  }

  /// The installed mods that are off, as the switches show them.
  List<ModSummary> _off(JustInstalled t) {
    final remote = widget.remote;
    final mods = widget.client.mirror?.games[t.gameId]?.mods;
    if (remote == null || mods == null) return const [];
    return [
      for (final m in mods)
        if (t.modIds.contains(m.id) && !remote.shownEnabled(m)) m,
    ];
  }

  /// Turns the mods on like the switch does, so the PC turns off the ones
  /// they clash with (if its setting says so).
  Future<void> _apply(JustInstalled t) async {
    final remote = widget.remote;
    if (remote == null) return;
    final off = _off(t);
    _hide(t);
    final errors = await Future.wait([
      for (final m in off) remote.setEnabled(m, true),
    ]);
    if (errors.nonNulls.firstOrNull case final error? when mounted) {
      showError(error, context: context);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    for (final t in _timers.values) {
      t.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_shown.isEmpty) return const SizedBox.shrink();
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final t in _shown)
              // Swiped away either way, like the close button.
              Dismissible(
                key: ValueKey(t.key),
                onDismissed: (_) => _hide(t),
                child: _Toast(
                  note: t,
                  canApply: _off(t).isNotEmpty,
                  onApply: () => _apply(t),
                  onClose: () => _hide(t),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Toast extends StatelessWidget {
  const _Toast({
    required this.note,
    required this.canApply,
    required this.onApply,
    required this.onClose,
  });

  final JustInstalled note;
  final bool canApply;
  final VoidCallback onApply;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        elevation: 6,
        color: scheme.inverseSurface,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
          child: Row(
            children: [
              MoeIcon(MoeIcons.done, color: scheme.onInverseSurface),
              const SizedBox(width: 12),
              Expanded(
                child: NamedText(
                  // Nothing new went in (already there): say why.
                  note.modIds.isEmpty && note.message != null
                      ? '${note.title}: ${note.message}'
                      : 'Installed ${note.title}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: scheme.onInverseSurface),
                ),
              ),
              if (canApply)
                TextButton(
                  onPressed: onApply,
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.inversePrimary,
                  ),
                  child: const Text('Apply now'),
                ),
              IconButton(
                tooltip: 'Close',
                onPressed: onClose,
                icon: MoeIcon(MoeIcons.close, color: scheme.onInverseSurface),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
