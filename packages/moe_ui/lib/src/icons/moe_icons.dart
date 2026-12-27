/// How a part of an icon moves while the icon plays.
enum IconMove {
  none,

  /// Comes down a little, again and again.
  drop,

  /// Grows where it lands.
  land,

  /// One turn around the middle.
  turn,

  /// Two parts bump into each other, and a third shows where.
  fromLeft,
  fromRight,
  pop,

  /// A line drawn from its start to its end, and the tip that ends it.
  draw,
  tip,
}

/// One shape of an icon, on a 24 by 24 grid.
class IconPart {
  /// A line, as the `d` of an SVG path.
  const IconPart.line(String this.d, [this.move = IconMove.none])
    : x = 0,
      y = 0,
      r = 0,
      isAccent = false;

  /// A solid circle in the color of the lines.
  const IconPart.spot(this.x, this.y, this.r)
    : d = null,
      move = IconMove.none,
      isAccent = false;

  /// The solid dot, the open eye of the winking cat. It takes the game's
  /// accent on icons that are selected or at work.
  const IconPart.dot(this.x, this.y, [this.r = 2.3, this.move = IconMove.none])
    : d = null,
      isAccent = true;

  final String? d;
  final double x, y, r;
  final IconMove move;
  final bool isAccent;
}

/// What to draw for one of the [MoeIcons].
class MoeIconData {
  const MoeIconData(this.parts, {this.time = const Duration(seconds: 1)});

  final List<IconPart> parts;

  /// How long it plays once. Icons without a moving part never play.
  final Duration time;

  bool get moves => parts.any((p) => p.move != IconMove.none);
}

/// The app's own icons: thin round lines and, where it helps, one solid
/// dot. A few have something of a cat. Small tools (close, check, arrows)
/// stay plain.
abstract final class MoeIcons {
  // Places.
  static const mods = MoeIconData([
    IconPart.line(
      'M12 10.2V9.4c0-.9.6-1.4 1.2-1.9a2.7 2.7 0 0 0-1-4.7'
      'M12 10.2l8.4 6.2a1.55 1.55 0 0 1-.9 2.8h-15a1.55 1.55 0 0 1-.9-2.8Z',
    ),
    IconPart.dot(9.6, 4.7, 2.1),
  ]);

  /// A magnifier with ears.
  static const find = MoeIconData([
    IconPart.line(
      'M3.93 9.54 4.8 3.3 7.63 5.14A6.8 6.8 0 0 1 13.37 5.14'
      'L16.2 3.3 17.07 9.54A6.8 6.8 0 1 1 3.93 9.54Z'
      'M15.5 16.3 20.2 21',
    ),
    IconPart.dot(10.5, 11.3),
  ]);

  /// The tray's ends are ears.
  static const downloads = MoeIconData([
    IconPart.line('M12 2.8v7.4M8.4 7l3.6 3.6L15.6 7', IconMove.drop),
    IconPart.line(
      'M7.6 14.2 3.6 10.8V17.7a3 3 0 0 0 3 3h10.8a3 3 0 0 0 3-3'
      'V10.8L16.4 14.2',
    ),
    IconPart.dot(12, 15.4, 2.3, IconMove.land),
  ], time: Duration(milliseconds: 1300));

  static const settings = MoeIconData([
    IconPart.line(
      'M3.5 7.5h2.7M11.8 7.5h8.7M3.5 16.5h8.2M18.8 16.5h1.7'
      'M6.2 7.5a2.8 2.8 0 1 0 5.6 0a2.8 2.8 0 1 0-5.6 0Z',
    ),
    IconPart.dot(15.2, 16.5, 2.8),
  ]);

  // What a mod is up to.
  static const conflict = MoeIconData([
    IconPart.line('M2.7 12a6 6 0 1 0 12 0a6 6 0 1 0-12 0Z', IconMove.fromLeft),
    IconPart.line('M9.3 12a6 6 0 1 0 12 0a6 6 0 1 0-12 0Z', IconMove.fromRight),
    IconPart.dot(12, 12, 1.6, IconMove.pop),
  ]);

