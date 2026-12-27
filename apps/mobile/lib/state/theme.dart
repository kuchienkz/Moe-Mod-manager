import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';

import '../platform/store.dart';
import 'link.dart';

/// The phone's colors: the PC's while [matchPc] is on, else its own.
final class PhoneTheme {
  const PhoneTheme({this.matchPc = true, this.choice = const ThemeChoice()});

  final bool matchPc;

  /// What the app shows. While matching, the last colors the PC sent, so
  /// they are there offline and right at the start.
  final ThemeChoice choice;

  Map<String, Object?> toJson() => {
    'matchPc': matchPc,
    'choice': choice.toJson(),
  };

  factory PhoneTheme.fromJson(Map<String, Object?> json) => PhoneTheme(
    matchPc: json['matchPc'] != false,
    choice: ThemeChoice.fromJson(json['choice']),
  );
}

/// The colors the PC sent last; null until it has (or from an older PC).
final pcThemeProvider = Provider<ThemeChoice?>((ref) {
  ref.watch(linkTickProvider);
  return ref.watch(syncClientProvider).value?.mirror?.theme;
});

final phoneThemeProvider =
    AsyncNotifierProvider<PhoneThemeController, PhoneTheme>(
      PhoneThemeController.new,
    );

class PhoneThemeController extends AsyncNotifier<PhoneTheme> {
  static const fileName = 'theme.json';

  @override
  Future<PhoneTheme> build() async {
    var saved = const PhoneTheme();
    try {
      final text = await AppStore.instance.read(fileName);
      if (text != null) {
        saved = PhoneTheme.fromJson(jsonDecode(text) as Map<String, Object?>);
      }
    } catch (_) {
      // Unreadable: the default colors.
    }
    return saved;
  }

  /// The PC's colors arrived or changed.
  Future<void> followPc(ThemeChoice pc) async {
    final now = await future;
    if (!now.matchPc || now.choice == pc) return;
    await _save(PhoneTheme(choice: pc));
  }

  /// The user's own colors for this device: it stops matching the PC.
  Future<void> setChoice(ThemeChoice choice) =>
      _save(PhoneTheme(matchPc: false, choice: choice));

  Future<void> setMatchPc(bool on) async {
    final now = await future;
    await _save(
      PhoneTheme(
        matchPc: on,
        choice: on ? ref.read(pcThemeProvider) ?? now.choice : now.choice,
      ),
    );
  }

  Future<void> _save(PhoneTheme next) async {
    state = AsyncData(next);
    try {
      await AppStore.instance.write(fileName, jsonEncode(next.toJson()));
    } catch (_) {
      // Not saved (storage full): it lasts until the app closes.
    }
  }
}
