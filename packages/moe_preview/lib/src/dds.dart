import 'dart:typed_data';

import 'bc.dart';
import 'image.dart';

/// Reads a `.dds` texture: BC1/BC2/BC3/BC7 and plain 32-bit RGBA/BGRA.
///
/// Takes the largest mip level no bigger than [maxSize] on either side. A
/// texture without small enough mips is shrunk while decoding (by a power
/// of two, each pixel the mean of the texels it covers); from 8× down only
/// some blocks are read, so a 4096² texture stays cheap. Returns null
/// for formats it does not read (BC4-BC6H: normal and light maps).
RgbaImage? decodeDds(Uint8List bytes, {int maxSize = 1024}) {
  if (bytes.length < 128 || String.fromCharCodes(bytes, 0, 4) != 'DDS ') {
    return null;
  }
  final d = ByteData.sublistView(bytes);
  int u32(int o) => d.getUint32(o, Endian.little);
  final height = u32(12), width = u32(16);
  final mips = u32(28) == 0 ? 1 : u32(28);
  final pfFlags = u32(80);
  final fourCc = String.fromCharCodes(bytes, 84, 88);
  var offset = 128;

  BlockDecoder? decoder;
  var blockBytes = 16;
  _Plain? plain;

  if (pfFlags & 4 != 0) {
    switch (fourCc) {
      case 'DXT1':
        decoder = decodeBc1;
        blockBytes = 8;
      case 'DXT2' || 'DXT3':
        decoder = decodeBc2;
      case 'DXT4' || 'DXT5':
        decoder = decodeBc3;
      case 'DX10':
        if (bytes.length < 148) return null;
        offset = 148;
        switch (u32(128)) {
          case 70 || 71 || 72: // BC1
            decoder = decodeBc1;
            blockBytes = 8;
          case 73 || 74 || 75: // BC2
            decoder = decodeBc2;
          case 76 || 77 || 78: // BC3
            decoder = decodeBc3;
          case 97 || 98 || 99: // BC7
            decoder = decodeBc7;
          case 27 || 28 || 29: // R8G8B8A8
            plain = const _Plain(0, 1, 2, 3);
          case 87 || 90 || 91: // B8G8R8A8
            plain = const _Plain(2, 1, 0, 3);
          case 88 || 92 || 93: // B8G8R8X8
            plain = const _Plain(2, 1, 0, -1);
          default:
            return null;
        }
      default:
        return null;
    }
  } else if (u32(88) == 32) {
    plain = _Plain.fromMasks(u32(92), u32(96), u32(100), u32(104));
    if (plain == null) return null;
  } else {
    return null;
  }

  var w = width, h = height;
  for (var level = 0; level < mips; level++) {
    final size = plain != null
        ? w * h * 4
        : ((w + 3) ~/ 4) * ((h + 3) ~/ 4) * blockBytes;
    final last = level == mips - 1;
    if ((w <= maxSize && h <= maxSize) || last) {
      if (offset + size > bytes.length) return null;
      var shrink = 1;
      while (w ~/ shrink > maxSize || h ~/ shrink > maxSize) {
        shrink *= 2;
      }
      if (plain != null) {
        final full = RgbaImage(w, h);
        plain.copy(bytes, offset, full.pixels);
        var img = full;
        for (var s = shrink; s > 1 && img.width > 1; s ~/= 2) {
          img = img.halved();
        }
        return img;
      }
      return _decodeBlocks(bytes, offset, w, h, blockBytes, decoder!, shrink);
    }
    offset += size;
    w = w > 1 ? w >> 1 : 1;
    h = h > 1 ? h >> 1 : 1;
  }
  return null;
}

RgbaImage _decodeBlocks(
  Uint8List bytes,
  int offset,
  int w,
  int h,
  int blockBytes,
  BlockDecoder decoder,
  int shrink,
) {
  final bw = (w + 3) ~/ 4, bh = (h + 3) ~/ 4;
  final block = Uint8List(64);
  final ow = (w ~/ shrink).clamp(1, w), oh = (h ~/ shrink).clamp(1, h);
  final img = RgbaImage(ow, oh);
  final out = img.pixels;

  if (shrink >= 4) {
    // One output pixel per [shrink]² texels: read one block in each
    // (shrink/4)² and use its mean.
    final step = shrink ~/ 4;
    for (var oy = 0; oy < oh; oy++) {
      final by = oy * step;
      if (by >= bh) break;
      for (var ox = 0; ox < ow; ox++) {
        final bx = ox * step;
        if (bx >= bw) break;
        decoder(bytes, offset + (by * bw + bx) * blockBytes, block);
        final o = (oy * ow + ox) * 4;
        for (var c = 0; c < 4; c++) {
          var sum = 0;
          for (var i = c; i < 64; i += 4) {
            sum += block[i];
          }
          out[o + c] = (sum + 8) >> 4;
        }
      }
    }
    return img;
  }

  // shrink 1 or 2: every block, each output pixel the mean of shrink².
  final per = 4 ~/ shrink;
  for (var by = 0; by < bh; by++) {
    for (var bx = 0; bx < bw; bx++) {
      decoder(bytes, offset + (by * bw + bx) * blockBytes, block);
      for (var py = 0; py < per; py++) {
        final oy = by * per + py;
        if (oy >= oh) break;
        for (var px = 0; px < per; px++) {
          final ox = bx * per + px;
          if (ox >= ow) break;
          final o = (oy * ow + ox) * 4;
          for (var c = 0; c < 4; c++) {
            var sum = 0;
            for (var dy = 0; dy < shrink; dy++) {
              for (var dx = 0; dx < shrink; dx++) {
                sum +=
                    block[((py * shrink + dy) * 4 + px * shrink + dx) * 4 + c];
              }
            }
            out[o + c] = shrink == 1 ? sum : (sum + 2) >> 2;
          }
        }
      }
    }
  }
  return img;
}

/// Byte positions of R, G, B, A in a 32-bit pixel; -1 for no alpha.
final class _Plain {
  const _Plain(this.r, this.g, this.b, this.a);

  final int r, g, b, a;

  static _Plain? fromMasks(int r, int g, int b, int a) {
    int? at(int mask) => switch (mask) {
      0xFF => 0,
      0xFF00 => 1,
      0xFF0000 => 2,
      0xFF000000 => 3,
      _ => null,
    };
    final (pr, pg, pb) = (at(r), at(g), at(b));
    if (pr == null || pg == null || pb == null) return null;
    return _Plain(pr, pg, pb, at(a) ?? -1);
  }

  void copy(Uint8List src, int o, Uint8List dst) {
    for (var i = 0; i < dst.length; i += 4, o += 4) {
      dst[i] = src[o + r];
      dst[i + 1] = src[o + g];
      dst[i + 2] = src[o + b];
      dst[i + 3] = a < 0 ? 255 : src[o + a];
    }
  }
}
