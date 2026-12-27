enum CommandStatus {
  /// Done.
  applied,

  /// Already applied earlier (same cmdId). Treat as done.
  duplicate,

  /// Target changed on the desktop after the command's baseRev. Nothing was
  /// done; the phone shows the user and may resend with `force`.
  conflict,

  /// Not valid now (mod gone, game not running for a live-only command...).
  rejected,

  /// Tried and failed (file locked, I/O error...).
  failed,
}

final class CommandResult {
  const CommandResult({
    required this.cmdId,
    required this.status,
    this.message,
    this.rev,
    this.detail,
  });

  final String cmdId;
  final CommandStatus status;

  /// Human-readable reason, for non-applied results.
  final String? message;

  /// Desktop revision after applying, if anything changed.
  final int? rev;

  /// The PC's full error report (`ErrorReport.toJson`), for "Copy detail"
  /// on the phone. Older PCs leave it out.
  final Map<String, Object?>? detail;

  bool get isDone =>
      status == CommandStatus.applied || status == CommandStatus.duplicate;

  Map<String, Object?> toJson() => {
    'cmdId': cmdId,
    'status': status.name,
    if (message != null) 'message': message,
    if (rev != null) 'rev': rev,
    if (detail != null) 'detail': detail,
  };

  factory CommandResult.fromJson(Map<String, Object?> json) => CommandResult(
    cmdId: json['cmdId']! as String,
    status: CommandStatus.values.byName(json['status']! as String),
    message: json['message'] as String?,
    rev: json['rev'] as int?,
    detail: (json['detail'] as Map?)?.cast<String, Object?>(),
  );
}
