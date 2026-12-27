import 'package:material_ui/material_ui.dart';

import '../theme/moe_colors.dart';
import 'moe_icon.dart' show keyed;
import 'svg_path.dart';

/// The winking cat on its tile. It winks once when it appears, and again
/// when tapped.
class MoeLogo extends StatefulWidget {
  const MoeLogo({super.key, this.size = 48, this.wink = true});

  final double size;

  /// Winks on appearing; else it only stands there, already winking.
  final bool wink;

  @override
  State<MoeLogo> createState() => _MoeLogoState();
}

class _MoeLogoState extends State<MoeLogo> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
    value: 1,
  );
  bool _started = false;

  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_still) {
      _time.value = 1;
    } else if (!_started && widget.wink) {
      _time.forward(from: 0);
    }
    _started = true;
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: GestureDetector(
      onTap: () {
        if (!_still) _time.forward(from: 0);
      },
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _LogoPainter(MoeColors.of(context).accent, _time),
      ),
    ),
  );
}

class _LogoPainter extends CustomPainter {
  _LogoPainter(this.tile, this.time) : super(repaint: time);

  final Color tile;
  final Animation<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        Radius.circular(size.width * 0.22),
      ),
      Paint()..color = tile,
    );
    MoeCat.paint(
      canvas,
      MoeCat.faceBox(Offset.zero & size, simple: size.width < 40),
      blush: MoeCat.pink,
      simple: size.width < 40,
      t: time.value,
    );
  }

  @override
  bool shouldRepaint(_LogoPainter old) => tile != old.tile;
}

/// The cat itself, drawn on a 96 by 96 grid. The app icons are made from
/// this too (`tool/app_icons_test.dart`).
abstract final class MoeCat {
  static const ink = Color(0xFF0F172A);
  static const white = Color(0xFFFFFFFF);

  /// The app's own color. The blush keeps it on a tile of any color.
  static const pink = Color(0xFFEC4899);

  static final _head = parseSvgPath(
    'M13 54C13 41 14.5 29 17.5 19.5C18.7 15.5 22.8 14.5 25.9 17.1L38.5 27.6'
    'C44.7 26.2 51.3 26.2 57.5 27.6L70.1 17.1C73.2 14.5 77.3 15.5 78.5 19.5'
    'C81.5 29 83 41 83 54C83 71 68 82 48 82C28 82 13 71 13 54Z',
  );
  static final _shut = parseSvgPath('M24.5 46 38.5 53.5 24.5 61');
  static final _shutSimple = parseSvgPath('M24 46.5 39 54 24 61.5');
  static final _mouth = parseSvgPath(
    'M41.5 65.5c0 5 6.5 5 6.5 .3c0 4.7 6.5 4.7 6.5-.3',
  );
  static final _sparkle = parseSvgPath(
    'M86 8c.8 5.5 2.5 7.2 8 8c-5.5 .8-7.2 2.5-8 8c-.8-5.5-2.5-7.2-8-8'
    'c5.5-.8 7.2-2.5 8-8Z',
  );

  /// Where the cat goes on a tile: smaller tiles give it more room.
  static Rect faceBox(Rect tile, {required bool simple}) => Rect.fromCenter(
    center: tile.center + Offset(0, simple ? 0 : -tile.height * 0.01),
    width: tile.width * (simple ? 0.86 : 0.74),
    height: tile.height * (simple ? 0.86 : 0.74),
  );

  /// Paints the cat into [box]. [simple] leaves out what small sizes cannot
  /// show. [t] runs from both eyes open to the finished wink. With
  /// [cutOut], eyes and mouth are holes (for one-color icons).
  static void paint(
    Canvas canvas,
    Rect box, {
    Color body = white,
    Color face = ink,
    Color? blush,
    bool simple = false,
    bool cutOut = false,
    double t = 1,
  }) {
    canvas
      ..save()
      ..translate(box.left, box.top)
      ..scale(box.width / 96);
    if (cutOut) canvas.saveLayer(null, Paint());

    final fill = Paint()
      ..isAntiAlias = true
      ..color = face;
    if (cutOut) fill.blendMode = BlendMode.clear;
    Paint line(double width) => Paint()
      ..isAntiAlias = true
      ..color = face
      ..blendMode = fill.blendMode
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final shine = Paint()
      ..isAntiAlias = true
      ..color = body;

    void eye(double x) {
      const y = 53.0, rx = 8.5, ry = 11.0;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2),
        fill,
      );
      canvas.drawCircle(Offset(x + 2.7, y - 4.4), 3.2, shine);
      if (!simple) canvas.drawCircle(Offset(x - 3, y + 5.3), 1.5, shine);
    }

    /// Squeezes what [draw] paints around the left eye.
    void squeeze(double by, VoidCallback draw) {
      canvas
        ..save()
        ..translate(32, 54)
        ..scale(1, by)
        ..translate(-32, -54);
      draw();
      canvas.restore();
    }

    canvas.save();
    // The head leans into the wink from its foot.
    final lean = keyed(t, const [(0.18, 9), (0.45, -4), (0.62, 0)]);
    canvas
      ..translate(48, 80)
      ..rotate(lean * _degree)
      ..translate(-48, -80)
      ..translate(48, 50)
      ..rotate(-9 * _degree)
      ..translate(-48, -50);
    canvas.drawPath(
      _head,
      Paint()
        ..isAntiAlias = true
        ..color = body,
    );
    if (blush != null && !simple && !cutOut) {
      final pink = Paint()
        ..isAntiAlias = true
        ..color = blush.withValues(alpha: 0.55);
      for (final x in const [24.0, 72.0]) {
        canvas.drawOval(
          Rect.fromCenter(center: Offset(x, 66), width: 11, height: 7),
          pink,
        );
      }
    }
    if (t < 0.3) {
      squeeze(keyed(t, const [(0.18, 1), (0.3, 0.12)]), () => eye(32));
    } else {
      squeeze(
        keyed(t, const [(0.3, 0.2), (0.42, 1.15), (0.55, 1)]),
        () =>
            canvas.drawPath(simple ? _shutSimple : _shut, line(simple ? 7 : 5)),
      );
    }
    eye(64);
    if (!simple) canvas.drawPath(_mouth, line(3.4));
    canvas.restore();

    if (!simple) {
      final size = keyed(t, const [(0.42, 0), (0.7, 1.35), (0.9, 1)]);
      if (size > 0) {
        canvas
          ..save()
          ..translate(86, 16)
          ..scale(size)
          ..translate(-86, -16)
          ..drawPath(_sparkle, shine)
          ..restore();
      }
    }
    if (cutOut) canvas.restore();
    canvas.restore();
  }

  static const _degree = 3.141592653589793 / 180;
}
