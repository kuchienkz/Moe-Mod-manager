import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_desktop/ui/install_dialog.dart';

void main() {
  testWidgets('the spinner goes away even under another dialog', (
    tester,
  ) async {
    late BuildContext host;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            host = c;
            return const Scaffold(body: Text('home'));
          },
        ),
      ),
    );

    final work = Completer<int>();
    final result = withProgress(host, 'Unpacking x.zip…', () => work.future);
    // The spinner never settles: pump past the dialog animations.
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Unpacking x.zip…'), findsOneWidget);

    // Another dialog opens above the spinner while the work runs.
    unawaited(
      showDialog<void>(
        context: host,
        builder: (_) => const AlertDialog(content: Text('above')),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    work.complete(7);
    expect(await result, 7);
    await tester.pumpAndSettle();
    expect(find.text('Unpacking x.zip…'), findsNothing);
    expect(find.text('above'), findsOneWidget);
  });
}
