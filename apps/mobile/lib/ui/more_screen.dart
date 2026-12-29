import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_sync/client.dart';

import '../platform/page.dart';
import '../state/demo.dart';
import '../state/link.dart';
import '../state/remote.dart';
import '../state/sources.dart';
import 'install_app.dart';
import 'mods_screen.dart';
import 'phone_colors.dart';
import 'privacy_policy.dart';
import 'profiles_sheet.dart';

/// Profiles, the PC this phone is paired with, colors and the version.
class MoreScreen extends ConsumerStatefulWidget {
  const MoreScreen({super.key, required this.client, required this.game});

  final SyncClient client;

  /// The game on screen; null if the PC has none.
  final GameDefinition? game;

  @override
  ConsumerState<MoreScreen> createState() => _MoreScreenState();
}

class _MoreScreenState extends ConsumerState<MoreScreen> {
  int _versionTaps = 0;

  SyncClient get client => widget.client;
  GameDefinition? get game => widget.game;

  @override
  Widget build(BuildContext context) {
    ref.watch(linkTickProvider);
    final demo = ref.watch(inDemoProvider);
    final mature = ref.watch(matureProvider).value;
    final remote = ref.watch(remoteProvider).value;
    final text = Theme.of(context).textTheme;
    final online = client.status == LinkStatus.online;
    final profiles = [
      for (final p in client.mirror?.games[game?.id]?.profiles ?? const [])
        if (!p.auto) p,
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              if (game case final game?) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const MoeIcon(MoeIcons.profiles),
                  title: const Text('Profiles'),
                  subtitle: Text(
                    profiles.isEmpty
                        ? 'Make them on the PC. Also: turn all mods off.'
                        : '${profiles.length} for ${game.name}',
                  ),
                  trailing: const MoeIcon(MoeIcons.right),
                  onTap: remote == null
                      ? null
                      : () => showProfiles(context, game, client, remote),
                ),
                const Divider(),
              ],
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const MoeIcon(MoeIcons.pc),
                title: Text(client.pc.pcName),
                subtitle: Text(
                  demo
                      ? 'A pretend PC inside this app, with made-up mods.'
                      : linkText(client),
                ),
                trailing: Wrap(
                  spacing: 8,
                  children: [
                    if (demo)
                      OutlinedButton(
                        onPressed: () =>
                            ref.read(demoModeProvider.notifier).set(false),
                        child: const Text('Leave demo'),
                      )
                    else if (!online)
                      OutlinedButton(
                        onPressed: client.retryNow,
                        child: const Text('Reconnect'),
                      ),
                    if (!demo)
                      OutlinedButton(
                        onPressed: () => _unpair(context, ref),
                        child: Text(kIsWeb ? 'Disconnect…' : 'Unpair…'),
                      ),
                  ],
                ),
              ),
              if (kIsWeb && !isInstalledApp()) ...[
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const MoeIcon(MoeIcons.phoneAdd),
                  title: const Text('Add to home screen'),
                  subtitle: const Text('Opens full screen, like an app.'),
                  trailing: const MoeIcon(MoeIcons.right),
                  onTap: () => installApp(context),
                ),
              ],
              const Divider(),
              const SizedBox(height: 12),
              Semantics(
                header: true,
                child: Text('Colors', style: text.titleMedium),
              ),
              const PhoneColors(),
              const Divider(height: 32),
              if (!kIsWeb && !demo && (mature?.unlocked ?? false))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Mature mods'),
                  subtitle: const Text(
                    'Find offers "Show mature mods" in its menu.',
                  ),
                  trailing: TextButton(
                    onPressed: () => ref.read(matureProvider.notifier).lock(),
                    child: const Text('Hide setting'),
                  ),
                ),
              // The policy is about the Android app, not the web remote.
              if (!kIsWeb)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Privacy policy'),
                  subtitle: const Text('Opens in your browser.'),
                  trailing: const MoeIcon(MoeIcons.openOutside),
                  onTap: () => openPrivacyPolicy(context, ref),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Version'),
                subtitle: Text('${ErrorReport.environment['version'] ?? '?'}'),
                onTap: kIsWeb ? null : () => _tapVersion(demo, mature),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _tapVersion(bool demo, MatureSetting? mature) {
    if (demo || (mature?.unlocked ?? true)) return;
    if (++_versionTaps < matureUnlockTaps) return;
    _versionTaps = 0;
    ref.read(matureProvider.notifier).unlock();
  }

  Future<void> _unpair(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(kIsWeb ? 'Disconnect this browser?' : 'Unpair this phone?'),
        content: const Text('You will need to scan the PC code again.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(kIsWeb ? 'Disconnect' : 'Unpair'),
          ),
        ],
      ),
    );
    if (ok ?? false) await ref.read(pairedPcProvider.notifier).unpair();
  }
}
