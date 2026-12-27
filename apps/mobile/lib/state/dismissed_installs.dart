import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/store.dart';

/// Finished install rows (done or failed) the user hid on this phone, by
/// job id. The PC keeps them; only this phone stops showing them. Saved,
/// so they stay hidden after a restart.
final dismissedInstallsProvider =
    NotifierProvider<DismissedInstalls, Set<String>>(DismissedInstalls.new);

class DismissedInstalls extends Notifier<Set<String>> {
  /// Ids kept; the PC keeps only a few finished jobs per game anyway.
  static const _keep = 200;

  static const _name = 'dismissed_installs.json';

  final _order = <String>[];

  @override
  Set<String> build() {
    Future.microtask(_load);
    return const {};
  }

  Future<void> _load() async {
    try {
      final text = await AppStore.instance.read(_name);
      if (text == null) return;
      final ids = (jsonDecode(text) as List).cast<String>();
      if (!ref.mounted) return;
      _order
        ..clear()
        ..addAll(ids)
        ..addAll(state.where((id) => !ids.contains(id)));
      state = {..._order};
    } catch (_) {
      // A bad file only means old rows show again.
    }
  }

  /// Hides the rows of [ids].
  Future<void> dismiss(Iterable<String> ids) async {
    for (final id in ids) {
      if (!state.contains(id)) _order.add(id);
    }
    while (_order.length > _keep) {
      _order.removeAt(0);
    }
    state = {..._order};
    try {
      await AppStore.instance.write(_name, jsonEncode(_order));
    } catch (_) {
      // Hidden for now; shows again after a restart.
    }
  }
}
