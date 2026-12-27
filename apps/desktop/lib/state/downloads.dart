import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sources/moe_sources.dart';
import 'package:path/path.dart' as p;

import 'download_history.dart';
import 'errors.dart';
import 'sources.dart';

enum DownloadState {
  /// Waiting for the downloads before it.
  queued,
  downloading,

  /// Downloaded; waits for the user to install it.
  ready,
  failed,
}

/// One file in the download queue.
final class DownloadJob {
  const DownloadJob({
    required this.id,
    required this.gameId,
    required this.source,
    required this.item,
    required this.file,
    required this.at,
    this.state = DownloadState.queued,
    this.received = 0,
    this.total,
    this.archive,
    this.error,
  });

  final String id;
  final String gameId;
  final ModSource source;
  final SourceItem item;
  final SourceFile file;

  /// When it was asked for.
  final DateTime at;
  final DownloadState state;
  final int received;
  final int? total;
  final File? archive;
  final ErrorReport? error;

  /// 0..1, or null if the size is unknown.
  double? get fraction {
    final t = total ?? file.size;
    if (t == null || t == 0) return null;
    return (received / t).clamp(0, 1);
  }

  bool get active =>
      state == DownloadState.queued || state == DownloadState.downloading;

  /// As both apps list it ([GameState.downloads]).
  DownloadInfo toInfo({DownloadStatus? status, String? message}) =>
      DownloadInfo(
        id: id,
        origin: DownloadOrigin.pc,
        title: item.name,
        sourceId: source.id,
        itemId: item.id,
        fileName: file.name,
        status:
            status ??
            switch (state) {
              DownloadState.queued => DownloadStatus.queued,
              DownloadState.downloading => DownloadStatus.downloading,
              DownloadState.ready => DownloadStatus.ready,
              DownloadState.failed => DownloadStatus.failed,
            },
        at: status == DownloadStatus.done ? DateTime.now() : at,
        progress: state == DownloadState.downloading && fraction != null
            ? (fraction! * 100).floor()
            : null,
        message:
            message ??
            switch (state) {
              DownloadState.ready => 'Downloaded. Install it at the PC.',
              DownloadState.failed => error?.message,
              _ => null,
            },
        detail: error?.toJson(),
      );

  /// What the installed mod is linked to.
  SourceLink get link => SourceLink(
    sourceId: source.id,
    itemId: item.id,
    fileId: file.id,
    // An older file than the newest is an old version: date it so the
    // update check offers the newest.
    updatedAt: identical(file, item.files.firstOrNull)
        ? item.updatedAt
        : file.addedAt ?? item.updatedAt,
  );

  DownloadJob copyWith({
    DownloadState? state,
    int? received,
    int? Function()? total,
    File? Function()? archive,
    ErrorReport? Function()? error,
  }) => DownloadJob(
    id: id,
    gameId: gameId,
    source: source,
    item: item,
    file: file,
    at: at,
    state: state ?? this.state,
    received: received ?? this.received,
    total: total == null ? this.total : total(),
    archive: archive == null ? this.archive : archive(),
    error: error == null ? this.error : error(),
  );
}

/// Downloads from mod sources, one at a time in the background. Finished
/// files wait in the list until the user installs or dismisses them. In
/// memory only: the downloads folder is cleared on start.
final downloadQueueProvider =
    NotifierProvider<DownloadQueue, List<DownloadJob>>(DownloadQueue.new);

class DownloadQueue extends Notifier<List<DownloadJob>> {
  int _next = 0;
  bool _running = false;
  final _cancels = <String, CancelToken>{};

  @override
  List<DownloadJob> build() {
    ref.onDispose(() {
      for (final c in _cancels.values) {
        c.cancel();
      }
    });
    return const [];
  }

  /// The job for this file, if it is in the list.
  DownloadJob? jobFor(String sourceId, String fileId) => state
      .where((j) => j.source.id == sourceId && j.file.id == fileId)
      .firstOrNull;

