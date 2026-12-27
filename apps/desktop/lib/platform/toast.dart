import 'package:flutter/services.dart';

enum ToastPosition { top, bottom }

/// In-game toast: a short notice drawn over the game by a native window that
/// never takes focus. See
/// windows/runner/toast_window.cpp.
abstract final class GameToast {
  static const _channel = MethodChannel('moe/toast');

  static Future<void> show(
    String text, {
    Duration duration = const Duration(seconds: 3),
    ToastPosition position = ToastPosition.top,
  }) {
    return _channel.invokeMethod<void>('show', {
      'text': text,
      'durationMs': duration.inMilliseconds,
      'position': position.name,
    });
  }

  static Future<void> hide() => _channel.invokeMethod<void>('hide');
}
