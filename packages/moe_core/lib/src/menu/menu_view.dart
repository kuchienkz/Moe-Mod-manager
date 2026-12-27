import 'mod_menu.dart';

/// The menu as the mod draws it in the game: which picture goes where, for
/// the values it was made for. The apps scale it to fit.
///
/// Sizes are pixels of a 1920x1080 game window, from the top left corner of
/// the menu.
final class MenuView {
  const MenuView({
    required this.width,
    required this.height,
    required this.pages,
  });

  final double width;
  final double height;
  final List<MenuPage> pages;

  Map<String, Object?> toJson() => {
    'width': width,
    'height': height,
    'pages': [for (final p in pages) p.toJson()],
  };

  factory MenuView.fromJson(Map<String, Object?> json) => MenuView(
    width: (json['width']! as num).toDouble(),
    height: (json['height']! as num).toDouble(),
    pages: [
      for (final p in json['pages']! as List)
        MenuPage.fromJson((p as Map).cast<String, Object?>()),
    ],
  );
}

final class MenuPage {
  const MenuPage({required this.pictures, required this.spots});

  /// In the order they are drawn.
  final List<MenuViewPicture> pictures;

  /// What can be clicked.
  final List<MenuSpot> spots;

  Map<String, Object?> toJson() => {
    'pictures': [for (final p in pictures) p.toJson()],
    'spots': [for (final s in spots) s.toJson()],
  };

  factory MenuPage.fromJson(Map<String, Object?> json) => MenuPage(
    pictures: [
      for (final p in json['pictures']! as List)
        MenuViewPicture.fromJson((p as Map).cast<String, Object?>()),
    ],
    spots: [
      for (final s in json['spots']! as List)
        MenuSpot.fromJson((s as Map).cast<String, Object?>()),
    ],
  );
}

/// A place on the menu.
final class MenuRect {
  const MenuRect(this.x, this.y, this.w, this.h);

  final double x, y, w, h;

  /// The place [t] (0 to 1) of the way to [o].
  MenuRect lerp(MenuRect o, double t) => MenuRect(
    x + (o.x - x) * t,
    y + (o.y - y) * t,
    w + (o.w - w) * t,
    h + (o.h - h) * t,
  );

  List<double> toJson() => [x, y, w, h];

  factory MenuRect.fromJson(Object? json) {
    final [x, y, w, h] = [for (final v in json! as List) (v as num).toDouble()];
    return MenuRect(x, y, w, h);
  }

  @override
  bool operator ==(Object other) =>
      other is MenuRect &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h;

  @override
  int get hashCode => Object.hash(x, y, w, h);
}

/// A picture on the menu.
final class MenuViewPicture {
  const MenuViewPicture({
    required this.texture,
    required this.at,
    this.opacity = 1,
    this.flipX = false,
    this.flipY = false,
    this.slider,
    this.end,
  });

  /// Which picture: the `[Resource*]` section, lower-case.
  final String texture;
  final MenuRect at;
  final double opacity;
  final bool flipX;
  final bool flipY;

  /// The slider it moves with ([MenuItem.id]), such as its knob: then [at]
  /// is its place at the slider's first value and [end] at the last.
  final String? slider;
  final MenuRect? end;

  /// Where it is with the slider [t] (0 to 1) of the way.
  MenuRect placeAt(double t) => end == null ? at : at.lerp(end!, t);

  Map<String, Object?> toJson() => {
    'texture': texture,
    'at': at.toJson(),
    if (opacity != 1) 'opacity': opacity,
    if (flipX) 'flipX': true,
    if (flipY) 'flipY': true,
    'slider': ?slider,
    'end': ?end?.toJson(),
  };

  factory MenuViewPicture.fromJson(Map<String, Object?> json) =>
      MenuViewPicture(
        texture: json['texture']! as String,
        at: MenuRect.fromJson(json['at']),
        opacity: (json['opacity'] as num?)?.toDouble() ?? 1,
        flipX: (json['flipX'] as bool?) ?? false,
        flipY: (json['flipY'] as bool?) ?? false,
        slider: json['slider'] as String?,
        end: json['end'] == null ? null : MenuRect.fromJson(json['end']),
      );
}

/// A place to click: an item, or the way to another page.
final class MenuSpot {
  const MenuSpot(this.at, {this.item, this.page});

  final MenuRect at;

  /// [MenuItem.id].
  final String? item;

  /// Index in [MenuView.pages].
  final int? page;

  Map<String, Object?> toJson() => {
    'at': at.toJson(),
    'item': ?item,
    'page': ?page,
  };

  factory MenuSpot.fromJson(Map<String, Object?> json) => MenuSpot(
    MenuRect.fromJson(json['at']),
    item: json['item'] as String?,
    page: json['page'] as int?,
  );
}
