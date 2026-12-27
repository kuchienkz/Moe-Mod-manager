import 'dart:io';

import 'package:moe_core/moe_core.dart';

/// A report for an error caught at [where], with a short message the user
/// can read ([briefError] unless [message] is given).
ErrorReport reportOf(
  Object error,
  StackTrace? stack, {
  required String where,
  String? message,
  Map<String, Object?>? data,
}) => ErrorReport.from(
  error,
  stack,
  message: message ?? briefError(error),
  where: where,
  data: data,
);

/// The short form of [error] for the user. File errors name the path and
/// the system's reason.
String briefError(Object error) => switch (error) {
  FileSystemException(:final message, :final path, :final osError) =>
    '${[message, ?path].join(': ')}'
        '${osError == null || osError.message.trim().isEmpty ? '' : ' (${osError.message.trim()})'}',
  _ => ErrorReport.brief(error),
};
