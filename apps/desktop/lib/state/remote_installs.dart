import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sources/moe_sources.dart';
import 'package:path/path.dart' as p;

import 'download_history.dart';
import 'errors.dart';
import 'game_bridge.dart';
import 'game_library.dart';
import 'previews.dart';
import 'settings.dart';
import 'sources.dart';

/// One install the phone asked for.
final class RemoteJob {
  const RemoteJob({
    required this.id,
    required this.gameId,
    required this.link,
    required this.title,
    required this.state,
    required this.at,
    this.progress,
    this.message,
    this.report,
    this.archive,
    this.folder,
    this.newCharacter,
    this.modIds = const [],
    this.queued = false,
  });

  /// The command's id.
  final String id;
  final String gameId;

  /// Item, and the file once known.
  final SourceLink link;
  final String title;
  final RemoteInstallState state;
  final DateTime at;
  final int? progress;
  final String? message;

  /// What went wrong, when it failed or could not install on its own.
  final ErrorReport? report;

  /// The downloaded archive, kept while the job waits for the PC.
  final File? archive;

  /// Folder under Mods picked on the phone ('' for the top); null: the
  /// PC picks.
  final String? folder;

  /// Character made on the phone, added when the mod goes in [folder].
  final GameCharacter? newCharacter;

  /// The mods it installed, once done, so the phone can turn them on.
  final List<String> modIds;

  /// Waited on the phone while the PC was offline.
  final bool queued;

  RemoteJob copyWith({
    SourceLink? link,
    String? title,
    RemoteInstallState? state,
    int? Function()? progress,
    String? Function()? message,
    ErrorReport? Function()? report,
    File? Function()? archive,
    List<String>? modIds,
  }) => RemoteJob(
    id: id,
    gameId: gameId,
    link: link ?? this.link,
    title: title ?? this.title,
    state: state ?? this.state,
    at: at,
    progress: progress != null ? progress() : this.progress,
    message: message != null ? message() : this.message,
    report: report != null ? report() : this.report,
    archive: archive != null ? archive() : this.archive,
    folder: folder,
    newCharacter: newCharacter,
    modIds: modIds ?? this.modIds,
    queued: queued,
  );

  /// As both apps list it ([GameState.downloads]).
  DownloadInfo toInfo() => DownloadInfo(
    id: id,
    origin: DownloadOrigin.phone,
    title: title,
    sourceId: link.sourceId,
    itemId: link.itemId,
    status: switch (state) {
      RemoteInstallState.downloading => DownloadStatus.downloading,
      RemoteInstallState.installing => DownloadStatus.installing,
      RemoteInstallState.waiting => DownloadStatus.waiting,
      RemoteInstallState.done => DownloadStatus.done,
      RemoteInstallState.failed => DownloadStatus.failed,
    },
    at: at,
    progress: progress,
    message: message,
    detail: report?.toJson(),
  );

  RemoteInstall toWire() => RemoteInstall(
    id: id,
    sourceId: link.sourceId,
    itemId: link.itemId,
    title: title,
    state: state,
    progress: progress,
    message: message,
    detail: report?.toJson(),
    modIds: modIds,
  );
}

final remoteInstallsProvider =
    NotifierProvider<RemoteInstallsController, List<RemoteJob>>(
      RemoteInstallsController.new,
    );

/// Runs installs sent from the phone, one at a time, following the
/// "Installs from the phone" setting ([PhoneInstallMode]).
class RemoteInstallsController extends Notifier<List<RemoteJob>> {
  Future<void> _queue = Future.value();

  /// Finished jobs kept per game, so the phone sees the outcome.
  static const _keepFinished = 5;

  @override
  List<RemoteJob> build() => const [];

  List<RemoteJob> forGame(String gameId) => [
    for (final j in state)
      if (j.gameId == gameId) j,
  ];

