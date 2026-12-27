import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_mobile/platform/store.dart';
import 'package:moe_mobile/state/theme.dart';

void main() {
  const plum = ThemeChoice(tint: BackgroundTint.plum);
  const mine = ThemeChoice(shade: ThemeShade.light, accents: {'zzz': 5});
  late MemoryStore store;

  setUp(() => AppStore.instance = store = MemoryStore());

  ProviderContainer app({ThemeChoice? pc}) {
    final c = ProviderContainer(
      overrides: [pcThemeProvider.overrideWithValue(pc)],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('follows the PC, and remembers its colors for the next start', () async {
    final a = app();
    expect((await a.read(phoneThemeProvider.future)).matchPc, isTrue);
    await a.read(phoneThemeProvider.notifier).followPc(plum);
    expect(a.read(phoneThemeProvider).value!.choice, plum);

    final b = await app().read(phoneThemeProvider.future);
    expect(b.choice, plum);
    expect(b.matchPc, isTrue);
  });

  test('own colors stay until it matches again', () async {
    final a = app(pc: plum);
    await a.read(phoneThemeProvider.future);
    final control = a.read(phoneThemeProvider.notifier);
    await control.setChoice(mine);
    await control.followPc(plum);
    var now = a.read(phoneThemeProvider).value!;
    expect((now.matchPc, now.choice), (false, mine));

    await control.setMatchPc(true);
    now = a.read(phoneThemeProvider).value!;
    expect((now.matchPc, now.choice), (true, plum));
    expect(jsonDecode(store.map['theme.json']!), now.toJson());
  });

  test('an unreadable file means the default colors', () async {
    store.map['theme.json'] = '{oops';
    final t = await app().read(phoneThemeProvider.future);
    expect((t.matchPc, t.choice), (true, const ThemeChoice()));
  });
}
