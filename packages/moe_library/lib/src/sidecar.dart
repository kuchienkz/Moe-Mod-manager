import 'dart:convert';
import 'dart:io';

import 'package:moe_core/moe_core.dart';
import 'package:path/path.dart' as p;

import 'mod_scanner.dart' show sidecarFileName;

/// Sets (or, with null, clears) the `source` entry of the `.mmm.json`
/// sidecar in [modFolder], keeping everything else. Creates the sidecar if
/// there is none; the scanner adds the id later.
Future<void> writeSourceLink(String modFolder, SourceLink? link) =>
    updateSidecar(modFolder, 'source', link?.toJson());

/// Sets (or, with null, removes) one entry of the `.mmm.json` sidecar in
/// [modFolder], keeping everything else.
Future<void> updateSidecar(String modFolder, String key, Object? value) async {
  final file = File(p.join(modFolder, sidecarFileName));
  var data = <String, Object?>{};
  if (await file.exists()) {
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map<String, Object?>) data = decoded;
    } on FormatException {
      // Rewritten below; the scanner gives it a new id.
    }
  }
  if (value == null) {
    if (!data.containsKey(key)) return;
    data.remove(key);
  } else {
    data[key] = value;
  }
  data.putIfAbsent('v', () => 1);
  await file.writeAsString(
    const JsonEncoder.withIndent('  ').convert(data),
    flush: true,
  );
}

/// Sidecar key marking a preview image the app made (a built whole-body
/// picture saved as `preview.png`).
const generatedPreviewKey = 'generatedPreview';

/// The mark for [image]: its name, size and time. A file the user puts in
/// its place differs in at least one, so the app never replaces it.
Map<String, Object?> generatedPreviewMark(File image) {
  final stat = image.statSync();
  return {
    'file': p.basename(image.path),
    'size': stat.size,
    'modified': stat.modified.millisecondsSinceEpoch,
  };
}

/// Whether [image] is still the one [mark] describes.
bool isGeneratedPreview(Object? mark, File image) {
  if (mark is! Map) return false;
  try {
    final now = generatedPreviewMark(image);
    return mark['file'] == now['file'] &&
        mark['size'] == now['size'] &&
        mark['modified'] == now['modified'];
  } on FileSystemException {
    return false;
  }
}
