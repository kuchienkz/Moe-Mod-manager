/// Who asked for a download.
enum DownloadOrigin {
  /// The PC's own "Download" (Find mods online on the PC).
  pc,

  /// "Send to PC" from the phone or the web remote.
  phone,
}

enum DownloadStatus {
  /// Waiting for its turn (one download at a time).
  queued,
  downloading,

  /// Unpacking and checking.
  installing,

  /// Downloaded; installed at the PC by hand ("Install…").
  ready,

  /// Waiting for a decision at the PC.
  waiting,

  /// Installed, or not needed (already there).
  done,
  failed;

  /// Still in the queue: not done and not failed.
  bool get active => this != done && this != failed;
}

/// One download on the PC, from either side, as both apps list it. The
/// PC keeps the list (queue and history); the phone mirrors it, so Clear
/// and Retry on either side show on both.
final class DownloadInfo {
  const DownloadInfo({
    required this.id,
    required this.origin,
    required this.title,
    required this.sourceId,
    required this.itemId,
    required this.status,
    required this.at,
    this.fileName,
    this.progress,
    this.message,
    this.detail,
  });

  /// Stable id: the command id for phone installs.
  final String id;
  final DownloadOrigin origin;

  /// The mod's title.
  final String title;
  final String sourceId;
  final String itemId;
  final DownloadStatus status;

  /// When it was asked for, or when it finished once [status] is done or
  /// failed.
  final DateTime at;

  /// The file, once known.
  final String? fileName;

  /// 0 to 100 while downloading, when the size is known.
  final int? progress;

  /// Why it waits or failed, or what was installed.
  final String? message;

  /// The PC's error report (`ErrorReport.toJson`) when it failed.
  final Map<String, Object?>? detail;

  bool get canRetry => status == DownloadStatus.failed;

  Map<String, Object?> toJson() => {
    'id': id,
    'origin': origin.name,
    'title': title,
    'sourceId': sourceId,
    'itemId': itemId,
    'status': status.name,
    'at': at.toUtc().toIso8601String(),
    'fileName': ?fileName,
    'progress': ?progress,
    'message': ?message,
    'detail': ?detail,
  };

  factory DownloadInfo.fromJson(Map<String, Object?> json) => DownloadInfo(
    id: json['id']! as String,
    origin:
        DownloadOrigin.values.asNameMap()[json['origin']] ?? DownloadOrigin.pc,
    title: json['title']! as String,
    sourceId: json['sourceId']! as String,
    itemId: json['itemId']! as String,
    status:
        DownloadStatus.values.asNameMap()[json['status']] ??
        DownloadStatus.failed,
    at: DateTime.parse(json['at']! as String),
    fileName: json['fileName'] as String?,
    progress: json['progress'] as int?,
    message: json['message'] as String?,
    detail: (json['detail'] as Map?)?.cast<String, Object?>(),
  );
}

/// A word or two for [d]'s state.
String downloadStatusText(DownloadInfo d) => switch (d.status) {
  DownloadStatus.queued => 'waiting for its turn',
  DownloadStatus.downloading =>
    d.progress == null ? 'downloading' : 'downloading ${d.progress} %',
  DownloadStatus.installing => 'installing',
  DownloadStatus.ready => 'ready to install',
  DownloadStatus.waiting => d.message ?? 'waiting at the PC',
  DownloadStatus.done => d.message ?? 'installed',
  DownloadStatus.failed =>
    d.message == null ? 'failed' : 'failed: ${d.message}',
};
