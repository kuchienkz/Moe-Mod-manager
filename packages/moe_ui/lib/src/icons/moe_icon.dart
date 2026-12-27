import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/moe_colors.dart';
import 'moe_icons.dart';
import 'svg_path.dart';

/// One of the [MoeIcons], used like Flutter's `Icon`: size and color come
/// from the [IconTheme] unless given.
///
/// Icons with moving parts stand still until told to play: all the time with
/// [loop], once on appearing with [play], or once each time [trigger]
/// changes. Nothing moves when the system asks for less motion.
class MoeIcon extends StatefulWidget {
  const MoeIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.lit = false,
    this.loop = false,
    this.play = false,
    this.trigger,
    this.semanticLabel,
  });

  final MoeIconData icon;
  final double? size;
  final Color? color;

  /// Draws the dot in the game's accent: for what is selected or at work.
  final bool lit;

  final bool loop;
  final bool play;
  final Object? trigger;
  final String? semanticLabel;

  @override
  State<MoeIcon> createState() => _MoeIconState();
}

class _MoeIconState extends State<MoeIcon> with SingleTickerProviderStateMixin {
  // Made on first use: most icons never move.
  AnimationController? _time;
  bool _still = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _update(once: !_started && widget.play);
    _started = true;
  }

  @override
  void didUpdateWidget(MoeIcon old) {
    super.didUpdateWidget(old);
    if (old.icon != widget.icon) {
      _time?.dispose();
      _time = null;
    }
    _update(once: widget.trigger != old.trigger);
  }

  void _update({required bool once}) {
    if (_still || !widget.icon.moves) {
      _time?.value = 1;
      return;
    }
    if (widget.loop) {
      final time = _time ??= _make();
      if (!time.isAnimating) time.repeat();
    } else if (once) {
      (_time ??= _make()).forward(from: 0);
    } else if (_time case final time? when time.isAnimating) {
      // A loop that ended plays to its end; one that runs once goes on.
      time.forward();
    }
  }

  AnimationController _make() =>
      AnimationController(vsync: this, duration: widget.icon.time, value: 1);

  @override
  void dispose() {
    _time?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final size = widget.size ?? theme.size ?? 24;
    var color = widget.color ?? theme.color ?? MoeColors.of(context).text;
    final opacity = theme.opacity ?? 1;
    if (opacity < 1) color = color.withValues(alpha: color.a * opacity);
    // The center keeps the icon its size where the parent forces a larger box.
    final icon = SizedBox.square(
      dimension: size,
      child: Center(
        child: CustomPaint(
          size: Size.square(size),
          painter: MoeIconPainter(
            widget.icon,
            color: color,
            accent: widget.lit ? MoeColors.of(context).accent : color,
            time: _time,
            loop: widget.loop,
          ),
        ),
      ),
    );
    if (widget.semanticLabel case final label?) {
      return Semantics(label: label, child: icon);
    }
    return ExcludeSemantics(child: icon);
  }
}

class MoeIconPainter extends CustomPainter {
  MoeIconPainter(
    this.icon, {
    required this.color,
    required this.accent,
    this.time,
    this.loop = false,
  }) : super(repaint: time);

  final MoeIconData icon;
  final Color color, accent;

  /// Null: at rest, which looks like the end.
  final Animation<double>? time;
  final bool loop;

  static final _paths = <String, Path>{};