  static const update = MoeIconData([
    IconPart.line('M12 13.4V4M6.8 9 12 3.8 17.2 9'),
    IconPart.dot(12, 18.4),
  ]);

  static const waiting = MoeIconData([
    IconPart.line('M14.6 3.9A8.5 8.5 0 1 0 20.1 9.4', IconMove.turn),
    IconPart.dot(18.4, 5.6, 2.3, IconMove.turn),
    IconPart.line('M12 7.4V12l3.1 2'),
  ], time: Duration(milliseconds: 2600));

  static const warning = MoeIconData([
    IconPart.line(
      'M10.2 4.5 2.9 17.2A2.1 2.1 0 0 0 4.7 20.3h14.6a2.1 2.1 0 0 0 1.8-3.1'
      'L13.8 4.5a2.1 2.1 0 0 0-3.6 0ZM12 9.2v3.9',
    ),
    IconPart.dot(12, 16.7, 1.3),
  ]);

  static const error = MoeIconData([
    IconPart.line('${_circle}M12 7.2v5.2'),
    IconPart.dot(12, 16.2, 1.4),
  ]);

  static const info = MoeIconData([
    IconPart.line('${_circle}M12 11.6v5.2'),
    IconPart.dot(12, 7.8, 1.4),
  ]);

  static const done = MoeIconData([
    IconPart.line('${_circle}M8 12.3l2.9 2.9L16.2 9.3'),
  ]);

  /// Nothing to fix: a cat that is happy about it.
  static const allGood = MoeIconData([
    IconPart.line(
      'M3.6 13.2C3.6 10 3.9 7.2 4.7 4.6C5 3.6 6 3.3 6.8 4'
      'L9.9 6.5A9.5 9.5 0 0 1 14.1 6.5L17.2 4'
      'C18 3.3 19 3.6 19.3 4.6C20.1 7.2 20.4 10 20.4 13.2'
      'C20.4 17.6 16.6 20.5 12 20.5C7.4 20.5 3.6 17.6 3.6 13.2Z'
      'M7.2 13.6q1.4-2 2.8 0M14 13.6q1.4-2 2.8 0',
    ),
    IconPart.dot(12, 16.2, 1.3),
  ]);

  static const switchOn = MoeIconData([
    IconPart.line(_pill),
    IconPart.dot(16, 12, 3),
  ]);

  static const switchOff = MoeIconData([
    IconPart.line('${_pill}M5.2 12a2.8 2.8 0 1 0 5.6 0a2.8 2.8 0 1 0-5.6 0Z'),
  ]);

  // Things to do.
  static const undo = MoeIconData([
    IconPart.dot(8.6, 19),
    IconPart.line('M12.8 19H14A5.6 5.6 0 0 0 14 7.8H4.2', IconMove.draw),
    IconPart.line('M7.8 3.8 3.8 7.8l4 4', IconMove.tip),
  ], time: Duration(milliseconds: 700));

  static const reload = MoeIconData([
    IconPart.line('M20 12A8 8 0 1 1 17.3 6M17.8 2.7v3.8h-3.8', IconMove.turn),
    IconPart.dot(12, 12),
  ], time: Duration(milliseconds: 700));

  /// A box with ears.
  static const install = MoeIconData([
    IconPart.line('M12 2.6v7.6M9.2 7.8 12 10.6l2.8-2.8', IconMove.drop),
    IconPart.line(
      'M6.4 5.8 3.8 3.4V17.3a3.2 3.2 0 0 0 3.2 3.2h10'
      'a3.2 3.2 0 0 0 3.2-3.2V3.4L17.6 5.8',
    ),
    IconPart.dot(12, 15.2, 2.3, IconMove.land),
  ], time: Duration(milliseconds: 1300));

