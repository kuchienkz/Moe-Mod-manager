import 'dart:convert';

/// Something that went wrong, for the user: a short [message] to show, and
/// the full detail as JSON ([toPrettyJson]) for "Copy detail".
final class ErrorReport {
  ErrorReport(
    this.message, {
    this.error,
    this.stack,
    this.where,
    Map<String, Object?>? data,
    DateTime? at,
  }) : data = data ?? const {},
       at = at ?? DateTime.now();

  /// A report for [error], caught at [where]. [message] defaults to a
  /// short form of the error's text.
  factory ErrorReport.from(
    Object error,
    StackTrace? stack, {
    String? message,
    String? where,
    Map<String, Object?>? data,
  }) => ErrorReport(
    message ?? brief(error),
    error: error,
    stack: stack,
    where: where,
    data: data,
  );

  /// What the user sees: one or two short sentences.
  final String message;

  /// The caught error, if any.
  final Object? error;
  final StackTrace? stack;

  /// What the app was doing ("Install", "Scan Mods folder"...).
  final String? where;

  /// Extra facts: paths, ids, the PC's own report for a phone command...
  final Map<String, Object?> data;
  final DateTime at;

  /// Facts about the app and the machine, added to every report. Set once
  /// at startup by each app.
  static Map<String, Object?> environment = const {};

  /// Most stack frames kept in the JSON.
  static const maxFrames = 40;

  /// Whether there is more to tell than [message] (worth a "Copy detail"
  /// button). Plain messages such as "Give the mod a name." have none.
  bool get hasDetail => error != null || stack != null || data.isNotEmpty;

  /// A short, one-line form of [error] for the user.
  static String brief(Object error) {
    var text = error.toString().trim();
    for (final prefix in const ['Exception: ', 'Bad state: ']) {
      if (text.startsWith(prefix)) text = text.substring(prefix.length);
    }
    final line = text.split('\n').first.trim();
    if (line.isEmpty) return 'Something went wrong (${error.runtimeType}).';
    return line.length <= 200 ? line : '${line.substring(0, 199)}…';
  }

  Map<String, Object?> toJson() => {
    'message': message,
    if (where != null) 'where': where,
    'time': at.toUtc().toIso8601String(),
    if (error != null)
      'error': {'type': '${error.runtimeType}', 'text': '$error'},
    if (stack != null) 'stack': _frames(stack!),
    if (data.isNotEmpty) 'data': data,
    if (environment.isNotEmpty) 'environment': environment,
  };

  /// [toJson], indented. Values JSON cannot hold are written as text.
  String toPrettyJson() => JsonEncoder.withIndent(
    '  ',
    (Object? value) =>
        value is DateTime ? value.toUtc().toIso8601String() : value.toString(),
  ).convert(toJson());

  static List<String> _frames(StackTrace stack) {
    final lines = [
      for (final l in stack.toString().split('\n'))
        if (l.trim().isNotEmpty) l.trimRight(),
    ];
    if (lines.length <= maxFrames) return lines;
    return [
      ...lines.take(maxFrames),
      '… ${lines.length - maxFrames} more frames',
    ];
  }

  @override
  String toString() => message;
}
