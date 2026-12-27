import 'package:flutter/services.dart';

/// The app's own window and its tray icon. See
/// windows/runner/flutter_window.cpp (channel `moe/window`).
///
/// Start the app with `--minimized` (or `--tray`) to start in the tray.
abstract final class AppWindow {
  static const _channel = MethodChannel('moe/window');

  /// Minimizing the window hides it in the tray instead of the taskbar.
  static Future<void> setMinimizeToTray(bool on) =>
      _guard(() => _channel.invokeMethod<void>('setMinimizeToTray', on));

  /// Hides the window now; the tray icon brings it back.
  static Future<void> hideToTray() =>
      _guard(() => _channel.invokeMethod<void>('hideToTray'));

  static Future<void> show() =>
      _guard(() => _channel.invokeMethod<void>('show'));

  /// Missing in tests and other hosts: nothing to do.
  static Future<void> _guard(Future<void> Function() call) async {
    try {
      await call();
    } on MissingPluginException {
      // No native window here.
    }
  }
}
