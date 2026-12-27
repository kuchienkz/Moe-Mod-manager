import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:moe_core/moe_core.dart';
import 'package:path/path.dart' as p;

import 'dds.dart';
import 'image.dart';

/// Triangles of one draw, ready to render.
final class MeshPiece {
  MeshPiece({
    required this.positions,
    required this.normals,
    required this.uvs,
    required this.indices,
    this.texture,
  });

  /// x, y, z per vertex.
  final Float32List positions;

  /// x, y, z per vertex, or null when the buffer has none.
  final Float32List? normals;

  /// u, v per vertex, or null.
  final Float32List? uvs;

  /// Three per triangle, into the vertex arrays.
  final Uint32List indices;

  /// Diffuse texture, or null for plain shading.
  final RgbaImage? texture;

  int get triangleCount => indices.length ~/ 3;
}

/// Turns [DrawCall]s of one ini into [MeshPiece]s, reading the mod's
/// `.ib`, `.buf` and `.dds` files next to the ini. Files are read once.
final class MeshLoader {
  MeshLoader(this.walker, this.iniDir, {this.textureSize = 1024});

  final VariantWalker walker;

  /// Folder of the ini: resource `filename`s are relative to it.
  final String iniDir;

  /// Largest texture side to decode (a smaller mip is taken).
  final int textureSize;

  final Map<String, Uint8List?> _files = {};
  final Map<String, RgbaImage?> _textures = {};
  final Map<String, (Float32List, Float32List?, int)?> _vertices = {};
  final Map<String, Float32List?> _uvs = {};

  /// The mesh [d] draws, or null when it cannot be read (no index buffer,
  /// a draw of the game's own mesh, missing files). An `original` draw
  /// with the mod's index buffer bound (older GIMI mods let the game draw)
  /// takes the whole buffer.
  MeshPiece? load(DrawCall d) {
    if (d.command != 'drawindexed' && d.command != 'original') return null;
    final ibName = d.binds['ib'];
    if (ibName == null) return null;
    final ibSection = walker.resource(ibName);
    if (ibSection == null) return null;
    final ibBytes = _file(ibSection);
    if (ibBytes == null) return null;

    final wide = !(ibSection.valueOf('format') ?? '').toUpperCase().contains(
      'R16',
    );
    final total = ibBytes.length ~/ (wide ? 4 : 2);
    final args = d.command == 'original' ? const <String>[] : d.args.split(',');
    var count = int.tryParse(args.firstOrNull ?? '') ?? total;
    final start = args.length > 1 ? int.tryParse(args[1]) ?? 0 : 0;
    final base = args.length > 2 ? int.tryParse(args[2]) ?? 0 : 0;
    if (start >= total) return null;
    count = math.min(count, total - start) ~/ 3 * 3;
    if (count == 0) return null;

    final posName = d.binds['vb0'] ?? _sibling(ibSection, 'position');
    if (posName == null) return null;
    final verts = _vertexData(posName);
    if (verts == null) return null;
    final (positions, normals, vertexCount) = verts;
    final uvName = _sibling(ibSection, 'texcoord');
    final uvs = uvName == null ? null : _uvData(uvName, vertexCount);

    final bd = ByteData.sublistView(ibBytes);
    final indices = Uint32List(count);
    for (var i = 0; i < count; i++) {
      final at = start + i;
      final v =
          (wide
              ? bd.getUint32(at * 4, Endian.little)
              : bd.getUint16(at * 2, Endian.little)) +
          base;
      if (v >= vertexCount) return null; // Wrong buffer guessed.
      indices[i] = v;
    }

    return MeshPiece(
      positions: positions,
      normals: normals,
      uvs: uvs,
      indices: indices,
      texture: _diffuse(d),
    );
  }

