import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/client.dart';

import '../platform/store.dart';

import 'demo.dart';
import 'link.dart';
import 'outbox.dart';

/// Where the outbox is saved ([AppStore]).
const outboxName = 'outbox.json';

/// The demo's own outbox, so it never mixes with the paired PC's.
const demoOutboxName = 'demo-outbox.json';

/// Control of the PC: mod switches and the reload button. Online, switches
/// go out at once (in small batches); offline they wait in the outbox and
/// replay when the PC is back.
final remoteProvider = FutureProvider<RemoteControl?>((ref) async {
  final client = await ref.watch(syncClientProvider.future);
  if (client == null) return null;
  final outbox = await Outbox.load(
    AppStore.instance,
    ref.read(inDemoProvider) ? demoOutboxName : outboxName,
    client.pc.pcId,
  );
  final remote = RemoteControl(client, outbox);
  ref.onDispose(remote.dispose);
  return remote;
});

/// A message for the user from [RemoteControl]: a replay summary, or a
/// lost link. [report] holds the detail when something failed.
final class RemoteNotice {
  const RemoteNotice(this.text, {this.report});

  final String text;
  final ErrorReport? report;

  @override
  String toString() => text;
}

/// Messages for the user from [RemoteControl] (replay summaries).
final remoteNoticesProvider = StreamProvider<RemoteNotice>((ref) async* {
  final remote = await ref.watch(remoteProvider.future);
  if (remote == null) return;
  yield* remote.notices;
});

/// A switch the user flipped that the mirror does not show yet.
final class PendingSwitch {
  PendingSwitch(this.enabled);

  final bool enabled;
  final DateTime since = DateTime.now();

  /// The PC said it is done; waiting for the patch to reach the mirror.
  bool confirmed = false;
}

final class RemoteControl extends ChangeNotifier {
  RemoteControl(this.client, this.outbox) {
    _sub = client.changes.listen((_) => _onClientChange());
    scheduleMicrotask(_onClientChange);
  }

  final SyncClient client;
  final Outbox outbox;
  final _notices = StreamController<RemoteNotice>.broadcast();
  bool _replaying = false;

  /// Replay summaries, errors of changes that went through the outbox.
  Stream<RemoteNotice> get notices => _notices.stream;
  late final StreamSubscription<void> _sub;
  final _pending = <String, PendingSwitch>{};
  final _reloading = <String>{};

  /// How long a confirmed switch waits for the mirror before it gives up
  /// and shows the mirror again.
  static const _patchWait = Duration(seconds: 5);

  bool get online => client.status == LinkStatus.online;

  static String _key(String gameId, String modId) => '$gameId/$modId';

  /// What the switch of [mod] shows: the user's choice while it is on its
  /// way or waiting in the outbox, else the mirror.
  bool shownEnabled(ModSummary mod) =>
      _pending[_key(mod.gameId, mod.id)]?.enabled ??
      outbox.forMod(mod.gameId, mod.id)?.cmd.enabled ??
      mod.enabled;

  /// Sent, waiting for the PC's answer or the mirror.
  bool isPending(ModSummary mod) =>
      _pending.containsKey(_key(mod.gameId, mod.id));

  /// Waiting in the outbox for the PC.
  bool isQueued(ModSummary mod) => outbox.forMod(mod.gameId, mod.id) != null;

  /// Live sends need the mirror in step with the PC, and no replay going.
  bool get _live => client.inSync && !_replaying;

  bool isReloading(String gameId) => _reloading.contains(gameId);

  /// Taps within this window go to the PC as one batch: one op on the PC,
  /// so one Undo step and one reload.
  static const batchWindow = Duration(milliseconds: 300);

  final _queued = <String, _Queued>{};
  Timer? _flushTimer;

