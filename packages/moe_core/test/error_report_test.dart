import 'dart:convert';

import 'package:moe_core/moe_core.dart';
import 'package:test/test.dart';

void main() {
  tearDown(() => ErrorReport.environment = const {});

  test('brief is one short line without the Exception prefix', () {
    expect(ErrorReport.brief(Exception('Disk full\nmore')), 'Disk full');
    expect(ErrorReport.brief(StateError('Gone')), 'Gone');
    expect(ErrorReport.brief('x' * 300).length, 200);
    expect(ErrorReport.brief(''), startsWith('Something went wrong'));
  });

  test('JSON holds message, error, stack, data and environment', () {
    ErrorReport.environment = {'app': 'test'};
    StackTrace? stack;
    Object? error;
    try {
      throw const FormatException('bad ini');
    } catch (e, s) {
      error = e;
      stack = s;
    }
    final report = ErrorReport.from(
      error,
      stack,
      where: 'Scan',
      data: {'path': r'C:\Mods', 'at': DateTime.utc(2026, 12, 13)},
    );
    expect(report.message, 'FormatException: bad ini');
    final json = jsonDecode(report.toPrettyJson()) as Map<String, Object?>;
    expect(json['where'], 'Scan');
    expect((json['error']! as Map)['type'], 'FormatException');
    expect(json['stack'], isA<List<Object?>>());
    expect((json['data']! as Map)['at'], '2026-12-13T00:00:00.000Z');
    expect(json['environment'], {'app': 'test'});
  });

  test('long stacks are cut', () {
    final stack = StackTrace.fromString(
      List.generate(100, (i) => '#$i frame').join('\n'),
    );
    final frames = ErrorReport('x', stack: stack).toJson()['stack']! as List;
    expect(frames, hasLength(ErrorReport.maxFrames + 1));
    expect(frames.last, contains('60 more'));
  });
}