  static const downloaded = MoeIconData([
    IconPart.line(
      'M7.6 14.2 3.6 10.8V17.7a3 3 0 0 0 3 3h10.8a3 3 0 0 0 3-3'
      'V10.8L16.4 14.2M8.2 7.4l2.9 2.9L16.2 4.6',
    ),
  ]);

  static const toTray = MoeIconData([
    IconPart.line(
      'M6.2 4h11.6A3.2 3.2 0 0 1 21 7.2v9.6a3.2 3.2 0 0 1-3.2 3.2'
      'H6.2A3.2 3.2 0 0 1 3 16.8V7.2A3.2 3.2 0 0 1 6.2 4Z'
      'M7.2 8.2l4 4M11.4 8.6v3.8H7.6',
    ),
    IconPart.dot(16.2, 15.4),
  ]);

  static const allOff = MoeIconData([
    IconPart.line('M7.3 5.6a8.2 8.2 0 1 0 9.4 0M12 3v4.6'),
    IconPart.dot(12, 12.6),
  ]);

  static const trash = MoeIconData([
    IconPart.line(
      'M4 6.8h16M9 6.5V5.2A1.7 1.7 0 0 1 10.7 3.5h2.6'
      'A1.7 1.7 0 0 1 15 5.2v1.3'
      'M6 7l.9 11a2.6 2.6 0 0 0 2.6 2.4h5a2.6 2.6 0 0 0 2.6-2.4L18 7',
    ),
    IconPart.dot(12, 13.5, 2),
  ]);

  static const clearList = MoeIconData([
    IconPart.line('M4 6.5h16M4 12h8.5M4 17.5h6M15.5 14l5 5M20.5 14l-5 5'),
  ]);

  static const play = MoeIconData([
    IconPart.line(
      'M7.5 5.7v12.6a1.3 1.3 0 0 0 2 1.1l9.9-6.3a1.3 1.3 0 0 0 0-2.2'
      'L9.5 4.6a1.3 1.3 0 0 0-2 1.1Z',
    ),
    IconPart.dot(11.5, 12, 1.9),
  ]);

  static const stop = MoeIconData([
    IconPart.line(
      '${_circle}M10 8.8h4a1.2 1.2 0 0 1 1.2 1.2v4a1.2 1.2 0 0 1-1.2 1.2'
      'h-4A1.2 1.2 0 0 1 8.8 14v-4A1.2 1.2 0 0 1 10 8.8Z',
    ),
  ]);

  // Things.
  static const profiles = MoeIconData([
    IconPart.line(_bookmark),
    IconPart.dot(12, 9.6),
  ]);

  static const profileAdd = MoeIconData([
    IconPart.line('${_bookmark}M12 6.8v6M9 9.8h6'),
  ]);

  static const history = MoeIconData([
    IconPart.line(
      'M4.1 12a7.9 7.9 0 1 0 2.5-5.7M6.7 2.6v3.9h3.9M12 8v4.2l2.8 1.8',
    ),
  ]);

  /// A key with a paw on it.
  static const hotkey = MoeIconData([
    IconPart.line(
      'M7.2 3.6h9.6a4 4 0 0 1 4 4v8.8a4 4 0 0 1-4 4H7.2a4 4 0 0 1-4-4'
      'V7.6a4 4 0 0 1 4-4Z',
    ),
    IconPart.spot(8, 11, 1.35),
    IconPart.spot(12, 8.6, 1.35),
    IconPart.spot(16, 11, 1.35),
    IconPart.dot(12, 14.2, 2.6),
  ]);

  static const phone = MoeIconData([
    IconPart.line(_phone),
    IconPart.dot(12, 16.8, 1.7),
  ]);

  static const phoneAdd = MoeIconData([
    IconPart.line('${_phone}M12 9v6M9 12h6'),
  ]);

  static const pc = MoeIconData([
    IconPart.line(
      'M6 3.9h12a3.2 3.2 0 0 1 3.2 3.2v6.2a3.2 3.2 0 0 1-3.2 3.2H6'
      'a3.2 3.2 0 0 1-3.2-3.2V7.1A3.2 3.2 0 0 1 6 3.9Z'
      'M12 16.7v3.6M8.2 20.3h7.6',
    ),
    IconPart.dot(12, 10.2),
  ]);