  /// Accepts [c] and starts it in the background. The answer is immediate;
  /// progress shows in the synced state.
  CommandResult start(InstallFromSource c) {
    CommandResult reject(String m) => CommandResult(
      cmdId: c.cmdId,
      status: CommandStatus.rejected,
      message: m,
    );
    if (BuiltinGames.byId(c.gameId) == null ||
        ref.read(gameLibraryProvider(c.gameId)).modsRoot == null) {
      return reject('This game is not set up on the PC.');
    }
    final source = sourceById(ref.read(modSourcesProvider), c.sourceId);
    if (source == null || !source.supportsGame(c.gameId)) {
      return reject('The PC does not know this mod source.');
    }
    GameCharacter? newCharacter;
    var wanted = c.folder;
    if (c.newCharacter?.trim() case final name?) {
      final game = ref.read(gameProvider(c.gameId));
      // Known by now (sent twice, or added at the PC): just use it.
      final known = game.characterNamed(name);
      if (known == null) {
        if (game.newCharacterProblem(name) case final problem?) {
          return reject('New character: $problem');
        }
      }
      newCharacter = known ?? GameCharacter.named(name);
      wanted = MasterFolders.characterFolder(newCharacter.name);
    }
    final folder = switch (wanted) {
      null => null,
      final f when f.trim().isEmpty => '',
      final f => MasterFolders.cleanPath(f),
    };
    if (wanted != null &&
        (folder == null || folder.split('/').any(ModFolderName.isDisabled))) {
      return reject('That folder name cannot be used.');
    }
    if (state.any(
      (j) =>
          j.link.sourceId == c.sourceId &&
          j.link.itemId == c.itemId &&
          j.gameId == c.gameId &&
          (j.state == RemoteInstallState.downloading ||
              j.state == RemoteInstallState.installing),
    )) {
      return CommandResult(
        cmdId: c.cmdId,
        status: CommandStatus.applied,
        message: 'Already on its way.',
      );
    }
    final job = RemoteJob(
      id: c.cmdId,
      gameId: c.gameId,
      link: SourceLink(
        sourceId: c.sourceId,
        itemId: c.itemId,
        fileId: c.fileId,
      ),
      title: c.title ?? 'Mod ${c.itemId}',
      state: RemoteInstallState.downloading,
      at: DateTime.now(),
      progress: 0,
      folder: folder,
      newCharacter: newCharacter,
      queued: c.queued,
    );
    _put(job);
    _queue = _queue.then((_) => _run(job.id, source));
    return CommandResult(
      cmdId: c.cmdId,
      status: CommandStatus.applied,
      message: 'Sent. The PC is downloading it.',
    );
  }

  /// Starts failed job [id] of [gameId] again, from the top. Returns false
  /// if there is no such failed job, or its source is gone.
  bool retry(String id, {required String gameId}) {
    final job = state.where((j) => j.id == id).firstOrNull;
    if (job == null ||
        job.gameId != gameId ||
        job.state != RemoteInstallState.failed) {
      return false;
    }
    final source = sourceById(ref.read(modSourcesProvider), job.link.sourceId);
    if (source == null) return false;
    _update(
      id,
      (j) => j.copyWith(
        state: RemoteInstallState.downloading,
        progress: () => 0,
        message: () => null,
        report: () => null,
      ),
    );
    _queue = _queue.then((_) => _run(id, source));
    return true;
  }

  /// Drops the done jobs of [gameId] (the phone stops listing them).
  void clearDone(String gameId) {
    state = [
      for (final j in state)
        if (j.gameId != gameId || j.state != RemoteInstallState.done) j,
    ];
  }

  /// Forgets a job (and its archive).
  Future<void> dismiss(String id) async {
    final job = state.where((j) => j.id == id).firstOrNull;
    if (job == null) return;
    state = [
      for (final j in state)
        if (j.id != id) j,
    ];
    await _deleteArchive(job.archive);
  }

  /// Marks a waiting job as handled at the PC.
  Future<void> finishedAtPc(String id, {required bool installed}) async {
    final job = state.where((j) => j.id == id).firstOrNull;
    if (job == null) return;
    await _deleteArchive(job.archive);
    _update(
      id,
      (j) => j.copyWith(
        state: installed ? RemoteInstallState.done : RemoteInstallState.failed,
        message: () =>
            installed ? 'Installed at the PC.' : 'Cancelled at the PC.',
        archive: () => null,
      ),
    );
  }

  // --- The job --------------------------------------------------------

  /// Runs the job; an error nobody expected fails it, with its report.
  Future<void> _run(String id, ModSource source) async {
    try {
      await _runJob(id, source);
    } catch (e, s) {
      final report = reportOf(
        e,
        s,
        where: 'Install sent from the phone',
        data: {'job': id, 'source': source.id},
      );
      _update(
        id,
        (j) => j.copyWith(
          state: RemoteInstallState.failed,
          progress: () => null,
          message: () => report.message,
          report: () => report,
        ),
      );
    }
  }

