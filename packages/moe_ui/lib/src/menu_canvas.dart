import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';

import 'theme/moe_colors.dart';

/// The menu of a mod as it looks in the game, scaled to fit. Its buttons,
/// sliders and pages work where the mod has them. The line above it names
/// what is under the mouse, or was touched last.
class MenuCanvas extends StatefulWidget {
  const MenuCanvas({
    super.key,
    required this.view,
    required this.menu,
    required this.values,
    required this.onSet,
    required this.picture,
    this.busy,
  });

  final MenuView view;
  final ModMenu menu;

  /// What the items are set to ([MenuItem.id] to value).
  final Map<String, double> values;

  /// See `MenuPad.onSet`.
  final void Function(MenuItem item, double? value)? onSet;

  /// The picture [texture] ([MenuViewPicture.texture]), stretched to the
  /// space it gets. [pixels]: how wide it is shown on the screen.
  final Widget Function(String texture, int pixels) picture;

  /// The item a change is on its way for.
  final String? busy;

  @override
  State<MenuCanvas> createState() => _MenuCanvasState();
}

class _MenuCanvasState extends State<MenuCanvas> {
  int _page = 0;

  /// The slider being moved, or on its way to the game, and how far it is.
  (String, double)? _moved;
  Timer? _giveUp;

  /// The slider under the finger.
  MenuSpot? _sliding;

  /// The spot under the mouse, and the one touched or held last.
  MenuSpot? _pointed;
  MenuSpot? _touched;

  @override
  void didUpdateWidget(MenuCanvas old) {
    super.didUpdateWidget(old);
    final moved = _moved;
    if (moved == null) return;
    if (old.values[moved.$1] != widget.values[moved.$1]) {
      _moved = null;
    } else if (old.busy == moved.$1 && widget.busy == null) {
      // The new value comes a moment after the answer. None: it failed.
      _giveUp?.cancel();
      _giveUp = Timer(const Duration(seconds: 1), () {
        if (mounted) setState(() => _moved = null);
      });
    }
  }

  @override
  void dispose() {
    _giveUp?.cancel();
    super.dispose();
  }

  double _sliderAt(String id) {
    if (_moved case (final m, final t) when m == id) return t;
    final item = widget.menu.item(id);
    final value = widget.values[id];
    if (item == null || value == null || item.values.length < 2) return 0;
    final (low, high) = (item.values.first, item.values.last);
    return high == low ? 0 : ((value - low) / (high - low)).clamp(0, 1);
  }

  MenuItem? _itemOf(MenuSpot s) =>
      s.item == null ? null : widget.menu.item(s.item!);

  /// The spot meant by a touch at [at] (menu pixels): the smallest one
  /// there, else the nearest within [slack].
  MenuSpot? _spotAt(MenuPage page, Offset at, double slack) {
    MenuSpot? best;
    var bestAway = double.infinity, bestSize = double.infinity;
    for (final s in page.spots) {
      if (s.page == null && _itemOf(s) == null) continue;
      final r = s.at;
      final dx = math.max(0, math.max(r.x - at.dx, at.dx - r.x - r.w));
      final dy = math.max(0, math.max(r.y - at.dy, at.dy - r.y - r.h));
      final away = math.sqrt(dx * dx + dy * dy);
      final size = r.w * r.h;
      if (away > slack) continue;
      if (away < bestAway || away == bestAway && size < bestSize) {
        (best, bestAway, bestSize) = (s, away, size);
      }
    }
    return best;
  }

  void _point(MenuSpot? spot) {
    if (!identical(spot, _pointed)) setState(() => _pointed = spot);
  }

  /// Names [spot], and takes hold of it if it is a slider.
  void _hold(MenuSpot? spot) => setState(() {
    _touched = spot;
    _sliding = spot != null && _can && _isSlider(spot) ? spot : null;
  });

  bool _isSlider(MenuSpot s) => _itemOf(s)?.kind == MenuItemKind.slider;

  bool get _can => widget.onSet != null && widget.busy == null;