  static const web = MoeIconData([
    IconPart.line(
      '${_circle}M3.5 12h17M12 3.3C14.8 5.7 16.1 8.7 16.1 12'
      'C16.1 15.3 14.8 18.3 12 20.7C9.2 18.3 7.9 15.3 7.9 12'
      'C7.9 8.7 9.2 5.7 12 3.3Z',
    ),
  ]);

  /// A gamepad with ears.
  static const game = MoeIconData([
    IconPart.line(
      'M9.6 7.4h4.8l3-3.2.8 3.5a5 5 0 0 1 3.2 3.7l.7 4'
      'a2.6 2.6 0 0 1-4.5 2.2L15.8 15.4H8.2l-1.8 2.2'
      'A2.6 2.6 0 0 1 1.9 15.4l.7-4A5 5 0 0 1 5.8 7.7L6.6 4.2Z'
      'M8.2 9.7v3.4M6.5 11.4h3.4',
    ),
    IconPart.dot(15.8, 11.4, 1.7),
  ]);

  static const folder = MoeIconData([
    IconPart.line(_folder),
    IconPart.dot(12, 13.3),
  ]);

  static const folderAdd = MoeIconData([
    IconPart.line('${_folder}M12 10.3v6M9 13.3h6'),
  ]);

  static const folderOff = MoeIconData([
    IconPart.line('${_folder}M9.8 11.1l4.4 4.4M14.2 11.1l-4.4 4.4'),
  ]);

  /// Someone with ears and a bell.
  static const character = MoeIconData([
    IconPart.line(
      'M7.75 7.7 8 3.2 10.14 4.81A4.4 4.4 0 0 1 13.86 4.81'
      'L16 3.2 16.25 7.7A4.4 4.4 0 1 1 7.75 7.7Z'
      'M3.9 20.8A8.1 8.1 0 0 1 20.1 20.8',
    ),
    IconPart.dot(12, 17.6, 1.7),
  ]);

  static const characterAdd = MoeIconData([
    IconPart.line(
      'M4.75 7.7 5 3.2 7.14 4.81A4.4 4.4 0 0 1 10.86 4.81'
      'L13 3.2 13.25 7.7A4.4 4.4 0 1 1 4.75 7.7Z'
      'M2 20.8A7.2 7.2 0 0 1 16 20.8M19.2 7.5v6M16.2 10.5h6',
    ),
    IconPart.dot(9, 17.8, 1.6),
  ]);

  /// The menu a mod draws in the game: a panel of tiles.
  static const menu = MoeIconData([
    IconPart.line(
      'M6 4.6h12a3.4 3.4 0 0 1 3.4 3.4v8a3.4 3.4 0 0 1-3.4 3.4H6'
      'A3.4 3.4 0 0 1 2.6 16V8A3.4 3.4 0 0 1 6 4.6Z',
    ),
    IconPart.spot(7.2, 9.5, 1.4),
    IconPart.spot(12, 9.5, 1.4),
    IconPart.spot(16.8, 9.5, 1.4),
    IconPart.spot(7.2, 14.5, 1.4),
    IconPart.spot(12, 14.5, 1.4),
    IconPart.dot(16.8, 14.5, 1.9),
  ]);

  /// Things in a row, one of them done.
  static const checklist = MoeIconData([
    IconPart.line(
      'M3.2 6.2l1.9 1.9 3.4-3.9M12.2 6.3h8.6M12.2 12.2h8.6M12.2 18.1h8.6',
    ),
    IconPart.spot(5.7, 12.2, 1.5),
    IconPart.dot(5.7, 18.1, 2),
  ]);

