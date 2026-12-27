import 'dart:typed_data';

/// Block-compressed texture decoders (BC1, BC2, BC3, BC7). Each decodes
/// the 4×4 block at [offset] of [src] into [block]: 64 bytes, RGBA, rows
/// top to bottom.
typedef BlockDecoder = void Function(
  Uint8List src,
  int offset,
  Uint8List block,
);

// ---- BC1-BC3 ---------------------------------------------------------------

final _palette = Uint8List(16);

void _colorBlock(
  Uint8List src,
  int o,
  Uint8List block, {
  required bool allowAlpha,
}) {
  final c0 = src[o] | src[o + 1] << 8;
  final c1 = src[o + 2] | src[o + 3] << 8;
  final p = _palette;
  void rgb(int i, int c) {
    final r = c >> 11 & 31, g = c >> 5 & 63, b = c & 31;
    p[i] = r << 3 | r >> 2;
    p[i + 1] = g << 2 | g >> 4;
    p[i + 2] = b << 3 | b >> 2;
    p[i + 3] = 255;
  }

  rgb(0, c0);
  rgb(4, c1);
  if (c0 > c1 || !allowAlpha) {
    for (var c = 0; c < 3; c++) {
      p[8 + c] = (2 * p[c] + p[4 + c] + 1) ~/ 3;
      p[12 + c] = (p[c] + 2 * p[4 + c] + 1) ~/ 3;
    }
    p[11] = p[15] = 255;
  } else {
    for (var c = 0; c < 3; c++) {
      p[8 + c] = (p[c] + p[4 + c]) >> 1;
    }
    p[11] = 255;
    p[12] = p[13] = p[14] = p[15] = 0;
  }
  final bits =
      src[o + 4] | src[o + 5] << 8 | src[o + 6] << 16 | src[o + 7] << 24;
  for (var i = 0; i < 16; i++) {
    final k = (bits >> (2 * i) & 3) * 4;
    block[i * 4] = p[k];
    block[i * 4 + 1] = p[k + 1];
    block[i * 4 + 2] = p[k + 2];
    block[i * 4 + 3] = p[k + 3];
  }
}

void decodeBc1(Uint8List s, int o, Uint8List block) =>
    _colorBlock(s, o, block, allowAlpha: true);

void decodeBc2(Uint8List s, int o, Uint8List block) {
  _colorBlock(s, o + 8, block, allowAlpha: false);
  for (var i = 0; i < 16; i++) {
    final a = s[o + (i >> 1)] >> ((i & 1) * 4) & 15;
    block[i * 4 + 3] = a * 17;
  }
}

void decodeBc3(Uint8List s, int o, Uint8List block) {
  _colorBlock(s, o + 8, block, allowAlpha: false);
  final a0 = s[o], a1 = s[o + 1];
  final a = List<int>.filled(8, 0)
    ..[0] = a0
    ..[1] = a1;
  if (a0 > a1) {
    for (var i = 1; i < 7; i++) {
      a[i + 1] = ((7 - i) * a0 + i * a1 + 3) ~/ 7;
    }
  } else {
    for (var i = 1; i < 5; i++) {
      a[i + 1] = ((5 - i) * a0 + i * a1 + 2) ~/ 5;
    }
    a[6] = 0;
    a[7] = 255;
  }
  var bits = 0;
  for (var i = 5; i >= 0; i--) {
    bits = bits << 8 | s[o + 2 + i];
  }
  for (var i = 0; i < 16; i++) {
    block[i * 4 + 3] = a[bits >> (3 * i) & 7];
  }
}

// ---- BC7 -------------------------------------------------------------------

