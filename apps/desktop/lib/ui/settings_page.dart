import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/settings.dart';
import '../state/shell.dart';
import '../state/sync.dart';
import '../state/viewed_game.dart';
import 'page_frame.dart';

/// The app's own settings, and the way to the phone page.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider).value ?? const AppSettings();
    final save = ref.read(settingsProvider.notifier);
    final text = Theme.of(context).textTheme;
    final sub = MoeColors.of(context).sub;

    Widget heading(String title) => Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 8),
      child: Semantics(
        header: true,
        child: Text(title, style: text.titleMedium),
      ),
    );
    Widget toggle(
      String title,
      String note, {
      required bool value,
      required ValueChanged<bool> onChanged,
    }) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(note),
      value: value,
      onChanged: onChanged,
    );
    Widget door(MoeIconData icon, String title, String note, PcPage page) =>
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: MoeIcon(icon),
          title: Text(title),
          subtitle: Text(note),
          trailing: const MoeIcon(MoeIcons.right),
          onTap: () => ref.read(pcPageProvider.notifier).show(page),
        );

    return Material(
      type: MaterialType.transparency,
      child: SingleChildScrollView(
        child: PageColumn(
          width: 720,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeading(title: 'Settings'),
              door(
                MoeIcons.phone,
                'Phone and browsers',
                _linkNote(ref),
                PcPage.phone,
              ),
              const Divider(),
              heading('Colors'),
              Text(
                'Your phone follows these, unless you turn that off there.',
                style: text.bodyMedium?.copyWith(color: sub),
              ),
              const SizedBox(height: 16),
              ColorSettings(
                choice: settings.theme,
                onChanged: save.setTheme,
                games: BuiltinGames.all,
                gameId: ref.watch(viewedGameProvider),
              ),
              const Divider(height: 40),
              heading('Mods'),
              toggle(
                'Turn off conflicting mods',
                'Turning a mod on turns off the mods it clashes with, for '
                    'example other outfits of the same character. Pairs you '
                    'allowed stay on.',
                value: settings.autoDisableConflicts,
                onChanged: save.setAutoDisableConflicts,
              ),
              toggle(
                'Build pictures after an install',
                'A mod installed or updated (here or from the phone) gets '
                    'its pictures right away. Off: only when you ask.',
                value: settings.previewsOnInstall,
                onChanged: save.setPreviewsOnInstall,
              ),
              toggle(
                'Always show mature content',
                'Find shows mods marked as mature. Off: they start hidden, '
                    'and its Mature switch lasts until you leave the page.',
                value: settings.alwaysShowMature,
                onChanged: save.setAlwaysShowMature,
              ),
              heading('Window'),
              toggle(
                'Minimize to tray',
                'Minimizing hides the window next to the clock. Click the '
                    'tray icon to open it; right-click to quit.',
                value: settings.minimizeToTray,
                onChanged: save.setMinimizeToTray,
              ),
              Text(
                'To start in the tray (for example from a shortcut or at '
                'sign-in), add --minimized after the app path:\n'
                'moe_desktop.exe --minimized',
                style: text.bodySmall?.copyWith(color: sub),
              ),
              heading('More'),
              door(
                MoeIcons.flask,
                'Test tools',
                'Check the in-game notice and key presses.',
                PcPage.tools,
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  /// `Connected: Pixel` for the phone entry.
  static String _linkNote(WidgetRef ref) {
    ref.watch(syncChangesProvider);
    final server = ref.watch(syncServerProvider);
    if (server.hasError) return 'Could not start. Open for more.';
    if (server.isLoading) return 'Starting…';
    final s = server.value;
    if (s == null) return 'Off: phones cannot reach this PC.';
    final names = {for (final x in s.sessions) x.device.name};
    if (names.isNotEmpty) return 'Connected: ${names.join(', ')}';
    return s.config.devices.isEmpty
        ? 'Pair a phone to control your mods from it.'
        : 'No device connected now.';
  }
}
