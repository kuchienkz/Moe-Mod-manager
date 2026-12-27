import 'package:flutter/services.dart';
import 'package:moe_core/moe_core.dart';

/// A running game, as the runner sees it.
final class GameProcessInfo {
  const GameProcessInfo({
    required this.pid,
    required this.hasWindow,
    required this.foreground,
    required this.elevated,
  });

  final int pid;
  final bool hasWindow;

  /// The game window has the keyboard (key presses reach it).
  final bool foreground;

  /// Runs as administrator while this app does not: Windows drops our key
  /// presses (UIPI).
  final bool elevated;
}

enum KeyPressOutcome { sent, notRunning, notForeground, elevated, failed }

/// Finds the running game and presses keys in it, through the runner's
/// `moe/game` channel (windows/runner/game_bridge.cpp).
abstract final class GameProcessBridge {
  static const _channel = MethodChannel('moe/game');

  static Future<GameProcessInfo?> find(GameDefinition game) async {
    final map = await _channel.invokeMapMethod<String, Object?>('find', {
      'exes': game.executables,
    });
    if (map == null) return null;
    return GameProcessInfo(
      pid: map['pid']! as int,
      hasWindow: map['hasWindow']! as bool,
      foreground: map['foreground']! as bool,
      elevated: map['elevated']! as bool,
    );
  }

  /// Brings [game]'s window to the front, so keys reach it. Windows only
  /// allows this while our own window is in front (the user just clicked
  /// here). Waits until it is there, at most [frontWait]; false if not.
  static Future<bool> toFront(GameDefinition game) async {
    final now = await find(game);
    if (now == null || !now.hasWindow) return false;
    if (now.foreground) return true;
    await _channel.invokeMethod<bool>('toFront', {'exes': game.executables});
    final until = DateTime.now().add(frontWait);
    while (DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if ((await find(game))?.foreground ?? false) {
        // Games ignore input for a moment after they get the focus.
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return true;
      }
    }
    return false;
  }

  static const frontWait = Duration(seconds: 2);

  /// Presses [key] in [game] if its window is in front. Never moves focus.
  static Future<KeyPressOutcome> press(GameDefinition game, KeySpec key) async {
    final name = await _channel.invokeMethod<String>('pressKey', {
      'exes': game.executables,
      'vk': key.vk,
      'mods': [
        for (final m in KeyModifier.values)
          if (key.modifiers.contains(m))
            switch (m) {
              KeyModifier.ctrl => 0x11,
              KeyModifier.alt => 0x12,
              KeyModifier.shift => 0x10,
              KeyModifier.win => 0x5B,
            },
        ...key.held,
      ],
    });
    return KeyPressOutcome.values.asNameMap()[name] ?? KeyPressOutcome.failed;
  }

  /// Starts the elevated helper for [games] (UAC prompt; blocks the UI
  /// while it is up). Returns running, started, declined or failed.
  static Future<String> startHelper(List<GameDefinition> games) async =>
      await _channel.invokeMethod<String>('startHelper', {
        'exes': [for (final g in games) ...g.executables],
      }) ??
      'failed';

  static Future<bool> helperRunning() async =>
      await _channel.invokeMethod<bool>('helperRunning') ?? false;

  static Future<void> stopHelper() => _channel.invokeMethod<void>('stopHelper');

  static Future<bool> selfElevated() async =>
      await _channel.invokeMethod<bool>('selfElevated') ?? false;
}