  void _use(MenuSpot spot) {
    if (spot.page case final page?) {
      setState(() {
        _page = page;
        _pointed = _touched = null;
      });
      return;
    }
    final item = _itemOf(spot);
    if (item == null || !_can || item.kind == MenuItemKind.slider) return;
    widget.onSet!(
      item,
      item.kind == MenuItemKind.action
          ? null
          : item.after(widget.values[item.id]),
    );
  }

  void _slide(MenuSpot spot, double x) {
    _giveUp?.cancel();
    setState(
      () => _moved = (
        spot.item!,
        ((x - spot.at.x) / math.max(1, spot.at.w)).clamp(0, 1).toDouble(),
      ),
    );
  }

  void _letGo() {
    final moved = _moved;
    final item = moved == null ? null : widget.menu.item(moved.$1);
    _sliding = null;
    if (item == null || widget.onSet == null) return;
    final i = (moved!.$2 * (item.values.length - 1)).round();
    widget.onSet!(item, item.values[i]);
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final page = view.pages[_page.clamp(0, view.pages.length - 1)];
    return LayoutBuilder(
      builder: (context, box) {
        // A tall menu must not fill more than the screen.
        final scale = math.min(
          box.maxWidth / view.width,
          math.max(240, MediaQuery.sizeOf(context).height * 0.8) / view.height,
        );
        final density = MediaQuery.devicePixelRatioOf(context);
        Offset menuPoint(Offset p) => p / scale;
        MenuSpot? spotAt(Offset p) => _spotAt(page, menuPoint(p), 14 / scale);
        void slide(Offset p) {
          if (_sliding case final s?) _slide(s, menuPoint(p).dx);
        }

        Positioned put(MenuRect r, Widget child, {Key? key}) => Positioned(
          key: key,
          left: r.x * scale,
          top: r.y * scale,
          width: r.w * scale,
          height: r.h * scale,
          child: child,
        );

        final picture = Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: view.width * scale,
              height: view.height * scale,
              child: Stack(
                children: [
                  // Menus are drawn over the game: something dark.
                  const Positioned.fill(
                    child: ColoredBox(color: Color(0xFF2B2733)),
                  ),
                  for (final (i, p) in page.pictures.indexed)
                    put(
                      p.slider == null ? p.at : p.placeAt(_sliderAt(p.slider!)),
                      key: ValueKey('$_page.$i.${p.texture}'),
                      _picture(p, scale * density),
                    ),
                  if (widget.busy case final busy?)
                    for (final s in page.spots)
                      if (s.item == busy && _moved?.$1 != busy)
                        put(
                          s.at,
                          const ColoredBox(
                            color: Color(0x66000000),
                            child: Center(
                              child: SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                  Positioned.fill(
                    child: MouseRegion(
                      cursor: _pointed == null
                          ? MouseCursor.defer
                          : SystemMouseCursors.click,
                      onHover: (e) => _point(spotAt(e.localPosition)),
                      onExit: (_) => setState(() => _pointed = _touched = null),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        // A drag is about what was touched first.
                        dragStartBehavior: DragStartBehavior.down,
                        onTapUp: (d) {
                          final at = menuPoint(d.localPosition);
                          final spot = spotAt(d.localPosition);
                          setState(() => _touched = spot);
                          if (spot == null) return;
                          if (_isSlider(spot)) {
                            if (!_can) return;
                            _slide(spot, at.dx);
                            _letGo();
                          } else {
                            _use(spot);
                          }
                        },
                        onHorizontalDragStart: (d) =>
                            _hold(spotAt(d.localPosition)),
                        onHorizontalDragUpdate: (d) => slide(d.localPosition),
                        onHorizontalDragEnd: (_) {
                          if (_sliding != null) _letGo();
                        },
                        // Names things without using them. A slider held
                        // first can still be moved.
                        onLongPressStart: (d) => _hold(spotAt(d.localPosition)),
                        onLongPressMoveUpdate: (d) {
                          if (_sliding != null) {
                            slide(d.localPosition);
                          } else {
                            final spot = spotAt(d.localPosition);
                            if (!identical(spot, _touched)) {
                              setState(() => _touched = spot);
                            }
                          }
                        },
                        onLongPressEnd: (_) {
                          final moved = _moved?.$1 == _sliding?.item;
                          if (_sliding != null && moved) _letGo();
                          _sliding = null;
                        },
                      ),
                    ),
                  ),
                  for (final s in page.spots) put(s.at, _semantics(s)),
                ],
              ),
            ),
          ),
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [_nameLine(), const SizedBox(height: 8), picture],
        );
      },
    );
  }

  /// What the spot in question is and is set to. Always one line high, so
  /// the menu stays where it is.
  Widget _nameLine() {
    final theme = Theme.of(context);
    final c = MoeColors.of(context);
    final spot = _sliding ?? _pointed ?? _touched;
    final item = spot == null ? null : _itemOf(spot);
    var value = item == null ? null : widget.values[item.id];
    if (_moved case (final id, final t) when id == item?.id) {
      value = item!.values[(t * (item.values.length - 1)).round()];
    }
    final name =
        item?.label ??
        switch (spot?.page) {
          final page? => 'Page ${page + 1}',
          null => null,
        };
    final state = item?.stateText(value);
    final touch = switch (theme.platform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };
    final quiet = TextStyle(color: c.sub);
    // Screen readers get the names from the menu itself.
    return ExcludeSemantics(
      child: Text.rich(
        TextSpan(
          children: name == null
              ? [
                  TextSpan(
                    text: touch
                        ? 'Hold an item to see its name'
                        : 'Point at an item to see its name',
                    style: quiet,
                  ),
                ]
              : [
                  TextSpan(
                    text: name,
                    style: TextStyle(
                      color: c.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (state != null)
                    TextSpan(text: '  ·  $state', style: quiet),
                ],
        ),
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium,
      ),
    );
  }

  Widget _picture(MenuViewPicture p, double scale) {
    // Asked in a few sizes only, so a small change of the window loads
    // nothing again.
    final wide = math.max(p.at.w, p.end?.w ?? 0) * scale;
    final pixels = [
      64,
      128,
      256,
      512,
    ].firstWhere((w) => w >= wide, orElse: () => 1024);
    Widget child = widget.picture(p.texture, pixels);
    if (p.flipX || p.flipY) {
      child = Transform.flip(flipX: p.flipX, flipY: p.flipY, child: child);
    }
    if (p.opacity < 1) child = Opacity(opacity: p.opacity, child: child);
    return ExcludeSemantics(child: child);
  }

  /// What a screen reader finds there. Nothing in it can be touched, so
  /// touches go to the menu itself.
  Widget _semantics(MenuSpot s) {
    final item = _itemOf(s);
    if (item == null && s.page == null) return const SizedBox.shrink();
    if (item == null) {
      return Semantics(
        button: true,
        label: 'Page ${s.page! + 1}',
        onTap: () => _use(s),
      );
    }
    final value = widget.values[item.id];
    final on = item.isOn(value);
    if (item.kind == MenuItemKind.slider) {
      final last = item.values.length - 1;
      final at = item.indexOf(value).clamp(0, last);
      String percent(int i) => '${(i / last * 100).round()}%';
      void step(int by) => widget.onSet!(item, item.values[at + by]);
      return Semantics(
        slider: true,
        enabled: _can,
        label: item.label,
        value: percent(at),
        increasedValue: at < last ? percent(at + 1) : null,
        decreasedValue: at > 0 ? percent(at - 1) : null,
        onIncrease: _can && at < last ? () => step(1) : null,
        onDecrease: _can && at > 0 ? () => step(-1) : null,
      );
    }
    return Semantics(
      button: true,
      enabled: _can,
      label: item.label,
      toggled: item.isSwitch ? on : null,
      value: item.isSwitch || item.kind == MenuItemKind.action
          ? null
          : '${item.indexOf(value) + 1} of ${item.values.length}',
      onTap: _can ? () => _use(s) : null,
    );
  }
}
