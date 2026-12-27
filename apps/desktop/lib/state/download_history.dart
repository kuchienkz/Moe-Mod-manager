import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:path/path.dart' as p;

import 'downloads.dart';
import 'remote_installs.dart';
import 'settings.dart';

/// Completed downloads per game (game id to entries, newest first), from
/// the PC's own queue and from the phone. Saved in app data as
/// `download-history.json`, so the list survives restarts. Only done ones:
/// failed ones stay in their queue until retried or removed.
final downloadHistoryProvider =
    NotifierProvider<DownloadHistory, Map<String, List<DownloadInfo>>>(
      DownloadHistory.new,
    );

class DownloadHistory extends Notifier<Map<String, List<DownloadInfo>>> {
  /// Entries kept per game; older ones drop off.
  @visibleForTesting
  static const keep = 100;

  static const _fileName = 'download-history.json';

  File? _file;
  Future<void> _saving = Future.value();
  late final Future<void> loaded = _load();

  @override
  Map<String, List<DownloadInfo>> build() {
    unawaited(loaded);
    return const {};
  }

  Future<void> _load() async {
    final dir = await ref.read(appDataDirProvider.future);
    final file = _file = File(p.join(dir.path, _fileName));
    final read = <String, List<DownloadInfo>>{};
    try {
      if (await file.exists()) {
        final json = jsonDecode(await file.readAsString());
        if (json case {'games': final Map<String, Object?> games}) {
          for (final MapEntry(:key, :value) in games.entries) {
            read[key] = [
              for (final e in value as List? ?? const []) ?_entry(e),
            ];
          }
        }
      }
    } on FormatException {
      // Unreadable: start empty; the next save replaces it.
    } on FileSystemException {
      // As above.
    }
    if (!ref.mounted) return;
    // Anything added while loading goes on top.
    state = {
      for (final g in {...read.keys, ...state.keys})
        g: [...?state[g], ...?read[g]].take(keep).toList(),
    };
  }

  static DownloadInfo? _entry(Object? json) {
    try {
      return DownloadInfo.fromJson((json! as Map).cast<String, Object?>());
    } catch (_) {
      return null;
    }
  }

  /// Records a completed download of [gameId].
  void add(String gameId, DownloadInfo done) {
    state = {
      ...state,
      gameId: [
        done,
        for (final d in state[gameId] ?? const <DownloadInfo>[])
          if (d.id != done.id) d,
      ].take(keep).toList(),
    };
    _save();
  }

  /// Starts failed download [id] of [gameId] again, wherever it came
  /// from. Returns false if there is no such failed download.
  bool retry(String gameId, String id) {
    final own = ref
        .read(downloadQueueProvider)
        .where((j) => j.id == id && j.gameId == gameId)
        .firstOrNull;
    if (own != null) {
      if (own.state != DownloadState.failed) return false;
      ref.read(downloadQueueProvider.notifier).retry(id);
      return true;
    }
    return ref.read(remoteInstallsProvider.notifier).retry(id, gameId: gameId);
  }

  /// Clears [gameId]'s completed downloads for both apps: this history and
  /// the finished phone installs the phone lists. The queue and failed
  /// ones stay.
  void clearCompleted(String gameId) {
    clear(gameId);
    ref.read(remoteInstallsProvider.notifier).clearDone(gameId);
  }

  /// Forgets every completed download of [gameId].
  void clear(String gameId) {
    if (state[gameId]?.isEmpty ?? true) return;
    state = {...state, gameId: const []};
    _save();
  }

  void _save() {
    final snapshot = state;
    _saving = _saving.then((_) async {
      await loaded;
      final file = _file;
      if (file == null) return;
      final tmp = File('${file.path}.tmp');
      try {
        await tmp.writeAsString(
          jsonEncode({
            'format': 1,
            'games': {
              for (final MapEntry(:key, :value) in snapshot.entries)
                key: [for (final d in value) d.toJson()],
            },
          }),
          flush: true,
        );
        await tmp.rename(file.path);
      } on FileSystemException {
        // Kept in memory; written with the next change.
      }
    });
  }
}

/// [gameId]'s downloads as both apps list them: the queue (PC downloads
/// and installs sent from the phone, oldest first), then the history
/// (newest first).
List<DownloadInfo> downloadsOf(Ref ref, String gameId) => downloadList(
  gameId,
  queue: ref.read(downloadQueueProvider),
  phone: ref.read(remoteInstallsProvider),
  history: ref.read(downloadHistoryProvider)[gameId] ?? const [],
);

/// [downloadsOf], from the lists themselves (also for widgets, which
/// watch them).
List<DownloadInfo> downloadList(
  String gameId, {
  required List<DownloadJob> queue,
  required List<RemoteJob> phone,
  required List<DownloadInfo> history,
}) {
  final active = [
    for (final j in queue)
      if (j.gameId == gameId) j.toInfo(),
    for (final j in phone)
      if (j.gameId == gameId && j.state != RemoteInstallState.done) j.toInfo(),
  ]..sort((a, b) => a.at.compareTo(b.at));
  return [...active, ...history];
}