  /// Turns [mod] on or off on the PC. Returns an error report if it did
  /// not work, else null. Online, waits [batchWindow] after the last
  /// tap, then sends every queued switch together; flipping a mod back
  /// before then sends nothing for it. Offline, the change waits in the
  /// [outbox].
  Future<ErrorReport?> setEnabled(ModSummary mod, bool enabled) async {
    final key = _key(mod.gameId, mod.id);
    final earlier = _queued.remove(key);
    earlier?.done.complete(null); // Replaced by this tap.
    if (earlier != null && identical(_pending[key], earlier.pending)) {
      _pending.remove(key);
    }

    final cmd = SetModEnabled(
      cmdId: randomToken(12),
      createdAt: DateTime.now(),
      gameId: mod.gameId,
      modId: mod.id,
      enabled: enabled,
    );
    if (!_live) {
      _pending.remove(key);
      _restartTimer();
      await outbox.put(cmd, pcState: mod.enabled);
      notifyListeners();
      return null;
    }
    if (outbox.forMod(mod.gameId, mod.id) case final old?) {
      await outbox.removeIds([old.cmd.cmdId]);
    }
    if (earlier != null && enabled == mod.enabled) {
      // Back to what the PC has: nothing to send.
      _restartTimer();
      notifyListeners();
      return null;
    }
    final pending = _pending[key] = PendingSwitch(enabled);
    final item = _Queued(cmd, pending);
    _queued[key] = item;
    _restartTimer();
    notifyListeners();
    return item.done.future;
  }

  void _restartTimer() {
    _flushTimer?.cancel();
    _flushTimer = _queued.isEmpty ? null : Timer(batchWindow, _flush);
  }

  Future<void> _flush() async {
    _flushTimer = null;
    if (_queued.isEmpty) return;
    final batch = Map.of(_queued);
    _queued.clear();
    final errors = <String, ErrorReport>{};
    var lost = false;
    try {
      final results = await client.send([for (final q in batch.values) q.cmd]);
      final byId = {for (final r in results) r.cmdId: r};
      for (final MapEntry(:key, value: q) in batch.entries) {
        final r = byId[q.cmd.cmdId];
        if (r != null && r.isDone) {
          q.pending.confirmed = true;
        } else {
          errors[key] = _refused(
            q.cmd,
            r,
            r?.message ?? 'The PC refused (${r?.status.name ?? 'no answer'}).',
          );
        }
      }
    } on SyncException {
      // Link lost, or no answer: they may or may not have run. Keep them
      // (same ids) for the replay; the PC answers repeats `duplicate`.
      lost = true;
    }
    if (_disposed) return;
    if (lost) {
      for (final MapEntry(:key, value: q) in batch.entries) {
        await outbox.put(q.cmd, pcState: _mirrorEnabled(key) ?? !q.cmd.enabled);
        if (identical(_pending[key], q.pending)) _pending.remove(key);
        q.done.complete(null);
      }
      _notices.add(
        const RemoteNotice(
          'Lost the PC: your changes wait and go out when it is back.',
        ),
      );
      notifyListeners();
      return;
    }
    for (final MapEntry(:key, value: q) in batch.entries) {
      // A later tap on the same mod owns the entry now.
      if (errors.containsKey(key) && identical(_pending[key], q.pending)) {
        _pending.remove(key);
      }
      q.done.complete(errors[key]);
    }
    Timer(_patchWait + const Duration(milliseconds: 100), _settle);
    _settle();
    notifyListeners();
  }

  /// Presses [binding]'s key of [mod] in the running game (live only).
  /// Returns an error report if it did not happen, else null.
  Future<ErrorReport?> pressKey(
    ModSummary mod,
    KeyBinding binding, {
    bool reverse = false,
  }) async {
    return _sendOne(
      PressModKey(
        cmdId: randomToken(12),
        createdAt: DateTime.now(),
        gameId: mod.gameId,
        modId: mod.id,
        section: binding.section,
        reverse: reverse,
      ),
      refused: 'Key not pressed.',
    );
  }

  /// Puts [binding] of [mod] on look [index] (-1: off, for a toggle); the
  /// PC presses the key as often as needed (live only).
  Future<ErrorReport?> selectLook(
    ModSummary mod,
    KeyBinding binding,
    int index,
  ) => _sendOne(
    SelectLook(
      cmdId: randomToken(12),
      createdAt: DateTime.now(),
      gameId: mod.gameId,
      modId: mod.id,
      section: binding.section,
      index: index,
    ),
    refused: 'Look not changed.',
  );

  /// Puts [item] of [mod]'s in-game menu on [value] in the running game
  /// (null for an action: uses it once; live only).
  Future<ErrorReport?> setMenuItem(
    ModSummary mod,
    MenuItem item,
    double? value,
  ) => _sendOne(
    SetMenuItem(
      cmdId: randomToken(12),
      createdAt: DateTime.now(),
      gameId: mod.gameId,
      modId: mod.id,
      item: item.id,
      value: value,
    ),
    refused: 'Not changed.',
  );

