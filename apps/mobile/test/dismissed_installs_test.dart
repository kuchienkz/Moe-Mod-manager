import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moe_mobile/platform/store.dart';
import 'package:moe_mobile/state/dismissed_installs.dart';

void main() {
  test('hidden install rows stay hidden after a restart', () async {
    AppStore.instance = MemoryStore();

    var c = ProviderContainer();
    c.read(dismissedInstallsProvider);
    await Future<void>.delayed(Duration.zero);
    await c.read(dismissedInstallsProvider.notifier).dismiss(['a', 'b']);
    expect(c.read(dismissedInstallsProvider), {'a', 'b'});
    c.dispose();

    c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(dismissedInstallsProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.read(dismissedInstallsProvider), {'a', 'b'});
  });
}