  Future<void> _runJob(String id, ModSource source) async {
    RemoteJob? job() => state.where((j) => j.id == id).firstOrNull;
    Map<String, Object?> facts() => {
      'job': id,
      'game': job()?.gameId,
      'link': job()?.link.toJson(),
    };
    void fail(String m, [Object? e, StackTrace? s]) => _update(
      id,
      (j) => j.copyWith(
        state: RemoteInstallState.failed,
        progress: () => null,
        message: () => m,
        report: () => e == null
            ? null
            : reportOf(
                e,
                s,
                where: 'Install sent from the phone',
                message: m,
                data: facts(),
              ),
      ),
    );
    void wait(String m, [ErrorReport? report]) => _update(
      id,
      (j) => j.copyWith(
        state: RemoteInstallState.waiting,
        progress: () => null,
        message: () => m,
        report: () => report,
      ),
    );

    final start = job();
    if (start == null) return;
    final gameId = start.gameId;

    final SourceItem item;
    try {
      item = await source.item(start.link.itemId);
    } on SourceException catch (e, s) {
      return fail(e.message, e, s);
    }
    final file = start.link.fileId == null
        ? item.files.firstOrNull
        : item.files.where((f) => f.id == start.link.fileId).firstOrNull;
    if (file == null) return fail('No file to download on that page.');
    final link = SourceLink(
      sourceId: source.id,
      itemId: item.id,
      fileId: file.id,
      // An older file is an old version: date it so updates show.
      updatedAt: identical(file, item.files.first)
          ? item.updatedAt
          : file.addedAt ?? item.updatedAt,
    );
    _update(id, (j) => j.copyWith(link: link, title: item.name));
    if (start.queued) {
      if (alreadyHave(ref.read(gameLibraryProvider(gameId)).mods, link)
          case final reason?) {
        return _update(
          id,
          (j) =>
              j.copyWith(state: RemoteInstallState.done, message: () => reason),
        );
      }
    }
    if (!source.supportsDirectDownload) {
      return wait('${source.name} needs the download done at the PC.');
    }

    // Download, reporting every 5 %.
    final File archive;
    try {
      final dir = await ref.read(downloadsDirProvider.future);
      var last = -5;
      // Waits while the PC's own download queue downloads.
      archive = await ref
          .read(downloadSlotProvider)
          .run(
            () => source.download(
              file,
              Directory(p.join(dir.path, id)),
              baseName: item.name,
              onProgress: (got, total) {
                if (total == null || total == 0) return;
                final pct = (got * 100 ~/ total).clamp(0, 100);
                if (pct - last < 5) return;
                last = pct;
                _update(id, (j) => j.copyWith(progress: () => pct));
              },
            ),
          );
    } on SourceException catch (e, s) {
      return fail(e.message, e, s);
    } on FileSystemException catch (e, s) {
      return fail(briefError(e), e, s);
    }
    if (job() == null) return _deleteArchive(archive); // Dismissed.
    _update(
      id,
      (j) => j.copyWith(
        state: RemoteInstallState.installing,
        progress: () => null,
        archive: () => archive,
      ),
    );

    final mode =
        ref.read(settingsProvider).value?.phoneInstalls ??
        PhoneInstallMode.auto;
    if (item.gameId != null && item.gameId != gameId) {
      final other = BuiltinGames.byId(item.gameId!)?.name ?? item.gameId;
      return wait('This mod is for $other. Decide at the PC.');
    }
    if (mode == PhoneInstallMode.waitForPc) {
      return wait('Downloaded. Install it at the PC.');
    }

    final lib = ref.read(gameLibraryProvider(gameId).notifier);
    final InstallPlan plan;
    try {
      plan = await lib.prepareInstall(archive.path, from: link);
    } on InstallException catch (e, s) {
      await _deleteArchive(archive);
      _update(id, (j) => j.copyWith(archive: () => null));
      return fail(e.message, e, s);
    } on FileSystemException catch (e, s) {
      return fail(briefError(e), e, s);
    }

    final decision = decideRemoteInstall(
      plan: plan,
      title: item.name,
      link: link,
      library: ref.read(gameLibraryProvider(gameId)).mods,
      careful: mode == PhoneInstallMode.autoIfClean,
      folder: start.folder,
    );
    switch (decision) {
      case RemoteWait(:final reason):
        await lib.discardInstall(plan);
        return wait(reason);
      case RemoteSkip(:final reason, :final linkTo):
        await lib.discardInstall(plan);
        if (linkTo != null && linkTo.source == null) {
          await lib.setSourceLink(linkTo, link);
        }
        await _deleteArchive(archive);
        _update(
          id,
          (j) => j.copyWith(
            state: RemoteInstallState.done,
            message: () => reason,
            archive: () => null,
          ),
        );
      case RemoteGo(:final choice):
        // Up and listening, so the new mod gets its pictures.
        ref.read(previewsProvider(gameId));
        final error = await lib.commitInstall(
          plan,
          choice,
          // An update stays where it was, as the character it was.
          newCharacter: !choice.replace && choice.parent == start.folder
              ? start.newCharacter
              : null,
        );
        if (error != null) {
          await lib.discardInstall(plan);
          return wait('Could not install on its own: ${error.message}', error);
        }
        await _deleteArchive(archive);
        final installed = installedBy(
          ref.read(gameLibraryProvider(gameId)).mods,
          choice,
        );
        // The page's first picture is the cover, as in the install dialog.
        if (item.images.firstOrNull case final cover?) {
          await lib.setPreviewFromUrl(installed, cover);
        }
        final where = choice.parent.isEmpty ? '' : ' in ${choice.parent}';
        _update(
          id,
          (j) => j.copyWith(
            state: RemoteInstallState.done,
            message: () =>
                '${choice.replace ? 'Updated' : 'Installed'} as '
                '${choice.name}$where${choice.enabled ? '' : ' (off)'}.',
            archive: () => null,
            modIds: [for (final m in installed) m.id],
          ),
        );
        ref.read(gameBridgeProvider).modsChanged(gameId, [
          '${choice.replace ? 'Updated' : 'Installed'} ${choice.name} '
              '(phone)',
        ]);
        unawaited(ref.read(modUpdatesProvider(gameId).notifier).check());
    }
  }