  /// Applies a profile on the PC (live only). Returns an error report if
  /// it did not work, else null.
  Future<ErrorReport?> applyProfile(String gameId, String profileId) =>
      _sendOne(
        ApplyProfile(
          cmdId: randomToken(12),
          createdAt: DateTime.now(),
          gameId: gameId,
          profileId: profileId,
        ),
      );

  /// Turns every mod of [gameId] off on the PC (live only); the PC saves
  /// an automatic profile first.
  Future<ErrorReport?> turnAllOff(String gameId) => _sendOne(
    TurnAllOff(
      cmdId: randomToken(12),
      createdAt: DateTime.now(),
      gameId: gameId,
    ),
  );

  /// Asks the PC to download a mod from a mod source and install it
  /// (online only). The PC answers at once; progress shows in the game's
  /// `installs`. [fileId] null means the newest file. [folder] is where
  /// it goes under Mods ('' for the top); null lets the PC pick.
  /// [newCharacter] is a name to add to the PC's character list.
  Future<ErrorReport?> sendInstall({
    required String gameId,
    required String sourceId,
    required String itemId,
    String? fileId,
    String? title,
    String? folder,
    String? newCharacter,
  }) => _sendOne(
    InstallFromSource(
      cmdId: randomToken(12),
      createdAt: DateTime.now(),
      gameId: gameId,
      sourceId: sourceId,
      itemId: itemId,
      fileId: fileId,
      title: title,
      folder: folder,
      newCharacter: newCharacter,
    ),
  );

  /// Queues an install while the PC is offline: it goes out when the PC
  /// is back, and the PC checks then whether it still needs it. Replaces
  /// an install waiting for the same mod page.
  Future<void> queueInstall({
    required String gameId,
    required String sourceId,
    required String itemId,
    String? fileId,
    String? title,
    String? folder,
    String? newCharacter,
  }) async {
    await outbox.putInstall(
      InstallFromSource(
        cmdId: randomToken(12),
        createdAt: DateTime.now(),
        gameId: gameId,
        sourceId: sourceId,
        itemId: itemId,
        fileId: fileId,
        title: title,
        folder: folder,
        newCharacter: newCharacter,
        queued: true,
      ),
    );
    notifyListeners();
  }

  /// Removes one waiting install.
  Future<void> cancelQueuedInstall(QueuedInstall item) async {
    await outbox.removeIds([item.cmd.cmdId]);
    notifyListeners();
  }

  /// Starts failed download [downloadId] of [gameId] again on the PC
  /// (live only).
  Future<ErrorReport?> retryDownload(String gameId, String downloadId) =>
      _sendOne(
        RetryDownload(
          cmdId: randomToken(12),
          createdAt: DateTime.now(),
          gameId: gameId,
          downloadId: downloadId,
        ),
        refused: 'Not retried.',
      );

  /// Clears [gameId]'s completed downloads on the PC, for both apps (live
  /// only).
  Future<ErrorReport?> clearDownloads(String gameId) => _sendOne(
    ClearDownloads(
      cmdId: randomToken(12),
      createdAt: DateTime.now(),
      gameId: gameId,
    ),
    refused: 'Not cleared.',
  );

  /// Keeps mods the PC lists as a conflict (two) or as [duplicates]: it
  /// stops listing them (live only).
  Future<ErrorReport?> keepMods(
    String gameId,
    List<String> modIds, {
    required bool duplicates,
  }) => _sendOne(
    KeepMods(
      cmdId: randomToken(12),
      createdAt: DateTime.now(),
      gameId: gameId,
      duplicates: duplicates,
      modIds: modIds,
    ),
    refused: 'Not saved.',
  );

  /// Throws away download [downloadId] that waits at the PC (live only).
  Future<ErrorReport?> discardInstall(String gameId, String downloadId) =>
      _sendOne(
        DiscardInstall(
          cmdId: randomToken(12),
          createdAt: DateTime.now(),
          gameId: gameId,
          downloadId: downloadId,
        ),
        refused: 'Not discarded.',
      );

