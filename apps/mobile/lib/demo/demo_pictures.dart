import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';

/// Made-up pictures for the demo, drawn in the app: a soft gradient in a
/// color picked by a number (the seed), a few light circles and the app's
/// cat. Nothing from a game or a mod site.
abstract final class DemoPicture {
  /// The address a demo mod page uses for picture [seed].
  static Uri uri(int seed) => Uri(scheme: 'demo', path: 'picture/$seed');

  /// The seed in a [uri], or null for any other address.
  static int? seedOf(Uri url) {
    if (url.scheme != 'demo') return null;
    final parts = url.path.split('/');
    if (parts.length != 2 || parts[0] != 'picture') return null;
    return int.tryParse(parts[1]);
  }

  static void paint(Canvas canvas, Size size, int seed) {
    final rect = Offset.zero & size;
    // The circles reach past the edge; without this they cover what is
    // next to the picture.
    canvas
      ..save()
      ..clipRect(rect);
    final hue = (seed * 47) % 360.0;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, [
          HSLColor.fromAHSL(1, hue, 0.62, 0.80).toColor(),
          HSLColor.fromAHSL(1, (hue + 38) % 360, 0.55, 0.58).toColor(),
        ]),
    );
    final random = math.Random(seed);
    final dot = Paint()..color = const Color(0x33FFFFFF);
    final side = size.shortestSide;
    for (var i = 0; i < 7; i++) {
      canvas.drawCircle(
        Offset(
          random.nextDouble() * size.width,
          random.nextDouble() * size.height,
        ),
        side * (0.06 + random.nextDouble() * 0.16),
        dot,
      );
    }
    final cat = side * 0.56;
    MoeCat.paint(
      canvas,
      Rect.fromCenter(
        center: Offset(size.width / 2, size.height * 0.56),
        width: cat,
        height: cat,
      ),
      blush: MoeCat.pink,
    );
    canvas.restore();
  }

  /// Picture [seed] as a PNG file's bytes.
  static Future<Uint8List> png(
    int seed, {
    int width = 480,
    int height = 600,
  }) async {
    final recorder = ui.PictureRecorder();
    paint(
      Canvas(recorder),
      Size(width.toDouble(), height.toDouble()),
      seed,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
      picture.dispose();
    }
  }
}

/// A demo picture as a widget, for addresses from [DemoPicture.uri].
class DemoPictureView extends StatelessWidget {
  const DemoPictureView(this.seed, {super.key});

  final int seed;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _DemoPainter(seed), child: const SizedBox.expand());
}

class _DemoPainter extends CustomPainter {
  _DemoPainter(this.seed);

  final int seed;

  @override
  void paint(Canvas canvas, Size size) => DemoPicture.paint(canvas, size, seed);

  @override
  bool shouldRepaint(_DemoPainter old) => old.seed != seed;
}

/// A picture from a mod source: drawn here for a demo address, else
/// loaded from [url] as given (already passed through the PC if needed).
Widget sourcePicture(
  Uri original,
  String url, {
  BoxFit fit = BoxFit.cover,
  int? cacheWidth,
  required ImageErrorWidgetBuilder errorBuilder,
}) {
  if (DemoPicture.seedOf(original) case final seed?) {
    return DemoPictureView(seed);
  }
  return Image.network(
    url,
    fit: fit,
    cacheWidth: cacheWidth,
    errorBuilder: errorBuilder,
  );
}