// subsets, partition bits, rotation bits, index-select bits, color bits,
// alpha bits, endpoint p-bits, shared p-bits, index bits, index bits 2.
const _modes = [
  [3, 4, 0, 0, 4, 0, 1, 0, 3, 0],
  [2, 6, 0, 0, 6, 0, 0, 1, 3, 0],
  [3, 6, 0, 0, 5, 0, 0, 0, 2, 0],
  [2, 6, 0, 0, 7, 0, 1, 0, 2, 0],
  [1, 0, 2, 1, 5, 6, 0, 0, 2, 3],
  [1, 0, 2, 0, 7, 8, 0, 0, 2, 2],
  [1, 0, 0, 0, 7, 7, 1, 0, 4, 0],
  [2, 6, 0, 0, 5, 5, 1, 0, 2, 0],
];

final _w2 = Uint8List.fromList(const [0, 21, 43, 64]);
final _w3 = Uint8List.fromList(const [0, 9, 18, 27, 37, 46, 55, 64]);
final _w4 = Uint8List.fromList(const [
  0,
  4,
  9,
  13,
  17,
  21,
  26,
  30,
  34,
  38,
  43,
  47,
  51,
  55,
  60,
  64,
]);
Uint8List _weightsFor(int bits) => switch (bits) {
  2 => _w2,
  3 => _w3,
  _ => _w4,
};

// Scratch, reused per block (decoding is single-threaded per isolate).
final _ep = Int32List(24); // 6 endpoints x RGBA
final _pbit = Uint8List(6);
final _idx = Uint8List(16);
final _idx2 = Uint8List(16);
int _lo = 0, _hi = 0, _pos = 0;

int _read(int n) {
  if (n == 0) return 0;
  final mask = (1 << n) - 1;
  final p = _pos;
  _pos += n;
  if (p >= 64) return (_hi >>> (p - 64)) & mask;
  if (p + n <= 64) return (_lo >>> p) & mask;
  return ((_lo >>> p) | (_hi << (64 - p))) & mask;
}

void decodeBc7(Uint8List s, int o, Uint8List block) {
  var lo = 0, hi = 0;
  for (var i = 7; i >= 0; i--) {
    lo = lo << 8 | s[o + i];
    hi = hi << 8 | s[o + 8 + i];
  }
  _lo = lo;
  _hi = hi;
  _pos = 0;
  var mode = 0;
  while (mode < 8 && _read(1) == 0) {
    mode++;
  }
  if (mode == 8) {
    block.fillRange(0, 64, 0);
    return;
  }
  final m = _modes[mode];
  final ns = m[0], cb = m[4], ab = m[5], epb = m[6], spb = m[7];
  final ib = m[8], ib2 = m[9];
  final partition = _read(m[1]);
  final rotation = _read(m[2]);
  final indexSel = _read(m[3]);
  final ne = ns * 2;

  for (var c = 0; c < 3; c++) {
    for (var i = 0; i < ne; i++) {
      _ep[i * 4 + c] = _read(cb);
    }
  }
  for (var i = 0; i < ne; i++) {
    _ep[i * 4 + 3] = ab > 0 ? _read(ab) : 255;
  }
  final hasP = epb > 0 || spb > 0;
  if (epb > 0) {
    for (var i = 0; i < ne; i++) {
      _pbit[i] = _read(1);
    }
  } else if (spb > 0) {
    for (var i = 0; i < ns; i++) {
      _pbit[i * 2] = _pbit[i * 2 + 1] = _read(1);
    }
  }
  for (var i = 0; i < ne; i++) {
    for (var c = 0; c < 4; c++) {
      var bits = c < 3 ? cb : ab;
      if (bits == 0) continue; // Alpha stays 255.
      var v = _ep[i * 4 + c];
      if (hasP) {
        v = v << 1 | _pbit[i];
        bits++;
      }
      v <<= 8 - bits;
      _ep[i * 4 + c] = v | v >> bits;
    }
  }

  final a2 = ns == 2 ? _anchor2[partition] : -1;
  final a3a = ns == 3 ? _anchor3a[partition] : -1;
  final a3b = ns == 3 ? _anchor3b[partition] : -1;
  for (var i = 0; i < 16; i++) {
    final anchor = i == 0 || i == a2 || i == a3a || i == a3b;
    _idx[i] = _read(anchor ? ib - 1 : ib);
  }
  if (ib2 > 0) {
    for (var i = 0; i < 16; i++) {
      _idx2[i] = _read(i == 0 ? ib2 - 1 : ib2);
    }
  }

  final wc = _weightsFor(ib2 > 0 && indexSel == 1 ? ib2 : ib);
  final wa = _weightsFor(ib2 > 0 && indexSel == 0 ? ib2 : ib);
  final mask2 = ns == 2 ? _p2[partition] : 0;
  final p3 = partition * 16;
  for (var i = 0; i < 16; i++) {
    final sub = switch (ns) {
      1 => 0,
      2 => mask2 >> i & 1,
      _ => _p3[p3 + i],
    };
    final e0 = sub * 8, e1 = e0 + 4;
    final int cw, aw;
    if (ib2 == 0) {
      cw = aw = wc[_idx[i]];
    } else if (indexSel == 0) {
      cw = wc[_idx[i]];
      aw = wa[_idx2[i]];
    } else {
      cw = wc[_idx2[i]];
      aw = wa[_idx[i]];
    }
    var r = ((64 - cw) * _ep[e0] + cw * _ep[e1] + 32) >> 6;
    var g = ((64 - cw) * _ep[e0 + 1] + cw * _ep[e1 + 1] + 32) >> 6;
    var b = ((64 - cw) * _ep[e0 + 2] + cw * _ep[e1 + 2] + 32) >> 6;
    var a = ((64 - aw) * _ep[e0 + 3] + aw * _ep[e1 + 3] + 32) >> 6;
    switch (rotation) {
      case 1:
        (r, a) = (a, r);
      case 2:
        (g, a) = (a, g);
      case 3:
        (b, a) = (a, b);
    }
    final o4 = i * 4;
    block[o4] = r;
    block[o4 + 1] = g;
    block[o4 + 2] = b;
    block[o4 + 3] = a;
  }
}