  /// The Buffer resource ending in [kind] (`position`, `texcoord`) that
  /// goes with index buffer [ib]: one whose file sits in the same folder
  /// first (merged mods keep a set per folder), then the one whose name
  /// shares the longest start: `ResourceAriaHairAIB` →
  /// `ResourceAriaHairPosition`.
  String? _sibling(IniSection ib, String kind) {
    String norm(String s) => s
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]'), '')
        .replaceFirst(RegExp('^resource'), '');
    String folder(IniSection s) => p
        .dirname((s.valueOf('filename') ?? '').replaceAll(r'\', '/'))
        .toLowerCase();
    final ibName = norm(ib.name);
    final ibFolder = folder(ib);
    String? best;
    var bestScore = -1;
    for (final s in walker.ini.sections) {
      if (!s.nameLower.startsWith('resource')) continue;
      final n = norm(s.name);
      final file = (s.valueOf('filename') ?? '').toLowerCase();
      if (!n.endsWith(kind) &&
          !RegExp('$kind[0-9]*\\.buf\$').hasMatch(file) &&
          !RegExp('$kind[0-9]*\$').hasMatch(n)) {
        continue;
      }
      var len = 0;
      while (len < n.length && len < ibName.length && n[len] == ibName[len]) {
        len++;
      }
      final score = (folder(s) == ibFolder ? 1000 : 0) + len;
      if (score > bestScore) {
        bestScore = score;
        best = s.name;
      }
    }
    return best;
  }

  Uint8List? _file(IniSection resource) {
    final name = resource.valueOf('filename');
    if (name == null) return null;
    final path = p.normalize(p.join(iniDir, name.replaceAll(r'\', '/')));
    return _files.putIfAbsent(path, () {
      final f = File(path);
      return f.existsSync() ? f.readAsBytesSync() : null;
    });
  }

  (Float32List, Float32List?, int)? _vertexData(String name) =>
      _vertices.putIfAbsent(name, () {
        final s = walker.resource(name);
        if (s == null) return null;
        final bytes = _file(s);
        if (bytes == null) return null;
        final stride = int.tryParse(s.valueOf('stride') ?? '') ?? 40;
        if (stride < 12) return null;
        final n = bytes.length ~/ stride;
        final bd = ByteData.sublistView(bytes);
        final pos = Float32List(n * 3);
        final hasNormals = stride >= 24;
        final nor = hasNormals ? Float32List(n * 3) : null;
        for (var i = 0; i < n; i++) {
          for (var c = 0; c < 3; c++) {
            pos[i * 3 + c] = bd.getFloat32(i * stride + c * 4, Endian.little);
            if (nor != null) {
              nor[i * 3 + c] = bd.getFloat32(
                i * stride + 12 + c * 4,
                Endian.little,
              );
            }
          }
        }
        return (pos, nor, n);
      });

  /// UVs from a texcoord buffer. GIMI keeps the first UV as two 32-bit
  /// floats after a 4-byte vertex colour, ZZMI as two 16-bit floats; other
  /// layouts exist. Each candidate is tried on a sample of vertices: real
  /// UVs are finite, mostly within -1..2, and spread out (tiny values from
  /// reading the wrong bytes are not).
  Float32List? _uvData(String name, int vertexCount) =>
      _uvs.putIfAbsent(name, () {
        final s = walker.resource(name);
        if (s == null) return null;
        final bytes = _file(s);
        if (bytes == null) return null;
        final stride = int.tryParse(s.valueOf('stride') ?? '') ?? 0;
        if (stride < 4) return null;
        final n = bytes.length ~/ stride;
        if (n < vertexCount) return null;
        final bd = ByteData.sublistView(bytes);

        double read(int at, bool half) => half
            ? _half(bd.getUint16(at, Endian.little))
            : bd.getFloat32(at, Endian.little);

        (int, bool)? best;
        var bestScore = -1;
        for (final (off, half) in const [
          (4, false),
          (4, true),
          (0, false),
          (0, true),
          (8, false),
          (8, true),
        ]) {
          if (off + (half ? 4 : 8) > stride) continue;
          final step = math.max(1, n ~/ 512);
          var score = 0;
          var u0 = double.infinity, u1 = -double.infinity;
          var v0 = double.infinity, v1 = -double.infinity;
          for (var i = 0; i < n; i += step) {
            final at = i * stride + off;
            final u = read(at, half), v = read(at + (half ? 2 : 4), half);
            if (!u.isFinite ||
                !v.isFinite ||
                u <= -1 ||
                u >= 2 ||
                v <= -1 ||
                v >= 2) {
              continue;
            }
            score++;
            u0 = math.min(u0, u);
            u1 = math.max(u1, u);
            v0 = math.min(v0, v);
            v1 = math.max(v1, v);
          }
          if (u1 - u0 < 0.1 || v1 - v0 < 0.1) continue;
          if (score > bestScore) {
            bestScore = score;
            best = (off, half);
          }
        }
        if (best == null) return null;
        final (off, half) = best;
        final uv = Float32List(n * 2);
        for (var i = 0; i < n; i++) {
          final at = i * stride + off;
          uv[i * 2] = read(at, half);
          uv[i * 2 + 1] = read(at + (half ? 2 : 4), half);
        }
        return uv;
      });

  /// The diffuse texture of a draw: a bound slot or resource named
  /// "diffuse"; else a Diffuse resource named after the index buffer (mods
  /// that swap the game's texture by its hash, `this = ResourceXDiffuse`,
  /// bind nothing in the draw); else `ps-t0` unless named as another map.
  RgbaImage? _diffuse(DrawCall d) {
    String? pick() {
      for (final MapEntry(:key, :value) in d.binds.entries) {
        if (key.contains('diffuse')) return value;
      }
      for (final v in d.binds.values) {
        if (v.toLowerCase().contains('diffuse')) return v;
      }
      if (d.binds['ib'] case final ib?) {
        String norm(String s) => s
            .toLowerCase()
            .replaceAll(RegExp('[^a-z0-9]'), '')
            .replaceFirst(RegExp('^resource'), '');
        final part = norm(ib).replaceFirst(RegExp(r'ib$'), '');
        String? best;
        for (final s in walker.ini.sections) {
          final n = norm(s.name);
          if (!s.nameLower.startsWith('resource') ||
              !n.contains('diffuse') ||
              !n.startsWith(part)) {
            continue;
          }
          // Shortest wins: `XDiffuse` over `XDiffuse2`.
          if (best == null || s.name.length < best.length) best = s.name;
        }
        if (best != null) return best;
      }
      final t0 = d.binds['ps-t0'];
      if (t0 != null &&
          !RegExp(
            'normal|light|material|shadow|mask|ramp',
            caseSensitive: false,
          ).hasMatch(t0)) {
        return t0;
      }
      return null;
    }

    final name = pick();
    if (name == null) return null;
    return _textures.putIfAbsent(name, () {
      final s = walker.resource(name);
      if (s == null) return null;
      final bytes = _file(s);
      if (bytes == null) return null;
      return decodeDds(bytes, maxSize: textureSize);
    });
  }
}

/// IEEE 754 half to double.
double _half(int h) {
  final sign = h & 0x8000 != 0 ? -1.0 : 1.0;
  final exp = h >> 10 & 0x1F;
  final frac = h & 0x3FF;
  if (exp == 0) return sign * frac * math.pow(2, -24);
  if (exp == 31) return frac == 0 ? sign * double.infinity : double.nan;
  return sign * (1 + frac / 1024) * math.pow(2, exp - 15);
}
