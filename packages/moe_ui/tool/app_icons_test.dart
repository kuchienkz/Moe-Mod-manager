// Draws the app icons of both apps from the cat in `MoeCat`:
//   cd packages/moe_ui && flutter test tool/app_icons_test.dart
// Overwrites the files under apps/. Run it after changing the cat.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';

const _pink = MoeCat.pink;
const _desktop = '../../apps/desktop';
const _mobile = '../../apps/mobile';
const _res = '$_mobile/android/app/src/main/res';

Future<Uint8List> _png(int size, void Function(Canvas, Rect) paint) async {
  final recorder = ui.PictureRecorder();
  final box = Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble());
  paint(Canvas(recorder), box);
  final image = await recorder.endRecording().toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// A pink tile with the cat; corners by [round], a part of the width.
void _tile(Canvas canvas, Rect box, {double round = 0.22}) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(box, Radius.circular(box.width * round)),
    Paint()
      ..isAntiAlias = true
      ..color = _pink,
  );
  final simple = box.width < 40;
  MoeCat.paint(
    canvas,
    MoeCat.faceBox(box, simple: simple),
    blush: _pink,
    simple: simple,
  );
}

/// The cat in the middle [part] of the picture, where no mask cuts it.
Rect _middle(Rect box, double part) => Rect.fromCenter(
  center: box.center + Offset(-box.width * 0.014, box.width * 0.01),
  width: box.width * part,
  height: box.width * part,
);

/// A Windows icon file with a PNG for each size.
Uint8List _ico(Map<int, Uint8List> pngs) {
  final out = BytesBuilder();
  final head = ByteData(6 + 16 * pngs.length)
    ..setUint16(2, 1, Endian.little)
    ..setUint16(4, pngs.length, Endian.little);
  var at = head.lengthInBytes, entry = 6;
  for (final MapEntry(key: size, value: png) in pngs.entries) {
    head
      ..setUint8(entry, size == 256 ? 0 : size)
      ..setUint8(entry + 1, size == 256 ? 0 : size)
      ..setUint16(entry + 4, 1, Endian.little)
      ..setUint16(entry + 6, 32, Endian.little)
      ..setUint32(entry + 8, png.length, Endian.little)
      ..setUint32(entry + 12, at, Endian.little);
    at += png.length;
    entry += 16;
  }
  out.add(head.buffer.asUint8List());
  pngs.values.forEach(out.add);
  return out.toBytes();
}

void _write(String path, List<int> bytes) => File(path)
  ..createSync(recursive: true)
  ..writeAsBytesSync(bytes);

void main() {
  test('app icons', () async {
    final ico = _ico({
      for (final size in const [16, 20, 24, 32, 40, 48, 64, 256])
        size: await _png(size, _tile),
    });
    for (final app in const [_desktop, _mobile]) {
      _write('$app/windows/runner/resources/app_icon.ico', ico);
    }

    for (final (name, scale) in const [
      ('mdpi', 1.0),
      ('hdpi', 1.5),
      ('xhdpi', 2.0),
      ('xxhdpi', 3.0),
      ('xxxhdpi', 4.0),
    ]) {
      // Before Android 8, the icon is a picture; from there on, layers of
      // 108 dp that the phone cuts to its own shape.
      _write(
        '$_res/mipmap-$name/ic_launcher.png',
        await _png((48 * scale).round(), _tile),
      );
      final layer = (108 * scale).round();
      _write(
        '$_res/mipmap-$name/ic_launcher_foreground.png',
        await _png(
          layer,
          (c, box) => MoeCat.paint(c, _middle(box, 0.52), blush: _pink),
        ),
      );
      _write(
        '$_res/mipmap-$name/ic_launcher_monochrome.png',
        await _png(
          layer,
          (c, box) => MoeCat.paint(c, _middle(box, 0.52), cutOut: true),
        ),
      );
    }

    _write('$_mobile/web/favicon.png', await _png(32, _tile));
    for (final size in const [192, 512]) {
      _write('$_mobile/web/icons/Icon-$size.png', await _png(size, _tile));
      _write(
        '$_mobile/web/icons/Icon-maskable-$size.png',
        await _png(size, (c, box) {
          c.drawRect(box, Paint()..color = _pink);
          MoeCat.paint(c, _middle(box, 0.6), blush: _pink);
        }),
      );
    }
  });
}
