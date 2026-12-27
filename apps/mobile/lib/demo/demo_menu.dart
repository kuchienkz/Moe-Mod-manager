import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_ui/moe_ui.dart';

import 'demo_library.dart';

/// The demo mod's menu as its made-up game draws it.
abstract final class DemoMenu {
  static const _wide = 320.0;
  static const _high = 300.0;
  static const _track = MenuRect(100, 206, 180, 6);

  /// The pictures by name: size, and what is on it.
  static const textures = <String, (double, double, String)>{
    'panel': (_wide, _high, 'Explorer Gear'),
    'hat': (64, 64, 'Hat'),
    'scarf': (64, 64, 'Scarf'),
    'gloves': (64, 64, 'Gloves'),
    'boots0': (64, 64, 'Boots 1'),
    'boots1': (64, 64, 'Boots 2'),
    'boots2': (64, 64, 'Boots 3'),
    'glow': (64, 30, 'Glow'),
    'line': (180, 6, ''),
    'fill': (180, 6, ''),
    'knob': (28, 28, ''),
    'reset': (100, 36, 'Reset'),
  };

  /// With the items on [values].
  static MenuView view(Map<String, double> values) {
    final spots = <MenuSpot>[];
    final pictures = [
      const MenuViewPicture(texture: 'panel', at: MenuRect(0, 0, _wide, _high)),
    ];
    for (final (i, id) in const ['hat', 'scarf', 'gloves', 'boots'].indexed) {
      final at = MenuRect(20 + i * 72, 76, 64, 64);
      final value = values[id] ?? 0;
      final boots = id == 'boots';
      pictures.add(
        MenuViewPicture(
          texture: boots ? 'boots${value.round()}' : id,
          at: at,
          opacity: boots || value != 0 ? 1 : 0.3,
        ),
      );
      spots.add(MenuSpot(at, item: id));
    }
    const y = 195.0;
    pictures.addAll(const [
      MenuViewPicture(texture: 'glow', at: MenuRect(20, 194, 64, 30)),
      MenuViewPicture(texture: 'line', at: _track),
      MenuViewPicture(
        texture: 'fill',
        at: MenuRect(100, 206, 0, 6),
        slider: 'glow',
        end: _track,
      ),
      MenuViewPicture(
        texture: 'knob',
        at: MenuRect(86, y, 28, 28),
        slider: 'glow',
        end: MenuRect(266, y, 28, 28),
      ),
      MenuViewPicture(texture: 'reset', at: MenuRect(110, 246, 100, 36)),
    ]);
    spots
      ..add(const MenuSpot(MenuRect(100, y, 180, 28), item: 'glow'))
      ..add(
        const MenuSpot(
          MenuRect(110, 246, 100, 36),
          item: DemoLibrary.menuReset,
        ),
      );
    return MenuView(
      width: _wide,
      height: _high,
      pages: [MenuPage(pictures: pictures, spots: spots)],
    );
  }

  /// Picture [name] as a PNG file's bytes.
  static Future<Uint8List> png(String name) async {
    const scale = 3.0;
    final (w, h, text) = textures[name]!;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(scale);
    final size = Size(w, h);
    final (fill, radius) = switch (name) {
      'panel' => (const Color(0xFF1F4B45), 0.0),
      'knob' => (const Color(0xFFFFFFFF), 14.0),
      'line' => (const Color(0x55FFFFFF), 3.0),
      'fill' => (const Color(0xFF5EEAD4), 3.0),
      'glow' => (const Color(0x00000000), 0.0),
      _ => (const Color(0xFF14776B), 14.0),
    };
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      Paint()..color = fill,
    );
    final panel = name == 'panel';
    if (panel) {
      MoeCat.paint(
        canvas,
        const Rect.fromLTWH(20, 16, 40, 40),
        blush: MoeCat.pink,
      );
    }
    if (text.isNotEmpty) {
      final label = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: const Color(0xFFFFFFFF),
            fontSize: panel ? 22 : 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(
        canvas,
        panel
            ? const Offset(72, 22)
            : Offset((w - label.width) / 2, (h - label.height) / 2),
      );
      label.dispose();
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (w * scale).round(),
      (h * scale).round(),
    );
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
      picture.dispose();
    }
  }
}
