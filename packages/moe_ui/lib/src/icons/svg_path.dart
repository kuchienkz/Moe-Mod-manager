import 'dart:ui';

final _token = RegExp(r'[a-zA-Z]|-?(?:\d*\.\d+|\d+)');

/// Reads the `d` of an SVG path. Knows the commands our icons use: M, L, H,
/// V, C, Q, A and Z, absolute or relative.
Path parseSvgPath(String d) {
  final tokens = [for (final m in _token.allMatches(d)) m[0]!];
  final path = Path();
  var at = Offset.zero, start = Offset.zero;
  var i = 0;
  var command = '';
  double number() => double.parse(tokens[i++]);

  while (i < tokens.length) {
    if (tokens[i].contains(RegExp('[a-zA-Z]'))) command = tokens[i++];
    final upper = command.toUpperCase();
    final from = command == upper ? Offset.zero : at;
    Offset point() => Offset(number(), number()) + from;
    switch (upper) {
      case 'M':
        at = start = point();
        path.moveTo(at.dx, at.dy);
        // More points after a move are lines.
        command = command == 'M' ? 'L' : 'l';
      case 'L':
        at = point();
        path.lineTo(at.dx, at.dy);
      case 'H':
        at = Offset(number() + from.dx, at.dy);
        path.lineTo(at.dx, at.dy);
      case 'V':
        at = Offset(at.dx, number() + from.dy);
        path.lineTo(at.dx, at.dy);
      case 'C':
        final a = point(), b = point();
        at = point();
        path.cubicTo(a.dx, a.dy, b.dx, b.dy, at.dx, at.dy);
      case 'Q':
        final a = point();
        at = point();
        path.quadraticBezierTo(a.dx, a.dy, at.dx, at.dy);
      case 'A':
        final radius = Radius.elliptical(number(), number());
        final rotation = number();
        final large = number() != 0, clockwise = number() != 0;
        at = point();
        path.arcToPoint(
          at,
          radius: radius,
          rotation: rotation,
          largeArc: large,
          clockwise: clockwise,
        );
      case 'Z':
        path.close();
        at = start;
      default:
        throw FormatException('Path command "$command"', d);
    }
  }
  return path;
}