  /// Removes [mod] on the PC (online only): it goes to the PC's trash and
  /// Undo there brings it back.
  Future<ErrorReport?> deleteMod(ModSummary mod) => _sendOne(
    DeleteMod(
      cmdId: randomToken(12),
      createdAt: DateTime.now(),
      baseRev: mod.rev,
      gameId: mod.gameId,
      modId: mod.id,
    ),
    refused: 'Not removed.',
  );

  /// Sets which character [mod] is for on the PC (live only): an id,
  /// [unassignedOverride] for none, or null to let the PC work it out.
  /// [newCharacter] is the name of one to add to the PC's list instead.
  Future<ErrorReport?> setCharacter(
    ModSummary mod,
    String? character, {
    String? newCharacter,
  }) => _sendOne(
    SetCharacter(
      cmdId: randomToken(12),
      createdAt: DateTime.now(),
      gameId: mod.gameId,
      modId: mod.id,
      character: character,
      newCharacter: newCharacter,
    ),
    refused: 'Character not changed.',
  );

  ErrorReport _offline() => ErrorReport('${client.pc.pcName} is offline.');

  /// A report for [cmd] that the PC did not do. [result] null: no answer.
  /// Carries the PC's own report when it sent one.
  ErrorReport _refused(Command cmd, CommandResult? result, String message) =>
      ErrorReport(
        message,
        where: 'PC answer to ${cmd.kind}',
        data: {
          'pc': client.pc.pcName,
          'command': cmd.toJson(),
          'status': result?.status.name ?? 'no answer',
          'pcReport': ?result?.detail,
        },
      );

  ErrorReport _linkError(Command cmd, SyncException e, StackTrace s) =>
      ErrorReport.from(
        e,
        s,
        message: e.message,
        where: 'Send ${cmd.kind}',
        data: {
          'pc': client.pc.pcName,
          'status': client.status.name,
          'command': cmd.toJson(),
        },
      );

  Future<ErrorReport?> _sendOne(
    Command cmd, {
    String refused = 'The PC refused.',
  }) async {
    if (!online) return _offline();
    try {
      final result = (await client.send([cmd])).single;
      return result.isDone
          ? null
          : _refused(cmd, result, result.message ?? refused);
    } on SyncException catch (e, s) {
      return _linkError(cmd, e, s);
    }
  }

  /// Asks the PC to press the reload key in [gameId]. Returns an error
  /// report if it did not happen, else null.
  Future<ErrorReport?> reload(String gameId) async {
    if (!online) return _offline();
    if (!_reloading.add(gameId)) return null;
    notifyListeners();
    try {
      return await _sendOne(
        ReloadMods(
          cmdId: randomToken(12),
          createdAt: DateTime.now(),
          gameId: gameId,
        ),
        refused: 'Reload failed.',
      );
    } finally {
      _reloading.remove(gameId);
      notifyListeners();
    }
  }

  ModSummary? _mirrorMod(String key) {
    final slash = key.indexOf('/');
    return client.mirror?.games[key.substring(0, slash)]?.mods
        .where((m) => m.id == key.substring(slash + 1))
        .firstOrNull;
  }

  bool? _mirrorEnabled(String key) => _mirrorMod(key)?.enabled;

  void _onClientChange() {
    if (_disposed) return;
    _settle();
    if (client.inSync && !outbox.isEmpty && !_replaying) {
      unawaited(replay());
    }
  }