/// Two-subset partitions: bit i is the subset of pixel i.
const _p2 = [
  0xCCCC, 0x8888, 0xEEEE, 0xECC8, 0xC880, 0xFEEC, 0xFEC8, 0xEC80, //
  0xC800, 0xFFEC, 0xFE80, 0xE800, 0xFFE8, 0xFF00, 0xFFF0, 0xF000,
  0xF710, 0x008E, 0x7100, 0x08CE, 0x008C, 0x7310, 0x3100, 0x8CCE,
  0x088C, 0x3110, 0x6666, 0x366C, 0x17E8, 0x0FF0, 0x718E, 0x399C,
  0xAAAA, 0xF0F0, 0x5A5A, 0x33CC, 0x3C3C, 0x55AA, 0x9696, 0xA55A,
  0x73CE, 0x13C8, 0x324C, 0x3BDC, 0x6996, 0xC33C, 0x9966, 0x0660,
  0x0272, 0x04E4, 0x4E40, 0x2720, 0xC936, 0x936C, 0x39C6, 0x639C,
  0x9336, 0x9CC6, 0x817E, 0xE718, 0xCCF0, 0x0FCC, 0x7744, 0xEE22,
];

/// Three-subset partitions, 16 entries each.
final _p3 = Uint8List.fromList(const [
  0, 0, 1, 1, 0, 0, 1, 1, 0, 2, 2, 1, 2, 2, 2, 2, //
  0, 0, 0, 1, 0, 0, 1, 1, 2, 2, 1, 1, 2, 2, 2, 1,
  0, 0, 0, 0, 2, 0, 0, 1, 2, 2, 1, 1, 2, 2, 1, 1,
  0, 2, 2, 2, 0, 0, 2, 2, 0, 0, 1, 1, 0, 1, 1, 1,
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 2, 2, 1, 1, 2, 2,
  0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 2, 2, 0, 0, 2, 2,
  0, 0, 2, 2, 0, 0, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1,
  0, 0, 1, 1, 0, 0, 1, 1, 2, 2, 1, 1, 2, 2, 1, 1,
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
  0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2,
  0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2,
  0, 0, 1, 2, 0, 0, 1, 2, 0, 0, 1, 2, 0, 0, 1, 2,
  0, 1, 1, 2, 0, 1, 1, 2, 0, 1, 1, 2, 0, 1, 1, 2,
  0, 1, 2, 2, 0, 1, 2, 2, 0, 1, 2, 2, 0, 1, 2, 2,
  0, 0, 1, 1, 0, 1, 1, 2, 1, 1, 2, 2, 1, 2, 2, 2,
  0, 0, 1, 1, 2, 0, 0, 1, 2, 2, 0, 0, 2, 2, 2, 0,
  0, 0, 0, 1, 0, 0, 1, 1, 0, 1, 1, 2, 1, 1, 2, 2,
  0, 1, 1, 1, 0, 0, 1, 1, 2, 0, 0, 1, 2, 2, 0, 0,
  0, 0, 0, 0, 1, 1, 2, 2, 1, 1, 2, 2, 1, 1, 2, 2,
  0, 0, 2, 2, 0, 0, 2, 2, 0, 0, 2, 2, 1, 1, 1, 1,
  0, 1, 1, 1, 0, 1, 1, 1, 0, 2, 2, 2, 0, 2, 2, 2,
  0, 0, 0, 1, 0, 0, 0, 1, 2, 2, 2, 1, 2, 2, 2, 1,
  0, 0, 0, 0, 0, 0, 1, 1, 0, 1, 2, 2, 0, 1, 2, 2,
  0, 0, 0, 0, 1, 1, 0, 0, 2, 2, 1, 0, 2, 2, 1, 0,
  0, 1, 2, 2, 0, 1, 2, 2, 0, 0, 1, 1, 0, 0, 0, 0,
  0, 0, 1, 2, 0, 0, 1, 2, 1, 1, 2, 2, 2, 2, 2, 2,
  0, 1, 1, 0, 1, 2, 2, 1, 1, 2, 2, 1, 0, 1, 1, 0,
  0, 0, 0, 0, 0, 1, 1, 0, 1, 2, 2, 1, 1, 2, 2, 1,
  0, 0, 2, 2, 1, 1, 0, 2, 1, 1, 0, 2, 0, 0, 2, 2,
  0, 1, 1, 0, 0, 1, 1, 0, 2, 0, 0, 2, 2, 2, 2, 2,
  0, 0, 1, 1, 0, 1, 2, 2, 0, 1, 2, 2, 0, 0, 1, 1,
  0, 0, 0, 0, 2, 0, 0, 0, 2, 2, 1, 1, 2, 2, 2, 1,
  0, 0, 0, 0, 0, 0, 0, 2, 1, 1, 2, 2, 1, 2, 2, 2,
  0, 2, 2, 2, 0, 0, 2, 2, 0, 0, 1, 2, 0, 0, 1, 1,
  0, 0, 1, 1, 0, 0, 1, 2, 0, 0, 2, 2, 0, 2, 2, 2,
  0, 1, 2, 0, 0, 1, 2, 0, 0, 1, 2, 0, 0, 1, 2, 0,
  0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 0, 0, 0, 0,
  0, 1, 2, 0, 1, 2, 0, 1, 2, 0, 1, 2, 0, 1, 2, 0,
  0, 1, 2, 0, 2, 0, 1, 2, 1, 2, 0, 1, 0, 1, 2, 0,
  0, 0, 1, 1, 2, 2, 0, 0, 1, 1, 2, 2, 0, 0, 1, 1,
  0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 0, 0, 0, 0, 1, 1,
  0, 1, 0, 1, 0, 1, 0, 1, 2, 2, 2, 2, 2, 2, 2, 2,
  0, 0, 0, 0, 0, 0, 0, 0, 2, 1, 2, 1, 2, 1, 2, 1,
  0, 0, 2, 2, 1, 1, 2, 2, 0, 0, 2, 2, 1, 1, 2, 2,
  0, 0, 2, 2, 0, 0, 1, 1, 0, 0, 2, 2, 0, 0, 1, 1,
  0, 2, 2, 0, 1, 2, 2, 1, 0, 2, 2, 0, 1, 2, 2, 1,
  0, 1, 0, 1, 2, 2, 2, 2, 2, 2, 2, 2, 0, 1, 0, 1,
  0, 0, 0, 0, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1,
  0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 2, 2, 2, 2,
  0, 2, 2, 2, 0, 1, 1, 1, 0, 2, 2, 2, 0, 1, 1, 1,
  0, 0, 0, 2, 1, 1, 1, 2, 0, 0, 0, 2, 1, 1, 1, 2,
  0, 0, 0, 0, 2, 1, 1, 2, 2, 1, 1, 2, 2, 1, 1, 2,
  0, 2, 2, 2, 0, 1, 1, 1, 0, 1, 1, 1, 0, 2, 2, 2,
  0, 0, 0, 2, 1, 1, 1, 2, 1, 1, 1, 2, 0, 0, 0, 2,
  0, 1, 1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 2, 2, 2, 2,
  0, 0, 0, 0, 0, 0, 0, 0, 2, 1, 1, 2, 2, 1, 1, 2,
  0, 1, 1, 0, 0, 1, 1, 0, 2, 2, 2, 2, 2, 2, 2, 2,
  0, 0, 2, 2, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 2, 2,
  0, 0, 2, 2, 1, 1, 2, 2, 1, 1, 2, 2, 0, 0, 2, 2,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 1, 1, 2,
  0, 0, 0, 2, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0, 1,
  0, 2, 2, 2, 1, 2, 2, 2, 0, 2, 2, 2, 1, 2, 2, 2,
  0, 1, 0, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2,
  0, 1, 1, 1, 2, 0, 1, 1, 2, 2, 0, 1, 2, 2, 2, 0,
]);

