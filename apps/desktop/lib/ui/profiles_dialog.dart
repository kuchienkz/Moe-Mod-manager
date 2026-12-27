import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/game_library.dart';

/// Profiles of [game]: apply, save, update, rename, delete, and "Turn all
/// off" (which saves an automatic profile first).
Future<void> showProfiles(BuildContext context, GameDefinition game) =>
    showDialog<void>(
      context: context,
      builder: (_) => _ProfilesDialog(game: game),
    );

class _ProfilesDialog extends ConsumerStatefulWidget {
  const _ProfilesDialog({required this.game});

  final GameDefinition game;

  @override
  ConsumerState<_ProfilesDialog> createState() => _ProfilesDialogState();
}

class _ProfilesDialogState extends ConsumerState<_ProfilesDialog> {
  String? _message;
  bool _busy = false;

  GameLibraryController get _lib =>
      ref.read(gameLibraryProvider(widget.game.id).notifier);

  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final message = await action();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
    });
  }

  String _result(({int changed, ErrorReport? error}) r, String done) {
    if (r.error case final error?) {
      if (mounted) showError(error, context: context);
      return error.message;
    }
    return r.changed == 0
        ? 'Nothing to change.'
        : '$done: ${r.changed} mod${r.changed == 1 ? '' : 's'} changed.';
  }

  Future<String?> _askName({String initial = ''}) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(initial: initial),
    );
    final trimmed = name?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lib = ref.watch(gameLibraryProvider(widget.game.id));
    final on = lib.mods.where((m) => m.enabled).length;
    final user = [
      for (final p in lib.profiles)
        if (!p.auto) p,
    ];
    final auto = lib.profiles.where((p) => p.auto).firstOrNull;

    Widget tile(Profile p) {
      final count = p.changesFor(lib.mods).length;
      return ListTile(
        leading: MoeIcon(p.auto ? MoeIcons.history : MoeIcons.profiles),
        title: NamedText(p.name),
        subtitle: Text(
          '${p.mods.values.where((v) => v).length} on of ${p.mods.length}'
          ' · ${count == 0 ? 'matches now' : '$count to change'}',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilledButton.tonal(
              onPressed: _busy || count == 0
                  ? null
                  : () => _run(
                      () async => _result(
                        await _lib.applyProfile(p.id),
                        p.auto ? 'Restored' : 'Applied ${p.name}',
                      ),
                    ),
              child: Text(p.auto ? 'Restore' : 'Apply'),
            ),
            PopupMenuButton<String>(
              enabled: !_busy,
              onSelected: (v) async {
                switch (v) {
                  case 'update':
                    await _run(() async {
                      await _lib.updateProfile(p.id);
                      return 'Saved the current mods into ${p.name}.';
                    });
                  case 'rename':
                    final name = await _askName(initial: p.name);
                    if (name != null) {
                      await _run(() async {
                        await _lib.renameProfile(p.id, name);
                        return null;
                      });
                    }
                  case 'delete':
                    await _run(() async {
                      await _lib.deleteProfile(p.id);
                      return 'Deleted ${p.name}.';
                    });
                }
              },
              itemBuilder: (_) => [
                if (!p.auto)
                  const PopupMenuItem(
                    value: 'update',
                    child: Text('Save current mods into it'),
                  ),
                if (!p.auto)
                  const PopupMenuItem(value: 'rename', child: Text('Rename…')),
                const PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
        ),
      );
    }

    return AlertDialog(
      title: Text('${widget.game.name} profiles'),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'A profile remembers which mods are on. Applying one is a '
              'single step you can undo. Mods added after it was saved are '
              'left as they are.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (user.isEmpty && auto == null)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No profiles yet.'),
                    ),
                  for (final p in user) tile(p),
                  if (auto != null) ...[
                    if (user.isNotEmpty) const Divider(),
                    tile(auto),
                  ],
                ],
              ),
            ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_message!, style: theme.textTheme.bodySmall),
              ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _busy || on == 0
              ? null
              : () => _run(
                  () async => _result(await _lib.turnAllOff(), 'Turned off'),
                ),
          icon: const MoeIcon(MoeIcons.allOff),
          label: Text('Turn all off ($on)'),
        ),
        TextButton.icon(
          onPressed: _busy
              ? null
              : () async {
                  final name = await _askName();
                  if (name != null) {
                    await _run(() async {
                      await _lib.saveProfile(name);
                      return 'Saved $name.';
                    });
                  }
                },
          icon: const MoeIcon(MoeIcons.profileAdd),
          label: const Text('Save current as profile…'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

/// Asks for a profile name. Owns its text controller, so it is disposed
/// after the closing animation, not during it.
class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.initial});

  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.initial.isEmpty ? 'Save profile' : 'Rename profile'),
    content: TextField(
      controller: _text,
      autofocus: true,
      decoration: const InputDecoration(labelText: 'Name'),
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _text.text),
        child: const Text('Save'),
      ),
    ],
  );
}
