import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_ui/moe_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The privacy policy of the Android app, as linked in the Play Store.
final privacyPolicyUrl = Uri.parse(
  'https://github.com/kuchienkz/Moe-Mod-manager/blob/main/docs/PRIVACY.md',
);

/// Opens a web page in the phone's browser; false if there is none.
/// Replaced in tests.
final webPageOpenerProvider = Provider<Future<bool> Function(Uri url)>(
  (ref) =>
      (url) => launchUrl(url, mode: LaunchMode.externalApplication),
);

/// Opens [privacyPolicyUrl], or shows its address if that does not work.
Future<void> openPrivacyPolicy(BuildContext context, WidgetRef ref) async {
  Object? error;
  StackTrace? stack;
  try {
    if (await ref.read(webPageOpenerProvider)(privacyPolicyUrl)) return;
  } catch (e, s) {
    error = e;
    stack = s;
  }
  if (!context.mounted) return;
  showError(
    ErrorReport.from(
      error ?? 'No app opened the page.',
      stack ?? StackTrace.current,
      message: 'Could not open the browser. The policy is at $privacyPolicyUrl',
      where: 'Open the privacy policy',
    ),
    context: context,
  );
}
