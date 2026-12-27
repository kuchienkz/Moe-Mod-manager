import 'dart:convert';

import 'package:moe_protocol/moe_protocol.dart';

import '../platform/store.dart';

/// A mod switch made while the PC was out of reach.
final class OutboxItem {
  const OutboxItem(this.cmd, this.queuedAt);

  final SetModEnabled cmd;
  final DateTime queuedAt;

  Map<String, Object?> toJson() => {
    'cmd': cmd.toJson(),
    'queuedAt': queuedAt.toUtc().toIso8601String(),
  };

  factory OutboxItem.fromJson(Map<String, Object?> json) => OutboxItem(
    Command.fromJson((json['cmd']! as Map).cast<String, Object?>())
        as SetModEnabled,
    DateTime.parse(json['queuedAt']! as String),
  );
}

/// A mod to install, queued while the PC was out of reach.
final class QueuedInstall {
  const QueuedInstall(this.cmd, this.queuedAt);

  final InstallFromSource cmd;
  final DateTime queuedAt;

  Map<String, Object?> toJson() => {
    'cmd': cmd.toJson(),
    'queuedAt': queuedAt.toUtc().toIso8601String(),
  };

  factory QueuedInstall.fromJson(Map<String, Object?> json) => QueuedInstall(
    Command.fromJson((json['cmd']! as Map).cast<String, Object?>())
        as InstallFromSource,
    DateTime.parse(json['queuedAt']! as String),
  );
}

/// Changes waiting for the PC, saved on the phone so they survive app
/// restarts. Switches are kept in order of
/// the last change, one per mod; installs in the order queued, one per
/// mod page.
final class Outbox {
  Outbox._(this._store, this._name, this.pcId, this._items, this._installs);

  /// Items older than this are dropped at the next replay ("expired").
  static const maxAge = Duration(days: 7);

  final AppStore? _store;
  final String _name;

  /// The PC these changes are for. A file for another PC is ignored.
  final String pcId;
  final List<OutboxItem> _items;
  final List<QueuedInstall> _installs;

  /// Mod switches waiting.
  List<OutboxItem> get items => List.unmodifiable(_items);

  /// Installs waiting.
  List<QueuedInstall> get installs => List.unmodifiable(_installs);

  /// Everything waiting, switches and installs.
  int get length => _items.length + _installs.length;
  bool get isEmpty => _items.isEmpty && _installs.isEmpty;

  /// In memory only (tests).
  factory Outbox.memory(String pcId) => Outbox._(null, '', pcId, [], []);

  static Future<Outbox> load(AppStore store, String name, String pcId) async {
    final items = <OutboxItem>[];
    final installs = <QueuedInstall>[];
    try {
      final text = await store.read(name);
      if (text != null) {
        final json = jsonDecode(text) as Map<String, Object?>;
        if (json['pcId'] == pcId) {
          for (final i in (json['items'] as List?) ?? const []) {
            try {
              items.add(OutboxItem.fromJson((i as Map).cast()));
            } catch (_) {
              // Unknown or broken item (other app version): skip it.
            }
          }
          for (final i in (json['installs'] as List?) ?? const []) {
            try {
              installs.add(QueuedInstall.fromJson((i as Map).cast()));
            } catch (_) {
              // As above.
            }
          }
        }
      }
    } on FormatException {
      // Unreadable: start empty.
    }
    return Outbox._(store, name, pcId, items, installs);
  }

  /// The install waiting for mod page [itemId] of [sourceId], if any.
  QueuedInstall? installFor(String gameId, String sourceId, String itemId) {
    for (final i in _installs) {
      if (i.cmd.gameId == gameId &&
          i.cmd.sourceId == sourceId &&
          i.cmd.itemId == itemId) {
        return i;
      }
    }
    return null;
  }

  /// Queues [cmd], replacing an earlier install from the same page.
  Future<void> putInstall(InstallFromSource cmd) async {
    _installs.removeWhere((i) => i.cmd.coalesceKey == cmd.coalesceKey);
    _installs.add(QueuedInstall(cmd, DateTime.now()));
    await _save();
  }

  OutboxItem? forMod(String gameId, String modId) {
    for (final i in _items) {
      if (i.cmd.gameId == gameId && i.cmd.modId == modId) return i;
    }
    return null;
  }

  /// Queues [cmd], replacing an earlier change to the same mod. If [cmd]
  /// asks for what the PC already has ([pcState], from the mirror), the
  /// earlier change is dropped and nothing is queued.
  Future<void> put(SetModEnabled cmd, {required bool pcState}) async {
    _items.removeWhere((i) => i.cmd.coalesceKey == cmd.coalesceKey);
    if (cmd.enabled != pcState) _items.add(OutboxItem(cmd, DateTime.now()));
    await _save();
  }

  Future<void> removeIds(Iterable<String> cmdIds) async {
    final ids = cmdIds.toSet();
    if (ids.isEmpty) return;
    final before = length;
    _items.removeWhere((i) => ids.contains(i.cmd.cmdId));
    _installs.removeWhere((i) => ids.contains(i.cmd.cmdId));
    if (length != before) await _save();
  }

  Future<void> clear() async {
    _items.clear();
    _installs.clear();
    await _save();
  }

  Future<void> _saving = Future.value();

  // One write at a time; each writes the latest list.
  Future<void> _save() =>
      _saving = _saving.then((_) => _write()).catchError((Object _) {});

  Future<void> _write() async {
    final store = _store;
    if (store == null) return;
    await store.write(
      _name,
      jsonEncode({
        'v': 1,
        'pcId': pcId,
        'items': [for (final i in _items) i.toJson()],
        'installs': [for (final i in _installs) i.toJson()],
      }),
    );
  }
}
