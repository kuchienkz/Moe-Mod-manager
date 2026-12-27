# moe_preview

Builds mod previews from a mod's own files: one picture of the default look and one per hotkey look, showing only the part that look changes. DDS decoding (BC1/2/3/7), mesh reading from 3DMigoto buffers, a small software renderer and a PNG writer, all in Dart. Uses dart:io, so desktop only.

Try it: `dart run tool/build.dart <modDir> <outDir>`.