  /// Every mod, of every character.
  static const all = MoeIconData([
    IconPart.line(
      'M5.5 3.5h3a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2h-3a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2Z'
      'M15.5 3.5h3a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2h-3a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2Z'
      'M5.5 13.5h3a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2h-3a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2Z',
    ),
    IconPart.dot(17, 17, 3.3),
  ]);

  static const picture = MoeIconData([
    IconPart.line(
      'M6.4 4h11.2A3.2 3.2 0 0 1 20.8 7.2v9.6a3.2 3.2 0 0 1-3.2 3.2'
      'H6.4A3.2 3.2 0 0 1 3.2 16.8V7.2A3.2 3.2 0 0 1 6.4 4Z'
      'M3.6 16.2l4-4a2 2 0 0 1 2.8 0l7.2 7.3',
    ),
    IconPart.dot(15.6, 9.2, 1.9),
  ]);

  static const pictureOff = MoeIconData([
    IconPart.line(
      'M8.2 4h9.4A3.2 3.2 0 0 1 20.8 7.2v9.2M18.7 20H6.4'
      'A3.2 3.2 0 0 1 3.2 16.8V6M3.2 3.2 20.8 20.8',
    ),
  ]);

  /// A picture that could not be shown.
  static const pictureBroken = MoeIconData([
    IconPart.line(
      'M3.2 11.5V7.2A3.2 3.2 0 0 1 6.4 4h11.2A3.2 3.2 0 0 1 20.8 7.2v4.3'
      'l-4.4-2.5-4.4 3.5-4.4-3.5Z'
      'M3.2 15.8v1A3.2 3.2 0 0 0 6.4 20h11.2A3.2 3.2 0 0 0 20.8 16.8v-1'
      'l-4.4-2.5-4.4 3.5-4.4-3.5Z',
    ),
  ]);

  static const cameraOff = MoeIconData([
    IconPart.line(
      'M9.3 5.2h5l1.5 2.3h2A2.7 2.7 0 0 1 20.5 10.2v6.4M17.8 19.5H6.2'
      'A2.7 2.7 0 0 1 3.5 16.8v-6.6A2.7 2.7 0 0 1 6 7.5'
      'M9.6 11.2a3.5 3.5 0 0 0 4.8 4.8M3.2 3.2 20.8 20.8',
    ),
  ]);

  static const cube = MoeIconData([
    IconPart.line(
      'M12 3l7.8 4.4v9.2L12 21l-7.8-4.4V7.4ZM4.6 7.7 12 12l7.4-4.3M12 12v8.6',
    ),
    IconPart.dot(12, 12, 2),
  ]);

  static const palette = MoeIconData([
    IconPart.line(
      'M12 3.5A8.5 8.5 0 1 0 12 20.5C13.5 20.5 14.2 19.6 14.2 18.5'
      'C14.2 17.1 13.2 16.8 13.2 15.6C13.2 14.6 14 13.9 15.1 13.9h2.2'
      'A3.2 3.2 0 0 0 20.5 10.7C20.5 6.7 16.7 3.5 12 3.5Z',
    ),
    IconPart.spot(8.2, 9.3, 1.3),
    IconPart.spot(12.3, 7.3, 1.3),
    IconPart.dot(7.7, 13.8, 1.7),
  ]);

  static const qr = MoeIconData([
    IconPart.line(
      'M5.3 3.5h3a1.8 1.8 0 0 1 1.8 1.8v3a1.8 1.8 0 0 1-1.8 1.8h-3'
      'a1.8 1.8 0 0 1-1.8-1.8v-3a1.8 1.8 0 0 1 1.8-1.8Z'
      'M15.7 3.5h3a1.8 1.8 0 0 1 1.8 1.8v3a1.8 1.8 0 0 1-1.8 1.8h-3'
      'a1.8 1.8 0 0 1-1.8-1.8v-3a1.8 1.8 0 0 1 1.8-1.8Z'
      'M5.3 13.9h3a1.8 1.8 0 0 1 1.8 1.8v3a1.8 1.8 0 0 1-1.8 1.8h-3'
      'a1.8 1.8 0 0 1-1.8-1.8v-3a1.8 1.8 0 0 1 1.8-1.8Z'
      'M14 20.5v-2M20.5 14v2',
    ),
    IconPart.dot(17.2, 17.2),
  ]);

