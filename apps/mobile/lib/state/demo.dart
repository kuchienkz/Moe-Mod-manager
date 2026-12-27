import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../demo/demo_pc.dart';
import '../platform/store.dart';

/// Whether the app shows the demo (a pretend PC inside the app) instead
/// of the paired PC. Saved, so it opens in the demo again until the user
/// leaves it. Never in a browser.
final demoModeProvider = AsyncNotifierProvider<DemoMode, bool>(DemoMode.new);

class DemoMode extends AsyncNotifier<bool> {
  static const _name = 'demo.json';

  @override
  Future<bool> build() async {
    if (kIsWeb) return false;
    try {
      final text = await AppStore.instance.read(_name);
      if (text == null) return false;
      final json = jsonDecode(text);
      return json is Map && json['on'] == true;
    } on FormatException {
      return false;
    }
  }

  Future<void> set(bool on) async {
    if (kIsWeb) return;
    await future; // Or the saved value, read late, would win.
    state = AsyncData(on);
    if (on) {
      await AppStore.instance.write(_name, jsonEncode({'on': true}));
    } else {
      await AppStore.instance.delete(_name);
    }
  }
}

/// True while the demo is on screen (false until known).
final inDemoProvider = Provider<bool>(
  (ref) => ref.watch(demoModeProvider).value ?? false,
);

/// The pretend PC, running while the demo is on. Stopped when left.
final demoPcProvider = FutureProvider<DemoPc?>((ref) async {
  if (!await ref.watch(demoModeProvider.future)) return null;
  final pc = await DemoPc.start();
  ref.onDispose(pc.stop);
  return pc;
});
