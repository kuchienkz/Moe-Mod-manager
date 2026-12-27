import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/theme.dart';
import '../state/viewed_game.dart';

/// The app's colors: the PC's, or this device's own.
class PhoneColors extends ConsumerWidget {
  const PhoneColors({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(phoneThemeProvider).value ?? const PhoneTheme();
    final control = ref.read(phoneThemeProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Match my PC'),
          subtitle: Text(
            theme.matchPc
                ? 'Changing a color here turns this off.'
                : 'Off: ${kIsWeb ? 'this browser' : 'this phone'} has its '
                      'own colors.',
          ),
          value: theme.matchPc,
          onChanged: control.setMatchPc,
        ),
        const SizedBox(height: 8),
        ColorSettings(
          choice: theme.choice,
          onChanged: control.setChoice,
          games: BuiltinGames.all,
          gameId: ref.watch(viewedGameProvider),
        ),
      ],
    );
  }
}