  /// Adds [file] to the queue. Returns the job; an existing one for the
  /// same file is returned as is, or restarted if it failed.
  DownloadJob add({
    required String gameId,
    required ModSource source,
    required SourceItem item,
    required SourceFile file,
  }) {
    final have = jobFor(source.id, file.id);
    if (have != null) {
      if (have.state == DownloadState.failed) retry(have.id);
      return have;
    }
    final job = DownloadJob(
      // Unique across runs: the history keeps ids.
      id: 'd${DateTime.now().microsecondsSinceEpoch}-${_next++}',
      gameId: gameId,
      source: source,
      item: item,
      file: file,
      at: DateTime.now(),
    );
    state = [...state, job];
    unawaited(_pump());
    return job;
  }

  void retry(String id) {
    _update(
      id,
      (j) => j.copyWith(
        state: DownloadState.queued,
        received: 0,
        error: () => null,
      ),
    );
    unawaited(_pump());
  }

  /// Stops a download (or takes it out of the queue) and removes it.
  Future<void> cancel(String id) async {
    _cancels[id]?.cancel();
    await remove(id);
  }

  /// [id] went in: kept in the history ([downloadHistoryProvider]) and
  /// taken off the queue.
  Future<void> installed(String id, {String? message}) async {
    final job = state.where((j) => j.id == id).firstOrNull;
    if (job == null) return;
    ref
        .read(downloadHistoryProvider.notifier)
        .add(
          job.gameId,
          job.toInfo(
            status: DownloadStatus.done,
            message: message ?? 'Installed at the PC.',
          ),
        );
    await remove(id);
  }

  /// Removes a job and deletes its file.
  Future<void> remove(String id) async {
    final job = state.where((j) => j.id == id).firstOrNull;
    if (job == null) return;
    state = [
      for (final j in state)
        if (j.id != id) j,
    ];
    if (job.archive case final f?) await _deleteDir(f.parent);
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (true) {
        final job = state
            .where((j) => j.state == DownloadState.queued)
            .firstOrNull;
        if (job == null) return;
        await _run(job);
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _run(DownloadJob job) async {
    final cancel = CancelToken();
    _cancels[job.id] = cancel;
    try {
      // Waits while an install sent from the phone downloads.
      await ref.read(downloadSlotProvider).run(() => _download(job, cancel));
    } finally {
      _cancels.remove(job.id);
    }
  }

  Future<void> _download(DownloadJob job, CancelToken cancel) async {
    // Cancelled while waiting for its turn.
    if (cancel.cancelled || !_has(job.id)) return;
    _update(job.id, (j) => j.copyWith(state: DownloadState.downloading));
    Directory? dir;
    var lastTick = DateTime(0);
    try {
      final root = await ref.read(downloadsDirProvider.future);
      // One folder per job: two files of one item share a name.
      dir = Directory(p.join(root.path, job.id));
      final archive = await job.source.download(
        job.file,
        dir,
        baseName: job.item.name,
        cancel: cancel,
        onProgress: (got, total) {
          final now = DateTime.now();
          if (now.difference(lastTick).inMilliseconds < 150) return;
          lastTick = now;
          _update(job.id, (j) => j.copyWith(received: got, total: () => total));
        },
      );
      if (!_has(job.id)) {
        await _deleteDir(dir);
        return;
      }
      _update(
        job.id,
        (j) => j.copyWith(
          state: DownloadState.ready,
          received: j.total ?? j.file.size ?? j.received,
          archive: () => archive,
        ),
      );
    } on SourceCancelled {
      if (dir != null) await _deleteDir(dir);
    } catch (e, s) {
      if (dir != null) await _deleteDir(dir);
      _update(
        job.id,
        (j) => j.copyWith(
          state: DownloadState.failed,
          error: () => reportOf(
            e,
            s,
            where: 'Download',
            data: {
              'source': job.source.id,
              'item': job.item.id,
              'file': job.file.name,
            },
          ),
        ),
      );
    }
  }

  bool _has(String id) => state.any((j) => j.id == id);

  void _update(String id, DownloadJob Function(DownloadJob) f) {
    if (!ref.mounted || !_has(id)) return;
    state = [for (final j in state) j.id == id ? f(j) : j];
  }

  static Future<void> _deleteDir(Directory d) async {
    try {
      if (await d.exists()) await d.delete(recursive: true);
    } on FileSystemException {
      // Cleared on the next start.
    }
  }
}
