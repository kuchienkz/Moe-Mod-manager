import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_sources/moe_sources.dart';

import '../demo/demo_source.dart';
import '../platform/store.dart';
import 'demo.dart';
import 'link.dart';

/// Mod sources the phone browses itself. Installs still happen on the PC.
/// In a browser they go through the PC (`/v1/source`): mod sites may
/// refuse a browser's requests (CORS). Empty there until the PC is known.
/// In the demo: only the made-up mod site, so nothing real shows.
final modSourcesProvider = Provider<List<ModSource>>((ref) {
  if (ref.watch(inDemoProvider)) return [DemoSource()];
  SourceFetch? fetch;
  if (kIsWeb) {
    final client = ref.watch(syncClientProvider).value;
    if (client == null) return const [];
    fetch = client.sourceGet;
  }
  final sources = <ModSource>[
    GameBananaSource(userAgent: 'MoeModManager/0.1 (phone)', fetch: fetch),
  ];
  ref.onDispose(() {
    for (final s in sources) {
      s.close();
    }
  });
  return sources;
});

ModSource? sourceById(List<ModSource> sources, String id) =>
    sources.where((s) => s.id == id).firstOrNull;

/// Mods their source marks as mature. Hidden, and the setting for them
/// not offered, until it is unlocked (a browser has it unlocked). Both are
/// saved on the phone. Never in the demo.
final class MatureSetting {
  const MatureSetting({this.unlocked = false, this.show = false});

  /// The "Show mature mods" setting is offered.
  final bool unlocked;

  /// The user's choice, kept while locked.
  final bool show;

  /// Mature mods are shown now.
  bool get showing => unlocked && show;
}

/// Taps on the version that unlock [MatureSetting].
const matureUnlockTaps = 7;

final matureProvider = AsyncNotifierProvider<MatureController, MatureSetting>(
  MatureController.new,
);

class MatureController extends AsyncNotifier<MatureSetting> {
  static const _name = 'browse.json';

  @override
  Future<MatureSetting> build() async {
    if (ref.watch(inDemoProvider)) return const MatureSetting();
    try {
      final text = await AppStore.instance.read(_name);
      final json = text == null ? null : jsonDecode(text);
      final show = json is Map && json['showMature'] == true;
      return MatureSetting(
        // Who had them on before the lock keeps them.
        unlocked: kIsWeb || show || (json is Map && json['unlocked'] == true),
        show: show,
      );
    } on FormatException {
      return const MatureSetting(unlocked: kIsWeb);
    }
  }

  Future<void> _save(MatureSetting next) async {
    if (ref.read(inDemoProvider)) return;
    state = AsyncData(next);
    await AppStore.instance.write(
      _name,
      jsonEncode({'showMature': next.show, 'unlocked': next.unlocked}),
    );
  }

  Future<void> setShow(bool on) async {
    final now = state.value ?? const MatureSetting();
    if (!now.unlocked) return;
    await _save(MatureSetting(unlocked: true, show: on));
  }

  Future<void> unlock() => _save(
    MatureSetting(unlocked: true, show: state.value?.show ?? false),
  );

  /// Hides the setting again, and the mods with it.
  Future<void> lock() => _save(const MatureSetting());
}
