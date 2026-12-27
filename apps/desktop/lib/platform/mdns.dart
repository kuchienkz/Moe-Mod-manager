import 'package:flutter/services.dart';

/// Announces this PC on the network (mDNS / DNS-SD) through the Windows
/// DNS API. See windows/runner/mdns_announcer.cpp (channel `moe/mdns`).
abstract final class MdnsAnnouncer {
  static const _channel = MethodChannel('moe/mdns');

  /// Announces `name.type.local` on [port] with [txt]; replaces an earlier
  /// announcement. Returns false if Windows refused.
  static Future<bool> register({
    required String name,
    required String type,
    required int port,
    Map<String, String> txt = const {},
  }) async {
    try {
      return await _channel.invokeMethod<bool>('register', {
            'name': name,
            'type': type,
            'port': port,
            'txt': txt,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> unregister() async {
    try {
      await _channel.invokeMethod<void>('unregister');
    } on MissingPluginException {
      // Not on Windows.
    }
  }
}