const _anchor2 = [
  15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, //
  15, 2, 8, 2, 2, 8, 8, 15, 2, 8, 2, 2, 8, 8, 2, 2,
  15, 15, 6, 8, 2, 8, 15, 15, 2, 8, 2, 2, 2, 15, 15, 6,
  6, 2, 6, 8, 15, 15, 2, 2, 15, 15, 15, 15, 15, 2, 2, 15,
];

const _anchor3a = [
  3, 3, 15, 15, 8, 3, 15, 15, 8, 8, 6, 6, 6, 5, 3, 3, //
  3, 3, 8, 15, 3, 3, 6, 10, 5, 8, 8, 6, 8, 5, 15, 15,
  8, 15, 3, 5, 6, 10, 8, 15, 15, 3, 15, 5, 15, 15, 15, 15,
  3, 15, 5, 5, 5, 8, 5, 10, 5, 10, 8, 13, 15, 12, 3, 3,
];

const _anchor3b = [
  15, 8, 8, 3, 15, 15, 3, 8, 15, 15, 15, 15, 15, 15, 15, 8, //
  15, 8, 15, 3, 15, 8, 15, 8, 3, 15, 6, 10, 15, 15, 10, 8,
  15, 3, 15, 10, 10, 8, 9, 10, 6, 15, 8, 15, 3, 6, 6, 8,
  15, 3, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 3, 15, 15, 8,
];

/// For tests: each anchor must sit in the subset it anchors.
bool bc7TablesConsistent() {
  for (var p = 0; p < 64; p++) {
    if (_p2[p] & 1 != 0) return false;
    if (_p2[p] >> _anchor2[p] & 1 != 1) return false;
    if (_p3[p * 16] != 0) return false;
    if (_p3[p * 16 + _anchor3a[p]] != 1) return false;
    if (_p3[p * 16 + _anchor3b[p]] != 2) return false;
  }
  return true;
}
