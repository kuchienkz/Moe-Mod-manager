import 'dart:convert';

import 'package:moe_library/moe_library.dart';
import 'package:test/test.dart';

void main() {
  test('kept duplicates: any order, saved, a third copy is a new group', () {
    expect(duplicatesKey(['b', 'a']), duplicatesKey(['a', 'b']));
    expect(duplicatesKey(['a', 'b', 'c']), isNot(duplicatesKey(['a', 'b'])));

    final data = const LibraryUserData()
        .withAllowed('x|y')
        .withKeptDuplicates(duplicatesKey(['b', 'a']));
    final read = LibraryUserData.fromJson(
      jsonDecode(jsonEncode(data.toJson())) as Map<String, Object?>,
    );
    expect(read.keptDuplicates, {
      duplicatesKey(['a', 'b']),
    });
    expect(read.allowedConflicts, {'x|y'});
    // Files from before this existed.
    expect(LibraryUserData.fromJson(const {'v': 1}).keptDuplicates, isEmpty);
  });
}