  /// Why a queued install of [link] is not needed, or null. It may have
  /// waited days: the PC may have this file by now, or a newer one from
  /// the same page. An older one is updated as usual.
  @visibleForTesting
  static String? alreadyHave(List<LibraryMod> mods, SourceLink link) {
    final same = [
      for (final m in mods)
        if (m.source case final s?
            when s.sourceId == link.sourceId && s.itemId == link.itemId)
          (mod: m, link: s),
    ];
    for (final (:mod, link: s) in same) {
      if (s.fileId != null && s.fileId == link.fileId) {
        return 'Already installed as ${mod.name}.';
      }
    }
    for (final (:mod, link: s) in same) {
      if ((s.updatedAt, link.updatedAt) case (final have?, final want?)
          when have.isAfter(want)) {
        return 'Not installed: ${mod.name} on the PC is a newer version.';
      }
    }
    return null;
  }

  void _put(RemoteJob job) {
    final others = [
      for (final j in state)
        if (j.id != job.id) j,
    ];
    // Keep running and waiting jobs, and the last few finished per game.
    final finished = <String, int>{};
    state = [
      job,
      for (final j in others)
        if (!_isFinished(j) ||
            (finished.update(j.gameId, (n) => n + 1, ifAbsent: () => 1) <=
                _keepFinished))
          j,
    ];
  }

  static bool _isFinished(RemoteJob j) =>
      j.state == RemoteInstallState.done ||
      j.state == RemoteInstallState.failed;

  void _update(String id, RemoteJob Function(RemoteJob) change) {
    if (!ref.mounted) return;
    RemoteJob? finished;
    state = [
      for (final j in state)
        if (j.id == id)
          switch (change(j)) {
            final n
                when n.state == RemoteInstallState.done &&
                    j.state != RemoteInstallState.done =>
              finished = n,
            final n => n,
          }
        else
          j,
    ];
    // Done: into the history, which outlives this list.
    if (finished case final j?) {
      final info = j.toInfo();
      ref
          .read(downloadHistoryProvider.notifier)
          .add(
            j.gameId,
            DownloadInfo(
              id: info.id,
              origin: info.origin,
              title: info.title,
              sourceId: info.sourceId,
              itemId: info.itemId,
              status: DownloadStatus.done,
              at: DateTime.now(),
              message: info.message,
            ),
          );
    }
  }

  static Future<void> _deleteArchive(File? f) async {
    if (f == null) return;
    try {
      await f.parent.delete(recursive: true);
    } on FileSystemException {
      // Cleared on the next start.
    }
  }
}
