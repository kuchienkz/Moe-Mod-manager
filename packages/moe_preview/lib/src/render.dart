import 'dart:math' as math;
import 'dart:typed_data';

import 'image.dart';
import 'mesh.dart';

/// How the model is turned to face the viewer: a 3×3 rotation, rows are
/// the view's right, up and toward-viewer axes in model space.
final class View {
  const View(this.m);

  final List<double> m;

  /// [base] turned [degrees] around its up axis.
  static View yaw(View base, double degrees) {
    final r = degrees * math.pi / 180;
    final c = math.cos(r), s = math.sin(r);
    // Turn around the view's up axis.
    final m = base.m;
    return View([
      c * m[0] + s * m[6], c * m[1] + s * m[7], c * m[2] + s * m[8], //
      m[3], m[4], m[5],
      -s * m[0] + c * m[6], -s * m[1] + c * m[7], -s * m[2] + c * m[8],
    ]);
  }

  /// Front of a Y-up mesh facing +Z (GIMI, checked on real mods).
  static const front = View([1, 0, 0, 0, 1, 0, 0, 0, 1]);

  /// Front of a Z-up mesh facing -Y (ZZMI, checked on real mods).
  static const frontZUp = View([1, 0, 0, 0, 0, 1, 0, -1, 0]);

  /// [frontZUp] when the meshes are taller along Z than Y, else [front].
  static View auto(Iterable<MeshPiece> meshes) {
    var y0 = double.infinity, y1 = -double.infinity;
    var z0 = double.infinity, z1 = -double.infinity;
    for (final mesh in meshes) {
      final pos = mesh.positions;
      for (final i in mesh.indices) {
        final y = pos[i * 3 + 1], z = pos[i * 3 + 2];
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
        if (z < z0) z0 = z;
        if (z > z1) z1 = z;
      }
    }
    return z1 - z0 > (y1 - y0) * 1.2 ? frontZUp : front;
  }
}

/// How a piece is drawn.
enum Look {
  /// Textured (or clay when it has no texture).
  full,

  /// Pale grey, behind the focus: shows where the part sits.
  ghost,
}

final class RenderItem {
  const RenderItem(this.mesh, this.look);
  final MeshPiece mesh;
  final Look look;
}

/// Draws [items] into a [size]² picture with a clear background.
///
/// The camera frames the bounds of the [Look.full] items (all items if
/// none), with a margin, but never closer than [minFraction] of the whole
/// scene's height, so a tiny part keeps some of the body around it.
/// Ghost items are drawn first; full items go on top with their own depth
/// test, so a changed part is never hidden by the rest of the body.
RgbaImage render(
  List<RenderItem> items, {
  int size = 512,
  View view = View.front,
  double minFraction = 0.25,
}) {
  final ss = size * 2;
  final img = RgbaImage(ss, ss);
  if (items.isEmpty) return img.halved();
  final m = view.m;

  // View-space bounds.
  var fx0 = double.infinity, fx1 = -double.infinity;
  var fy0 = double.infinity, fy1 = -double.infinity;
  var ax0 = double.infinity, ax1 = -double.infinity;
  var ay0 = double.infinity, ay1 = -double.infinity;
  final hasFull = items.any((i) => i.look == Look.full);
  for (final it in items) {
    final pos = it.mesh.positions;
    final idx = it.mesh.indices;
    final focus = !hasFull || it.look == Look.full;
    for (var k = 0; k < idx.length; k++) {
      final v = idx[k] * 3;
      final x = m[0] * pos[v] + m[1] * pos[v + 1] + m[2] * pos[v + 2];
      final y = m[3] * pos[v] + m[4] * pos[v + 1] + m[5] * pos[v + 2];
      if (x < ax0) ax0 = x;
      if (x > ax1) ax1 = x;
      if (y < ay0) ay0 = y;
      if (y > ay1) ay1 = y;
      if (focus) {
        if (x < fx0) fx0 = x;
        if (x > fx1) fx1 = x;
        if (y < fy0) fy0 = y;
        if (y > fy1) fy1 = y;
      }
    }
  }
  if (!fx0.isFinite) return img.halved();
  final cx = (fx0 + fx1) / 2, cy = (fy0 + fy1) / 2;
  final span = math.max(
    math.max(fx1 - fx0, fy1 - fy0) * 1.15,
    (ay1 - ay0) * minFraction,
  );
  final scale = span <= 0 ? 1.0 : ss / span;

  final depth = Float32List(ss * ss);
  // Light from the front, up and left, in view space.
  const lx = -0.35, ly = 0.45, lz = 0.82;

  void pass(Look look) {
    depth.fillRange(0, depth.length, double.infinity);
    for (final it in items) {
      if (it.look != look) continue;
      _drawMesh(
        it.mesh,
        look,
        m,
        cx,
        cy,
        scale,
        ss,
        img.pixels,
        depth,
        lx,
        ly,
        lz,
      );
    }
  }

  pass(Look.ghost);
  pass(Look.full);
  return img.halved();
}

