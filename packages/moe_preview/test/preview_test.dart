import 'dart:io';
import 'dart:typed_data';

import 'package:moe_preview/moe_preview.dart';
import 'package:moe_preview/src/bc.dart' show bc7TablesConsistent, decodeBc7;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// A DDS header for [w]×[h] with a DX10 format code.
Uint8List _dds(int w, int h, int dxgi, List<int> data, {int mips = 1}) {
  final b = ByteData(148);
  for (var i = 0; i < 4; i++) {
    b.setUint8(i, 'DDS '.codeUnitAt(i));
  }
  b
    ..setUint32(4, 124, Endian.little)
    ..setUint32(12, h, Endian.little)
    ..setUint32(16, w, Endian.little)
    ..setUint32(28, mips, Endian.little)
    ..setUint32(76, 32, Endian.little)
    ..setUint32(80, 4, Endian.little); // FOURCC
  for (var i = 0; i < 4; i++) {
    b.setUint8(84 + i, 'DX10'.codeUnitAt(i));
  }
  b
    ..setUint32(128, dxgi, Endian.little)
    ..setUint32(132, 3, Endian.little); // 2D
  return Uint8List.fromList([...b.buffer.asUint8List(), ...data]);
}

void main() {
  test('BC7 anchor tables agree with the partitions', () {
    expect(bc7TablesConsistent(), isTrue);
  });

  test('BC7: mode 6 zero block, invalid block', () {
    // Mode 6 (bit 6 set) with every field zero: black, alpha 0.
    final block = Uint8List(16)..[0] = 0x40;
    final out = Uint8List(64);
    decodeBc7(block, 0, out);
    expect(out.sublist(0, 4), [0, 0, 0, 0]);
    // Invalid block (no mode bit) is clear.
    decodeBc7(Uint8List(16), 0, out);
    expect(out.every((b) => b == 0), isTrue);
  });

  test('DDS: RGBA8, BC1, and shrinking big textures', () {
    final rgba = decodeDds(_dds(2, 1, 28, [1, 2, 3, 4, 5, 6, 7, 8]))!;
    expect(rgba.width, 2);
    expect(rgba.pixels, [1, 2, 3, 4, 5, 6, 7, 8]);

    // BC1 4x4, color0 = pure red (0xF800), color1 = black, all index 0.
    final bc1 = decodeDds(_dds(4, 4, 71, [0x00, 0xF8, 0, 0, 0, 0, 0, 0]))!;
    expect(bc1.pixels.sublist(0, 4), [255, 0, 0, 255]);
    expect(bc1.pixels.sublist(60, 64), [255, 0, 0, 255]);

    // 16x16 BC1 shrunk to 4x4 (each pixel a block mean).
    final blocks = [
      for (var i = 0; i < 16; i++) ...[0x00, 0xF8, 0, 0, 0, 0, 0, 0],
    ];
    final small = decodeDds(_dds(16, 16, 71, blocks), maxSize: 4)!;
    expect((small.width, small.height), (4, 4));
    expect(small.pixels.sublist(0, 4), [255, 0, 0, 255]);

    expect(decodeDds(Uint8List(10)), isNull);
    expect(decodeDds(_dds(4, 4, 83, List.filled(16, 0))), isNull); // BC5
  });

  test('PNG has signature and chunks', () {
    final png = encodePng(RgbaImage(3, 2));
    expect(png.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    expect(String.fromCharCodes(png, 12, 16), 'IHDR');
    expect(String.fromCharCodes(png, png.length - 8, png.length - 4), 'IEND');
  });

  group('buildPreviews', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('moe_preview'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('base and one look per key value, only the changed part', () {
      // Two quads side by side: body (always) and hat (key toggles it).
      final pos = ByteData(8 * 40);
      const verts = [
        [0.0, 0.0], [1.0, 0.0], [1.0, 2.0], [0.0, 2.0], // body
        [0.0, 2.1], [1.0, 2.1], [1.0, 2.6], [0.0, 2.6], // hat
      ];
      for (var i = 0; i < 8; i++) {
        pos
          ..setFloat32(i * 40, verts[i][0], Endian.little)
          ..setFloat32(i * 40 + 4, verts[i][1], Endian.little)
          ..setFloat32(i * 40 + 20, 1, Endian.little); // normal +Z
      }
      final uv = ByteData(8 * 12);
      for (var i = 0; i < 8; i++) {
        uv
          ..setFloat32(i * 12 + 4, i.isEven ? 0 : 1, Endian.little)
          ..setFloat32(i * 12 + 8, i < 4 ? 0 : 1, Endian.little);
      }
      final ib = ByteData(12 * 4);
      const idx = [0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7];
      for (var i = 0; i < 12; i++) {
        ib.setUint32(i * 4, idx[i], Endian.little);
      }
      void put(String name, List<int> bytes) =>
          File(p.join(tmp.path, 'mod', name))
            ..createSync(recursive: true)
            ..writeAsBytesSync(bytes);
      put('Position.buf', pos.buffer.asUint8List());
      put('Texcoord.buf', uv.buffer.asUint8List());
      put('Body.ib', ib.buffer.asUint8List());
      put('Diffuse.dds', _dds(1, 1, 28, [0, 200, 0, 255]));
      put(
        'mod.ini',
        '''
[Constants]
global persist \$hat = 1

[KeyHat]
key = h
type = cycle
\$hat = 1,0

[TextureOverrideBody]
hash = 12345678
match_first_index = 0
handling = skip
ib = ResourceBodyIB
ps-t0 = ResourceDiffuse
drawindexed = 6, 0, 0
if \$hat == 1
  drawindexed = 6, 6, 0
endif

[ResourceBodyIB]
type = Buffer
format = DXGI_FORMAT_R32_UINT
filename = Body.ib

[ResourcePosition]
type = Buffer
stride = 40
filename = Position.buf

[ResourceTexcoord]
type = Buffer
stride = 12
filename = Texcoord.buf

[ResourceDiffuse]
filename = Diffuse.dds
'''
            .codeUnits,
      );

      final out = p.join(tmp.path, 'out');
      final set = buildPreviews(
        modDir: p.join(tmp.path, 'mod'),
        iniFiles: [p.join(tmp.path, 'mod', 'mod.ini')],
        outDir: out,
        fingerprint: 'abc',
        size: 64,
      );
      expect(set.base, 'base.png');
      expect(set.looks, hasLength(2));
      // First the key's default look (hat on), then the one press.
      final base = set.looks.first;
      expect(base.isDefault, isTrue);
      expect(base.label, 'Hat: default');
      expect(base.index, 0);
      expect(set.looks.last.index, 1);
      expect(File(p.join(out, base.file!)).existsSync(), isTrue);
      final look = set.looks.last;
      expect(look.label, 'Hat: 0');
      expect(look.keyLabel, 'H');
      expect(look.kind, LookKind.off);
      expect(File(p.join(out, look.file!)).existsSync(), isTrue);

      final again = PreviewSet.load(out)!;
      expect(again.isCurrentFor('abc'), isTrue);
      expect(again.isCurrentFor('other'), isFalse);
      expect(again.looks.last.toJson(), look.toJson());
    });

    test('a mod without meshes gets no pictures, no failure', () {
      final ini = File(p.join(tmp.path, 'mod', 'a.ini'))
        ..createSync(recursive: true)
        ..writeAsStringSync('[TextureOverrideX]\nhash = 1\nthis = R\n');
      final set = buildPreviews(
        modDir: p.join(tmp.path, 'mod'),
        iniFiles: [ini.path],
        outDir: p.join(tmp.path, 'out'),
      );
      expect(set.base, isNull);
      expect(set.looks, isEmpty);
    });
  });

  test('render frames the full items and leaves the background clear', () {
    final mesh = MeshPiece(
      positions: Float32List.fromList([0, 0, 0, 1, 0, 0, 0, 1, 0]),
      normals: null,
      uvs: null,
      indices: Uint32List.fromList([0, 1, 2]),
    );
    final img = render([RenderItem(mesh, Look.full)], size: 32);
    expect(img.width, 32);
    expect(img.pixels[3], 0); // Top-left corner: clear.
    // Lower-left area is inside the triangle.
    expect(img.pixels[((28 * 32) + 4) * 4 + 3], greaterThan(0));
  });
}
