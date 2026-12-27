import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_ui/moe_ui.dart';

void main() {
  late String? clipboard;

  setUp(() {
    clipboard = null;
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
  });

  Future<BuildContext> pumpApp(WidgetTester tester, {Widget? body}) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        scaffoldMessengerKey: appMessengerKey,
        home: Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return body ?? const SizedBox();
            },
          ),
        ),
      ),
    );
    return ctx;
  }

  testWidgets('an error with detail goes away by itself', (tester) async {
    final context = await pumpApp(tester);
    showError(
      ErrorReport.from(
        const FileSystemLikeError('locked'),
        StackTrace.current,
        message: 'Could not move Lycaon',
      ),
      context: context,
    );
    await tester.pumpAndSettle();
    expect(find.text('Copy detail'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.text('Could not move Lycaon'), findsNothing);
  });

  testWidgets('snack bar shows the message; Copy detail copies JSON', (
    tester,
  ) async {
    final context = await pumpApp(tester);
    final report = ErrorReport.from(
      const FileSystemLikeError('locked'),
      StackTrace.current,
      message: 'Could not rename Ellen',
      where: 'Turn mods on/off',
      data: {'mod': 'Ellen'},
    );
    showError(report, context: context);
    await tester.pumpAndSettle();
    expect(find.text('Could not rename Ellen'), findsOneWidget);

    await tester.tap(find.text('Copy detail'));
    await tester.pumpAndSettle();
    final json = jsonDecode(clipboard!) as Map<String, Object?>;
    expect(json['message'], 'Could not rename Ellen');
    expect(json['where'], 'Turn mods on/off');
    expect((json['data']! as Map)['mod'], 'Ellen');
    expect(json['stack'], isNotEmpty);
    expect(find.text('Error detail copied.'), findsOneWidget);
  });

  testWidgets('plain messages get no Copy detail button', (tester) async {
    await pumpApp(tester, body: ErrorNotice(ErrorReport('Give a name.')));
    expect(find.text('Give a name.'), findsOneWidget);
    expect(find.text('Copy detail'), findsNothing);
  });

  testWidgets('ErrorNotice copies its report', (tester) async {
    await pumpApp(
      tester,
      body: ErrorNotice(ErrorReport('Broken', error: StateError('x'))),
    );
    await tester.tap(find.text('Copy detail'));
    await tester.pump();
    expect(jsonDecode(clipboard!), containsPair('message', 'Broken'));
  });
}

class FileSystemLikeError implements Exception {
  const FileSystemLikeError(this.why);
  final String why;
  @override
  String toString() => 'FileSystemLikeError: $why';
}
