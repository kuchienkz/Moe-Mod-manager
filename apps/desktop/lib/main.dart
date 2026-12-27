import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_ui/moe_ui.dart';

import 'state/game_library.dart';
import 'state/settings.dart';
import 'state/viewed_game.dart';
import 'ui/home_shell.dart';

Future<void> main() async {
  await initErrorReporting(app: 'Moe Mod Manager (desktop)');
  await loadGames();
  final container = ProviderContainer();
  // The user's colors, so the first frame is not in others.
  try {
    await container
        .read(settingsProvider.future)
        .timeout(const Duration(seconds: 2));
  } catch (_) {
    // They come when the settings load; errors show in the app.
  }
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const MoeDesktopApp(),
    ),
  );
}

class MoeDesktopApp extends ConsumerWidget {
  const MoeDesktopApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choice =
        ref.watch(settingsProvider.select((s) => s.value?.theme)) ??
        const ThemeChoice();
    final game = BuiltinGames.byId(ref.watch(viewedGameProvider) ?? '');
    final characters = game == null
        ? const <GameCharacter>[]
        : ref.watch(gameProvider(game.id).select((g) => g.characters));
    return MaterialApp(
      title: 'Moe Mod Manager',
      scaffoldMessengerKey: appMessengerKey,
      themeMode: choice.themeMode,
      theme: choice.theme(Brightness.light, game),
      darkTheme: choice.theme(Brightness.dark, game),
      builder: (_, child) =>
          CharacterNames(characters: characters, child: child!),
      home: const HomeShell(),
    );
  }
}