  static const code = MoeIconData([
    IconPart.line(
      'M5.8 6.3h12.4a3 3 0 0 1 3 3v5.4a3 3 0 0 1-3 3H5.8a3 3 0 0 1-3-3'
      'V9.3a3 3 0 0 1 3-3Z',
    ),
    IconPart.spot(7.6, 12, 1.35),
    IconPart.spot(12, 12, 1.35),
    IconPart.dot(16.4, 12, 1.7),
  ]);

  static const script = MoeIconData([
    IconPart.line('M7.8 7 2.8 12l5 5M16.2 7l5 5-5 5'),
    IconPart.dot(12, 12, 2),
  ]);

  static const shield = MoeIconData([
    IconPart.line(
      'M12 3.2l7.2 2.6v5.4C19.2 15.9 16.2 19.2 12 21'
      'C7.8 19.2 4.8 15.9 4.8 11.2V5.8ZM12 7.8v4.4',
    ),
    IconPart.dot(12, 15.7, 1.3),
  ]);

  static const flask = MoeIconData([
    IconPart.line(
      'M9.3 3.5h5.4M10.3 3.7v5.5L5.2 17.6a2 2 0 0 0 1.7 3h10.2'
      'a2 2 0 0 0 1.7-3L13.7 9.2V3.7',
    ),
    IconPart.dot(12, 16),
  ]);

  static const bell = MoeIconData([
    IconPart.line('M6 16.5V10.5a6 6 0 0 1 12 0v6M4 16.5h16M12 4.3V2.8'),
    IconPart.dot(12, 20, 1.7),
  ]);

  static const sparkle = MoeIconData([
    IconPart.line(
      'M10.5 5C11.4 10 13 11.6 18 12.5C13 13.4 11.4 15 10.5 20'
      'C9.6 15 8 13.4 3 12.5C8 11.6 9.6 10 10.5 5Z',
    ),
    IconPart.dot(18.4, 5.6, 2),
  ]);

  static const link = MoeIconData([
    IconPart.line(
      'M9.6 14.4l4.8-4.8M11.2 6.7l1.7-1.7a4.3 4.3 0 0 1 6.1 6.1l-1.7 1.7'
      'M12.8 17.3l-1.7 1.7a4.3 4.3 0 0 1-6.1-6.1l1.7-1.7',
    ),
  ]);

  static const openOutside = MoeIconData([
    IconPart.line(
      'M13.8 3.8h6.4v6.4M19.8 4.2 13.3 10.7'
      'M19 14v3.2a3 3 0 0 1-3 3H6.8a3 3 0 0 1-3-3V8a3 3 0 0 1 3-3H10',
    ),
    IconPart.dot(11, 13),
  ]);

