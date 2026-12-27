import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_desktop/state/settings.dart';
import 'package:path/path.dart' as p;

void main() {
  test('colors are saved, and other settings keep them', () async {
    final tmp = await Directory.systemTemp.createTemp('moe_theme_');
    addTearDown(() => tmp.delete(recursive: true));
    ProviderContainer app() {
      final c = ProviderContainer(
        overrides: [appDataDirProvider.overrideWith((ref) async => tmp)],
      );
      addTearDown(c.dispose);
      return c;
    }

    final mine = const ThemeChoice(tint: BackgroundTint.cocoa)
        .withAccent('zzz', 0x3F9BF0);
    final a = app();
    expect((await a.read(settingsProvider.future)).theme, const ThemeChoice());
    final control = a.read(settingsProvider.notifier);
    await control.setTheme(mine);
    await control.setModsRoot('zzz', r'C:\Mods');
    await control.setAutoReload(false);

    final saved = await app().read(settingsProvider.future);
    expect(saved.theme, mine);
    expect(saved.modsRoots, {'zzz': r'C:\Mods'});
    expect(saved.autoReload, isFalse);

    // A settings file from before colors.
    await File(p.join(tmp.path, 'settings.json'))
        .writeAsString(jsonEncode({'v': 1, 'webPort': 5000}));
    final old = await app().read(settingsProvider.future);
    expect((old.theme, old.webPort), (const ThemeChoice(), 5000));
  });
}
