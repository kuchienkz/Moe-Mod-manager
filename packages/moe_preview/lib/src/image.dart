import 'dart:typed_data';

/// An 8-bit RGBA picture, rows top to bottom.
final class RgbaImage {
  RgbaImage(this.width, this.height) : pixels = Uint8List(width * height * 4);

  RgbaImage.from(this.width, this.height, this.pixels)
    : assert(pixels.length == width * height * 4);

  final int width;
  final int height;
  final Uint8List pixels;

  /// Half size, each pixel the mean of four (for anti-aliasing).
  RgbaImage halved() {
    final w = width ~/ 2, h = height ~/ 2;
    final out = RgbaImage(w, h);
    final src = pixels, dst = out.pixels;
    final row = width * 4;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final a = (y * 2) * row + x * 8;
        final b = a + row;
        final o = (y * w + x) * 4;
        for (var c = 0; c < 4; c++) {
          dst[o + c] =
              (src[a + c] + src[a + 4 + c] + src[b + c] + src[b + 4 + c] + 2) >>
              2;
        }
      }
    }
    return out;
  }
}
