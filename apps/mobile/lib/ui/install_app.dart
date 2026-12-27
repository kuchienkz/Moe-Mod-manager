import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';

import '../platform/page.dart';

/// The app's navigator, so the hint can open a dialog from anywhere.
final appNavigatorKey = GlobalKey<NavigatorState>();

/// Offers to add the web remote to the home screen: the browser's own
/// prompt where it has one (Chrome or Edge over HTTPS), else the steps.
Future<void> installApp(BuildContext context) async {
  if (canPromptInstall()) {
    await promptInstall();
    return;
  }
  final steps = switch (installHelp()) {
    InstallHelp.ios =>
      'In Safari, tap the Share button, then "Add to Home Screen".',
    InstallHelp.android =>
      'In the browser menu (⋮), tap "Add to Home screen" or "Install app".',
    InstallHelp.desktop =>
      'In the browser menu, look for "Install", "Apps" or "Create '
          'shortcut", and choose to open it as a window.',
  };
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Add to home screen'),
      content: Text(
        '$steps\n\nIt opens full screen, like an app, and needs no app '
        'store.',
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

/// A one-time hint right after a browser paired.
void offerInstall() {
  if (isInstalledApp()) return;
  appMessengerKey.currentState?.showSnackBar(
    SnackBar(
      content: const Text('Connected. Add the remote to your home screen?'),
      duration: const Duration(seconds: 10),
      persist: false,
      action: SnackBarAction(
        label: 'How',
        onPressed: () {
          final context = appNavigatorKey.currentContext;
          if (context != null) installApp(context);
        },
      ),
    ),
  );
}