void _drawMesh(
  MeshPiece mesh,
  Look look,
  List<double> m,
  double cx,
  double cy,
  double scale,
  int ss,
  Uint8List out,
  Float32List depth,
  double lx,
  double ly,
  double lz,
) {
  final pos = mesh.positions;
  final nor = mesh.normals;
  final uvs = mesh.uvs;
  final tex = look == Look.full ? mesh.texture : null;
  final idx = mesh.indices;
  final half = ss / 2;

  final sx = Float64List(3), sy = Float64List(3), sz = Float64List(3);
  final nx = Float64List(3), ny = Float64List(3), nz = Float64List(3);
  final tu = Float64List(3), tv = Float64List(3);

  for (var t = 0; t < idx.length; t += 3) {
    for (var k = 0; k < 3; k++) {
      final vi = idx[t + k];
      final v = vi * 3;
      final x = pos[v], y = pos[v + 1], z = pos[v + 2];
      sx[k] = half + (m[0] * x + m[1] * y + m[2] * z - cx) * scale;
      sy[k] = half - (m[3] * x + m[4] * y + m[5] * z - cy) * scale;
      sz[k] = -(m[6] * x + m[7] * y + m[8] * z); // Smaller is nearer.
      if (nor != null) {
        final a = nor[v], b = nor[v + 1], c = nor[v + 2];
        nx[k] = m[0] * a + m[1] * b + m[2] * c;
        ny[k] = m[3] * a + m[4] * b + m[5] * c;
        nz[k] = m[6] * a + m[7] * b + m[8] * c;
      }
      if (uvs != null) {
        tu[k] = uvs[vi * 2];
        tv[k] = uvs[vi * 2 + 1];
      }
    }
    final area =
        (sx[1] - sx[0]) * (sy[2] - sy[0]) - (sx[2] - sx[0]) * (sy[1] - sy[0]);
    if (area.abs() < 1e-9) continue;

    if (nor == null) {
      // Face normal in view space (two-sided: winding varies).
      final ax = sx[1] - sx[0], ay = -(sy[1] - sy[0]), az = -(sz[1] - sz[0]);
      final bx = sx[2] - sx[0], by = -(sy[2] - sy[0]), bz = -(sz[2] - sz[0]);
      var fx = ay * bz - az * by,
          fy = az * bx - ax * bz,
          fz = ax * by - ay * bx;
      final l = math.sqrt(fx * fx + fy * fy + fz * fz);
      if (l > 0) {
        fx /= l;
        fy /= l;
        fz /= l;
      }
      for (var k = 0; k < 3; k++) {
        nx[k] = fx;
        ny[k] = fy;
        nz[k] = fz;
      }
    }

    final minX = math.max(0, [sx[0], sx[1], sx[2]].reduce(math.min).floor());
    final maxX = math.min(
      ss - 1,
      [sx[0], sx[1], sx[2]].reduce(math.max).ceil(),
    );
    final minY = math.max(0, [sy[0], sy[1], sy[2]].reduce(math.min).floor());
    final maxY = math.min(
      ss - 1,
      [sy[0], sy[1], sy[2]].reduce(math.max).ceil(),
    );
    if (minX > maxX || minY > maxY) continue;
    final inv = 1 / area;

    for (var py = minY; py <= maxY; py++) {
      final y = py + 0.5;
      for (var px = minX; px <= maxX; px++) {
        final x = px + 0.5;
        final w0 =
            ((sx[1] - x) * (sy[2] - y) - (sx[2] - x) * (sy[1] - y)) * inv;
        final w1 =
            ((sx[2] - x) * (sy[0] - y) - (sx[0] - x) * (sy[2] - y)) * inv;
        final w2 = 1 - w0 - w1;
        if (w0 < 0 || w1 < 0 || w2 < 0) continue;
        final z = w0 * sz[0] + w1 * sz[1] + w2 * sz[2];
        final di = py * ss + px;
        if (z >= depth[di]) continue;
        depth[di] = z;

        var nnx = w0 * nx[0] + w1 * nx[1] + w2 * nx[2];
        var nny = w0 * ny[0] + w1 * ny[1] + w2 * ny[2];
        var nnz = w0 * nz[0] + w1 * nz[1] + w2 * nz[2];
        final nl = math.sqrt(nnx * nnx + nny * nny + nnz * nnz);
        var d = 0.0;
        if (nl > 0) {
          nnx /= nl;
          nny /= nl;
          nnz /= nl;
          if (nnz < 0) {
            nnx = -nnx;
            nny = -nny;
            nnz = -nnz;
          }
          d = math.max(0, nnx * lx + nny * ly + nnz * lz);
        }

        int r, g, b;
        if (tex != null && uvs != null) {
          final u = w0 * tu[0] + w1 * tu[1] + w2 * tu[2];
          final v = w0 * tv[0] + w1 * tv[1] + w2 * tv[2];
          final c = _sample(tex, u, v);
          final shade = 0.72 + 0.28 * d;
          r = (c >> 16 & 255) * shade ~/ 1;
          g = (c >> 8 & 255) * shade ~/ 1;
          b = (c & 255) * shade ~/ 1;
        } else if (look == Look.ghost) {
          final s = (118 + 52 * d).round();
          r = s;
          g = s + 4;
          b = s + 12;
        } else {
          // Clay.
          final s = 0.55 + 0.45 * d;
          r = (232 * s).round();
          g = (196 * s).round();
          b = (178 * s).round();
        }
        final o = di * 4;
        out[o] = r;
        out[o + 1] = g;
        out[o + 2] = b;
        out[o + 3] = look == Look.ghost ? 110 : 255;
      }
    }
  }
}

/// Bilinear sample with wrap; returns 0xRRGGBB.
int _sample(RgbaImage t, double u, double v) {
  final w = t.width, h = t.height;
  var x = (u - u.floorToDouble()) * w - 0.5;
  var y = (v - v.floorToDouble()) * h - 0.5;
  if (x < 0) x += w;
  if (y < 0) y += h;
  final x0 = x.floor() % w, y0 = y.floor() % h;
  final x1 = (x0 + 1) % w, y1 = (y0 + 1) % h;
  final fx = x - x.floorToDouble(), fy = y - y.floorToDouble();
  final p = t.pixels;
  final a = (y0 * w + x0) * 4, b = (y0 * w + x1) * 4;
  final c = (y1 * w + x0) * 4, d = (y1 * w + x1) * 4;
  var out = 0;
  for (var ch = 0; ch < 3; ch++) {
    final top = p[a + ch] + (p[b + ch] - p[a + ch]) * fx;
    final bot = p[c + ch] + (p[d + ch] - p[c + ch]) * fx;
    out = out << 8 | (top + (bot - top) * fy).round().clamp(0, 255);
  }
  return out;
}
