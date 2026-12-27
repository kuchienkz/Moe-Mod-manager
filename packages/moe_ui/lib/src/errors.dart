import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'icons/moe_icon.dart';
import 'icons/moe_icons.dart';

import 'package:moe_core/moe_core.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'named_text.dart';

/// The app's [ScaffoldMessenger]. Give it to `MaterialApp`, so errors
/// from anywhere (also outside any widget) can be shown.
final appMessengerKey = GlobalKey<ScaffoldMessengerState>();

// `Platform` throws in a browser (the web remote).
Map<String, String> _platform() => kIsWeb
    ? {
        'os': 'web (${defaultTargetPlatform.name})',
        'locale': PlatformDispatcher.instance.locale.toLanguageTag(),
      }
    : {
        'os': Platform.operatingSystem,
        'osVersion': Platform.operatingSystemVersion,
        'dart': Platform.version.split(' ').first,
        'locale': Platform.localeName,
      };

/// Fills [ErrorReport.environment] and catches errors nobody else caught
/// (Flutter framework errors, uncaught async errors), showing each with
/// [showError]. Call once in `main`, before `runApp`.
Future<void> initErrorReporting({required String app}) async {
  WidgetsFlutterBinding.ensureInitialized();
  var version = '?';
  try {
    final info = await PackageInfo.fromPlatform();
    version = '${info.version}+${info.buildNumber}';
  } catch (_) {
    // No plugin (tests): keep '?'.
  }
  ErrorReport.environment = {
    'app': app,
    'version': version,
    'build': kReleaseMode
        ? 'release'
        : kProfileMode
        ? 'profile'
        : 'debug',
    ..._platform(),
  };

  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    previous?.call(details); // Still printed to the console.
    showError(
      ErrorReport.from(
        details.exception,
        details.stack,
        message:
            'Something went wrong: ${ErrorReport.brief(details.exception)}',
        where: details.context?.toDescription() ?? details.library,
      ),
    );
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Uncaught: $error\n$stack');
    showError(
      ErrorReport.from(
        error,
        stack,
        message: 'Something went wrong: ${ErrorReport.brief(error)}',
        where: 'Uncaught error',
      ),
    );
    return true;
  };
}

String? _lastShown;
DateTime _lastShownAt = DateTime(0);

/// Shows [report] as a short snack bar with a "Copy detail" button (when
/// it has detail), in
/// [context]'s messenger if it has one, else in [appMessengerKey]'s. The
/// same message twice within 3 seconds shows once (a broken widget can
/// fail on every frame).
void showError(ErrorReport report, {BuildContext? context}) {
  final now = DateTime.now();
  if (report.message == _lastShown &&
      now.difference(_lastShownAt) < const Duration(seconds: 3)) {
    return;
  }
  _lastShown = report.message;
  _lastShownAt = now;

  void show() {
    final messenger =
        (context != null && context.mounted
            ? ScaffoldMessenger.maybeOf(context)
            : null) ??
        appMessengerKey.currentState;
    if (messenger == null) {
      debugPrint('Error (no UI to show it): ${report.toPrettyJson()}');
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 8),
          persist: false,
          showCloseIcon: true,
          content: NamedText(
            report.message,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
          ),
          action: report.hasDetail
              ? SnackBarAction(
                  label: 'Copy detail',
                  onPressed: () =>
                      copyErrorDetail(report, messenger: messenger),
                )
              : null,
        ),
      );
  }

  // A snack bar cannot be added while widgets build: wait for the frame.
  if (SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks) {
    SchedulerBinding.instance.addPostFrameCallback((_) => show());
  } else {
    show();
  }
}

/// Puts [report] as JSON on the clipboard and says so.
Future<void> copyErrorDetail(
  ErrorReport report, {
  ScaffoldMessengerState? messenger,
}) async {
  await Clipboard.setData(ClipboardData(text: report.toPrettyJson()));
  (messenger ?? appMessengerKey.currentState)?.showSnackBar(
    const SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: Duration(seconds: 2),
      content: Text('Error detail copied.'),
    ),
  );
}

/// An error shown in place (in a page or dialog): its message, and a
/// "Copy detail" button when it has detail.
class ErrorNotice extends StatelessWidget {
  const ErrorNotice(this.report, {super.key, this.style, this.center = false});

  final ErrorReport report;
  final TextStyle? style;

  /// Centre the text and the button (empty pages).
  final bool center;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      alignment: center ? WrapAlignment.center : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Text(
          report.message,
          textAlign: center ? TextAlign.center : TextAlign.start,
          style: style ?? TextStyle(color: theme.colorScheme.error),
        ),
        if (report.hasDetail)
          TextButton.icon(
            onPressed: () => copyErrorDetail(
              report,
              messenger: ScaffoldMessenger.maybeOf(context),
            ),
            icon: const MoeIcon(MoeIcons.copy, size: 16),
            label: const Text('Copy detail'),
          ),
      ],
    );
  }
}
