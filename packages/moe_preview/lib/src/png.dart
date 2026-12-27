import 'dart:io' show ZLibEncoder;
import 'dart:typed_data';

import 'image.dart';

/// Encodes [img] as an 8-bit RGBA PNG.
Uint8List encodePng(RgbaImage img) {
  final row = img.width * 4;
  final raw = Uint8List((row + 1) * img.height);
  for (var y = 0; y < img.height; y++) {
    // Filter 0 (none) per row.
    raw.setRange(y * (row + 1) + 1, (y + 1) * (row + 1), img.pixels, y * row);
  }
  final ihdr = ByteData(13)
    ..setUint32(0, img.width)
    ..setUint32(4, img.height)
    ..setUint8(8, 8) // bit depth
    ..setUint8(9, 6); // RGBA
  final out = BytesBuilder(copy: false)
    ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  _chunk(out, 'IHDR', ihdr.buffer.asUint8List());
  _chunk(out, 'IDAT', Uint8List.fromList(ZLibEncoder(level: 6).convert(raw)));
  _chunk(out, 'IEND', Uint8List(0));
  return out.takeBytes();
}

void _chunk(BytesBuilder out, String type, Uint8List data) {
  final head = ByteData(8)..setUint32(0, data.length);
  for (var i = 0; i < 4; i++) {
    head.setUint8(4 + i, type.codeUnitAt(i));
  }
  final typeAndData = Uint8List(4 + data.length)
    ..setRange(0, 4, head.buffer.asUint8List(4, 4))
    ..setRange(4, 4 + data.length, data);
  out
    ..add(head.buffer.asUint8List())
    ..add(data);
  final crc = ByteData(4)..setUint32(0, _crc32(typeAndData));
  out.add(crc.buffer.asUint8List());
}

final _crcTable = () {
  final t = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = c & 1 != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
    }
    t[n] = c;
  }
  return t;
}();

int _crc32(Uint8List data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >>> 8);
  }
  return c ^ 0xFFFFFFFF;
}
