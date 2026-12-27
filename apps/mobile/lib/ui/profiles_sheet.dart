import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/client.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/remote.dart';

/// Shows the PC's profiles for [game].
Future<void> showProfiles(
  BuildContext context,
  GameDefinition game,
  SyncClient client,
  RemoteControl remote,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  constraints: BoxConstraints(
    maxWidth: 640,
    maxHeight: MediaQuery.sizeOf(context).height * 0.85,
  ),
  builder: (_) => ProfilesSheet(game: game, client: client, remote: remote),
);

/// The PC's profiles for one game: apply one, or turn every mod off.
class ProfilesSheet extends StatefulWidget {
  const ProfilesSheet({
    super.key,
    required this.game,
    required this.client,
    required this.remote,
  });

  final GameDefinition game;
  final SyncClient client;
  final RemoteControl remote;

  @override
  State<ProfilesSheet> createState() => _ProfilesSheetState();
}

class _ProfilesSheetState extends State<ProfilesSheet> {
  String? _busy;

  Future<void> _run(String id, Future<ErrorReport?> Function() action) async {
    setState(() => _busy = id);
    final error = await action();
    if (!mounted) return;
    setState(() => _busy = null);
    if (error != null) {
      showError(error, context: context);
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: widget.remote,
      builder: (context, _) {
        final state = widget.client.mirror?.games[widget.game.id];
        final profiles = state?.profiles ?? const <ProfileSummary>[];
        final on = state?.mods.where((m) => m.enabled).length ?? 0;
        final online = widget.remote.online;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text(
                  '${widget.game.name} profiles',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  online
                      ? 'Saved on the PC (make them there). Applying one is '
                            'one step you can undo on the PC.'
                      : 'Profiles work while ${widget.client.pc.pcName} is '
                            'online.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (profiles.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('No profiles yet.'),
                      ),
                    for (final p in profiles)
                      ListTile(
                        leading: MoeIcon(
                          p.auto ? MoeIcons.history : MoeIcons.profiles,
                        ),
                        title: NamedText(p.name),
                        subtitle: Text('${p.modCount} mods'),
                        trailing: FilledButton.tonal(
                          onPressed: !online || _busy != null
                              ? null
                              : () => _run(
                                  p.id,
                                  () => widget.remote.applyProfile(
                                    widget.game.id,
                                    p.id,
                                  ),
                                ),
                          child: _busy == p.id
                              ? const SizedBox.square(
                                  dimension: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(p.auto ? 'Restore' : 'Apply'),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(),
              ListTile(
                leading: const MoeIcon(MoeIcons.allOff),
                title: Text('Turn all off ($on on)'),
                subtitle: const Text(
                  'The PC saves the current mods first, so you can restore '
                  'them.',
                ),
                enabled: online && _busy == null && on > 0,
                onTap: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text('Turn off all $on mods?'),
                      content: const Text(
                        'Restore them later from "Before Turn all off".',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Turn all off'),
                        ),
                      ],
                    ),
                  );
                  if (ok ?? false) {
                    await _run(
                      'off',
                      () => widget.remote.turnAllOff(widget.game.id),
                    );
                  }
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}