  @override
  void paint(Canvas canvas, Size size) {
    final t = time?.value ?? 1;
    // Lines get relatively thinner on large icons.
    final width = size.shortestSide > 40 ? 1.4 : 1.75;
    canvas
      ..save()
      ..scale(size.width / 24, size.height / 24);
    for (final part in icon.parts) {
      canvas.save();
      final alpha = _move(canvas, part, t);
      final tint = part.isAccent ? accent : color;
      final paint = Paint()
        ..isAntiAlias = true
        ..color = alpha < 1 ? tint.withValues(alpha: tint.a * alpha) : tint;
      if (part.d case final d?) {
        var path = _paths[d] ??= parseSvgPath(d);
        if (part.move == IconMove.draw && t < 1) {
          path = _start(path, (t / 0.7).clamp(0, 1));
        }
        canvas.drawPath(
          path,
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      } else {
        canvas.drawCircle(Offset(part.x, part.y), part.r, paint);
      }
      canvas.restore();
    }
    canvas.restore();
  }

  /// Puts [part] where it is at [t], and says how solid it is.
  double _move(Canvas canvas, IconPart part, double t) {
    if (t >= 1) return 1;
    switch (part.move) {
      case IconMove.none || IconMove.draw:
        break;
      case IconMove.drop:
        canvas.translate(0, keyed(t, const [(0, -2.5), (0.45, 1), (0.6, 0)]));
      case IconMove.land:
        canvas
          ..translate(part.x, part.y)
          ..scale(
            keyed(t, const [(0.35, 0.45), (0.52, 1.3), (0.7, 1)]),
            keyed(t, const [(0.35, 0.45), (0.52, 0.8), (0.7, 1)]),
          )
          ..translate(-part.x, -part.y);
      case IconMove.turn:
        canvas
          ..translate(12, 12)
          ..rotate(
            2 * math.pi * (loop ? t : Curves.easeInOutCubic.transform(t)),
          )
          ..translate(-12, -12);
      case IconMove.fromLeft:
        canvas.translate(
          keyed(t, const [(0.1, -2.6), (0.45, 0.8), (0.65, 0)]),
          0,
        );
      case IconMove.fromRight:
        canvas.translate(
          keyed(t, const [(0.1, 2.6), (0.45, -0.8), (0.65, 0)]),
          0,
        );
      case IconMove.pop:
        canvas
          ..translate(part.x, part.y)
          ..scale(keyed(t, const [(0.35, 0), (0.65, 1.6), (0.85, 1)]))
          ..translate(-part.x, -part.y);
      case IconMove.tip:
        canvas.translate(keyed(t, const [(0.5, 5), (0.8, -0.8), (1, 0)]), 0);
        return keyed(t, const [(0.5, 0), (0.75, 1)]);
    }
    return 1;
  }

  static Path _start(Path path, double part) {
    final out = Path();
    for (final m in path.computeMetrics()) {
      out.addPath(m.extractPath(0, m.length * part), Offset.zero);
    }
    return out;
  }

  @override
  bool shouldRepaint(MoeIconPainter old) =>
      icon != old.icon ||
      color != old.color ||
      accent != old.accent ||
      time != old.time ||
      loop != old.loop;
}

/// The value at [t] between keys of (time, value), eased; flat before the
/// first and after the last.
double keyed(double t, List<(double, double)> keys) {
  if (t <= keys.first.$1) return keys.first.$2;
  for (var i = 1; i < keys.length; i++) {
    final (from, a) = keys[i - 1];
    final (to, b) = keys[i];
    if (t < to) {
      return a + (b - a) * Curves.easeOut.transform((t - from) / (to - from));
    }
  }
  return keys.last.$2;
}

/// Lets a button's icon play when the button is pressed: give [builder]'s
/// first value to [MoeIcon.trigger], and wrap `onPressed` with the second.
class PlayOnPress extends StatefulWidget {
  const PlayOnPress({super.key, required this.builder});

  final Widget Function(
    BuildContext context,
    int trigger,
    VoidCallback? Function(VoidCallback? onPressed) wrap,
  )
  builder;

  @override
  State<PlayOnPress> createState() => _PlayOnPressState();
}

class _PlayOnPressState extends State<PlayOnPress> {
  var _presses = 0;

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    _presses,
    (onPressed) => onPressed == null
        ? null
        : () {
            setState(() => _presses++);
            onPressed();
          },
  );
}
