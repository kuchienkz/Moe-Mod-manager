// Draws every icon and the logo into one picture, to look at:
//   flutter test tool/icon_sheet_test.dart
// writes build/icon_sheet.png.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';

void main() {
  test('icon sheet', () async {
    const columns = 10, cell = 104.0;
    final icons = MoeIcons.byName.values.toList();
    final rows = (icons.length / columns).ceil();
    const text = Color(0xFFF1F4FA), accent = Color(0xFFEC4899);
    final size = Size(columns * cell, rows * cell + 160);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawRect(Offset.zero & size, Paint()..color = MoeCat.ink);
    void at(double x, double y, double s, MoeIconData icon, double? t) {
      canvas
        ..save()
        ..translate(x, y);
      MoeIconPainter(
        icon,
        color: text,
        accent: accent,
        time: t == null ? null : AlwaysStoppedAnimation(t),
      ).paint(canvas, Size.square(s));
      canvas.restore();
    }

    for (final (i, icon) in icons.indexed) {
      final x = (i % columns) * cell, y = (i ~/ columns) * cell;
      at(x + 12, y + 16, 56, icon, null);
      at(x + 76, y + 16, 20, icon, null);
      at(x + 76, y + 48, 16, icon, null);
    }
    for (final (i, t) in const [0.0, 0.25, 0.35, 0.5, 0.7, 1.0].indexed) {
      final tile = Rect.fromLTWH(12 + i * 100, rows * cell + 10, 88, 88);
      canvas.drawRRect(
        RRect.fromRectAndRadius(tile, const Radius.circular(20)),
        Paint()..color = accent,
      );
      MoeCat.paint(
        canvas,
        MoeCat.faceBox(tile, simple: false),
        blush: accent,
        t: t,
      );
    }
    for (final (i, icon) in icons.where((i) => i.moves).indexed) {
      for (final (j, t) in const [0.0, 0.4, 0.6].indexed) {
        at(620 + i * 60, rows * cell + 6 + j * 48, 36, icon, t);
      }
    }
    final picture = await recorder.endRecording().toImage(
      size.width.round(),
      size.height.round(),
    );
    final png = await picture.toByteData(format: ui.ImageByteFormat.png);
    File('build/icon_sheet.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}
