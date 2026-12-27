import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_ui/moe_ui.dart';

import 'platform/url.dart';
import 'state/demo.dart';
import 'state/link.dart';
import 'state/theme.dart';
import 'state/viewed_game.dart';
import 'ui/install_app.dart';
import 'ui/pair_screen.dart';
import 'ui/phone_shell.dart';

Future<void> main() async {
  keepAddress();
  await initErrorReporting(app: 'Moe Mod Remote (phone)');
  await loadGames();
  final container = ProviderContainer();
  // The saved colors, so the first frame is not in others.
  try {
    await container
        .read(phoneThemeProvider.future)
        .timeout(const Duration(seconds: 2));
  } catch (_) {
    // Slow storage: they come a moment later.
  }
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const MoeMobileApp(),
    ),
  );
}

class MoeMobileApp extends ConsumerWidget {
  const MoeMobileApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(pcThemeProvider, (_, pc) {
      if (pc != null) ref.read(phoneThemeProvider.notifier).followPc(pc);
    });
    final choice =
        ref.watch(phoneThemeProvider).value?.choice ?? const ThemeChoice();
    final game = BuiltinGames.byId(ref.watch(viewedGameProvider) ?? '');
    final characters = ref.watch(viewedCharactersProvider);
    return MaterialApp(
      title: 'Moe Mod Remote',
      scaffoldMessengerKey: appMessengerKey,
      navigatorKey: appNavigatorKey,
      themeMode: choice.themeMode,
      theme: choice.theme(Brightness.light, game),
      darkTheme: choice.theme(Brightness.dark, game),
      builder: (_, child) =>
          CharacterNames(characters: characters, child: child!),
      home: const _Root(),
    );
  }
}

/// Pair screen until paired, then the mods.
class _Root extends ConsumerWidget {
  const _Root();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(syncClientProvider);
    return switch (client) {
      AsyncData(value: final client?) => PhoneShell(client: client),
      AsyncData() => const PairScreen(),
      AsyncError(:final error, :final stackTrace) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ErrorNotice(
                  ErrorReport.from(
                    error,
                    stackTrace,
                    message: 'Could not start: ${ErrorReport.brief(error)}',
                    where: ref.read(inDemoProvider) ? 'Start the demo' : 'Start',
                  ),
                  center: true,
                ),
                if (ref.watch(inDemoProvider)) ...[
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: () =>
                        ref.read(demoModeProvider.notifier).set(false),
                    child: const Text('Leave demo'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
    };
  }
}