  /// Sends the outbox once the mirror is in step with the PC: drops
  /// changes the PC already has, mods that are gone and expired ones, sends
  /// the rest as one batch, and posts a summary to [notices]. Visible for
  /// tests; runs by itself after reconnecting.
  Future<void> replay() async {
    if (_replaying || outbox.isEmpty || !client.inSync) return;
    _replaying = true;
    notifyListeners();
    var applied = 0, gone = 0, expired = 0, installs = 0;
    final failures = <String>[];
    final failed = <Map<String, Object?>>[];
    try {
      final now = DateTime.now();
      final drop = <String>[];
      final send = <OutboxItem>[];
      for (final item in outbox.items) {
        final mod = _mirrorMod(_key(item.cmd.gameId, item.cmd.modId));
        if (now.difference(item.queuedAt) > Outbox.maxAge) {
          expired++;
          drop.add(item.cmd.cmdId);
        } else if (mod == null) {
          gone++;
          drop.add(item.cmd.cmdId);
        } else if (mod.enabled == item.cmd.enabled) {
          applied++; // The PC already has it.
          drop.add(item.cmd.cmdId);
        } else {
          send.add(item);
        }
      }
      final sendInstalls = <QueuedInstall>[];
      for (final item in outbox.installs) {
        if (now.difference(item.queuedAt) > Outbox.maxAge) {
          expired++;
          drop.add(item.cmd.cmdId);
        } else {
          sendInstalls.add(item);
        }
      }
      await outbox.removeIds(drop);
      if (send.isNotEmpty || sendInstalls.isNotEmpty) {
        final results = await client.send([
          for (final i in send) i.cmd,
          for (final i in sendInstalls) i.cmd,
        ]);
        final byId = {for (final r in results) r.cmdId: r};
        for (final item in sendInstalls) {
          final r = byId[item.cmd.cmdId];
          if (r != null && r.isDone) {
            installs++;
          } else {
            final name = item.cmd.title ?? 'Mod ${item.cmd.itemId}';
            failures.add('$name: ${r?.message ?? 'no answer'}');
            failed.add(_refused(item.cmd, r, '$name failed').toJson());
          }
        }
        await outbox.removeIds([for (final i in sendInstalls) i.cmd.cmdId]);
        for (final item in send) {
          final r = byId[item.cmd.cmdId];
          final key = _key(item.cmd.gameId, item.cmd.modId);
          if (r != null && r.isDone) {
            applied++;
            // Keep showing it until the patch arrives.
            _pending[key] = PendingSwitch(item.cmd.enabled)..confirmed = true;
          } else {
            final name = _mirrorMod(key)?.name ?? item.cmd.modId;
            failures.add('$name: ${r?.message ?? 'no answer'}');
            failed.add(_refused(item.cmd, r, '$name failed').toJson());
          }
        }
        await outbox.removeIds([for (final i in send) i.cmd.cmdId]);
        Timer(_patchWait + const Duration(milliseconds: 100), _settle);
      }
    } on SyncException {
      return; // Still queued; tried again at the next connection.
    } finally {
      _replaying = false;
      if (!_disposed) notifyListeners();
    }
    if (_disposed) return;
    final parts = [
      if (applied > 0) '$applied applied',
      if (installs > 0)
        '$installs install${installs == 1 ? '' : 's'} sent to the PC',
      if (failures.isNotEmpty) '${failures.length} failed',
      if (gone > 0) '$gone mod${gone == 1 ? '' : 's'} gone from the PC',
      if (expired > 0) '$expired expired (older than 7 days)',
    ];
    if (parts.isNotEmpty) {
      final text =
          'Waiting changes: ${parts.join(', ')}.'
          '${failures.isEmpty ? '' : '\n${failures.join('\n')}'}';
      _notices.add(
        RemoteNotice(
          text,
          report: failed.isEmpty
              ? null
              : ErrorReport(
                  text,
                  where: 'Replay waiting changes',
                  data: {'failed': failed},
                ),
        ),
      );
    }
  }

  /// Removes one waiting change.
  Future<void> cancelQueued(OutboxItem item) async {
    await outbox.removeIds([item.cmd.cmdId]);
    notifyListeners();
  }

  Future<void> cancelAllQueued() async {
    await outbox.clear();
    notifyListeners();
  }

  /// Drops switches the mirror now shows, and old confirmed ones.
  void _settle() {
    if (_disposed) return;
    final mirror = client.mirror;
    final now = DateTime.now();
    final before = _pending.length;
    if (mirror == null) return;
    _pending.removeWhere((key, s) {
      if (!s.confirmed) return false;
      final mod = _mirrorMod(key);
      return mod == null ||
          mod.enabled == s.enabled ||
          now.difference(s.since) > _patchWait;
    });
    if (_pending.length != before) notifyListeners();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _flushTimer?.cancel();
    for (final q in _queued.values) {
      q.done.complete(null);
    }
    _queued.clear();
    _sub.cancel();
    _notices.close();
    super.dispose();
  }
}

final class _Queued {
  _Queued(this.cmd, this.pending);

  final SetModEnabled cmd;
  final PendingSwitch pending;
  final done = Completer<ErrorReport?>();
}