  // Small tools, plain on purpose.
  static const close = MoeIconData([IconPart.line('M6 6 18 18M18 6 6 18')]);
  static const check = MoeIconData([
    IconPart.line('M4.8 12.6 9.6 17.4 19.2 7.2'),
  ]);
  static const add = MoeIconData([IconPart.line('M12 4.5v15M4.5 12h15')]);
  static const back = MoeIconData([
    IconPart.line('M10 5.5 3.5 12l6.5 6.5M4 12h16.5'),
  ]);
  static const left = MoeIconData([IconPart.line('M14.8 5.5 8.3 12l6.5 6.5')]);
  static const right = MoeIconData([
    IconPart.line('M9.2 5.5 15.7 12l-6.5 6.5'),
  ]);
  static const down = MoeIconData([IconPart.line('M5.5 9.2 12 15.7l6.5-6.5')]);
  static const more = MoeIconData([
    IconPart.spot(5, 12, 1.7),
    IconPart.dot(12, 12, 1.7),
    IconPart.spot(19, 12, 1.7),
  ]);
  static const copy = MoeIconData([
    IconPart.line(
      'M11.5 8.5h6a3 3 0 0 1 3 3v6a3 3 0 0 1-3 3h-6a3 3 0 0 1-3-3v-6'
      'a3 3 0 0 1 3-3ZM5.2 15.3A2.4 2.4 0 0 1 3.5 13V6.5a3 3 0 0 1 3-3H13'
      'A2.4 2.4 0 0 1 15.3 5.2',
    ),
  ]);
  static const paste = MoeIconData([
    IconPart.line(
      'M9 4.8H8a3 3 0 0 0-3 3v9.7a3 3 0 0 0 3 3h8a3 3 0 0 0 3-3V7.8'
      'a3 3 0 0 0-3-3h-1M10.2 3h3.6A1.2 1.2 0 0 1 15 4.2v1.4'
      'a1.2 1.2 0 0 1-1.2 1.2h-3.6A1.2 1.2 0 0 1 9 5.6V4.2A1.2 1.2 0 0 1 10.2 3Z',
    ),
    IconPart.dot(12, 13.5, 2),
  ]);

  static const _circle = 'M3.3 12a8.7 8.7 0 1 0 17.4 0a8.7 8.7 0 1 0-17.4 0Z';
  static const _pill = 'M8 6.5h8a5.5 5.5 0 0 1 0 11H8a5.5 5.5 0 0 1 0-11Z';
  static const _bookmark =
      'M5.8 6A2.5 2.5 0 0 1 8.3 3.5h7.4A2.5 2.5 0 0 1 18.2 6v14.5'
      'L12 16.2l-6.2 4.3Z';
  static const _phone =
      'M9.3 2.8h5.4a2.8 2.8 0 0 1 2.8 2.8v12.8a2.8 2.8 0 0 1-2.8 2.8H9.3'
      'a2.8 2.8 0 0 1-2.8-2.8V5.6a2.8 2.8 0 0 1 2.8-2.8Z';
  static const _folder =
      'M3.5 7.2A2.7 2.7 0 0 1 6.2 4.5h3.2a2 2 0 0 1 1.5.7l1.3 1.5h5.6'
      'a2.7 2.7 0 0 1 2.7 2.7v7.4a2.7 2.7 0 0 1-2.7 2.7H6.2'
      'a2.7 2.7 0 0 1-2.7-2.7Z';

  /// All of them, by name.
  static const byName = <String, MoeIconData>{
    'mods': mods, 'find': find, 'downloads': downloads,
    'settings': settings, 'conflict': conflict, 'update': update,
    'waiting': waiting, 'warning': warning, 'error': error, 'info': info,
    'done': done, 'allGood': allGood, 'switchOn': switchOn,
    'switchOff': switchOff, 'undo': undo, 'reload': reload,
    'install': install, 'downloaded': downloaded, 'toTray': toTray,
    'allOff': allOff, 'trash': trash, 'clearList': clearList, 'play': play,
    'stop': stop, 'profiles': profiles, 'profileAdd': profileAdd,
    'history': history, 'hotkey': hotkey, 'phone': phone,
    'phoneAdd': phoneAdd, 'pc': pc, 'web': web, 'game': game,
    'folder': folder, 'folderAdd': folderAdd, 'folderOff': folderOff,
    'character': character, 'characterAdd': characterAdd, 'all': all,
    'menu': menu, 'checklist': checklist,
    'picture': picture, 'pictureOff': pictureOff,
    'pictureBroken': pictureBroken, 'cameraOff': cameraOff, 'cube': cube,
    'palette': palette, 'qr': qr, 'code': code, 'script': script,
    'shield': shield, 'flask': flask, 'bell': bell, 'sparkle': sparkle,
    'link': link, 'openOutside': openOutside, 'close': close,
    'check': check, 'add': add, 'back': back, 'left': left, 'right': right,
    'down': down, 'more': more, 'copy': copy, 'paste': paste, //
  };
}
