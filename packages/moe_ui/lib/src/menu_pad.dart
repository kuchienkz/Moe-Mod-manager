import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';

import 'icons/moe_icon.dart';
import 'icons/moe_icons.dart';
import 'key_row.dart';
import 'theme/moe_colors.dart';

/// The menu a mod draws in the game, as part of the app: its sections with
/// a tile for every button and a slider for every slider. Or, with
/// [inGame], as the mod draws it; the last choice stays for the next mod.
class MenuPad extends StatefulWidget {
  const MenuPad({
    super.key,
    required this.menu,
    required this.values,
    required this.note,
    required this.onSet,
    required this.picture,
    this.busy,
    this.inGame,
  });

  final ModMenu menu;

  /// What the items are set to ([MenuItem.id] to value).
  final Map<String, double> values;

  /// Says when it works.
  final String note;

  /// Puts an item on a value (null: uses an action once). Null: nothing can
  /// be changed now.
  final void Function(MenuItem item, double? value)? onSet;

  /// The mod's own picture of an item with [MenuItem.hasIcon].
  final Widget Function(MenuItem item) picture;

  /// The item a change is on its way for ([MenuItem.id]).
  final String? busy;

  /// The menu as it looks in the game (`MenuCanvas`), where that is known.
  final WidgetBuilder? inGame;

  @override
  State<MenuPad> createState() => _MenuPadState();
}

class _MenuPadState extends State<MenuPad> {
  static bool _asInGame = false;

  ModMenu get menu => widget.menu;
  Map<String, double> get values => widget.values;
  String? get busy => widget.busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = MoeColors.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(color: c.sub);
    final set = busy == null ? widget.onSet : null;
    final inGame = widget.inGame;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(widget.note, style: quiet)),
            if (menu.openLabel case final key?) ...[
              const SizedBox(width: 12),
              Semantics(
                label: 'Opens with $key in the game',
                excludeSemantics: true,
                child: Tooltip(
                  message: 'Opens it in the game',
                  child: KeyCap(key),
                ),
              ),
            ],
            if (inGame != null) ...[
              const SizedBox(width: 12),
              _ViewSwitch(
                asInGame: _asInGame,
                onPick: (v) => setState(() => _asInGame = v),
              ),
            ],
          ],
        ),
        if (inGame != null && _asInGame) ...[
          const SizedBox(height: 14),
          inGame(context),
        ] else
          for (final s in menu.sections) ...[
            const SizedBox(height: 14),
            if (s.title case final title?) ...[
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: theme.textTheme.labelLarge?.copyWith(color: c.sub),
                ),
              ),
              const SizedBox(height: 8),
            ],
            ..._section(s, set),
          ],
      ],
    );
  }

  List<Widget> _section(
    MenuSection section,
    void Function(MenuItem item, double? value)? set,
  ) {
    final out = <Widget>[];
    var tiles = <Widget>[];
    void flush() {
      if (tiles.isEmpty) return;
      out.add(Wrap(spacing: 8, runSpacing: 10, children: tiles));
      tiles = [];
    }

    for (final item in section.rows.expand((r) => r)) {
      if (item.kind == MenuItemKind.slider) {
        flush();
        out.add(
          _SliderRow(
            key: ValueKey(item.id),
            item: item,
            value: values[item.id],
            busy: busy == item.id,
            picture: item.hasIcon ? widget.picture(item) : null,
            onSet: set == null ? null : (v) => set(item, v),
          ),
        );
      } else {
        tiles.add(
          _Tile(
            key: ValueKey(item.id),
            item: item,
            value: values[item.id],
            busy: busy == item.id,
            picture: item.hasIcon ? widget.picture(item) : null,
            onTap: set == null
                ? null
                : () => set(
                    item,
                    item.kind == MenuItemKind.action
                        ? null
                        : item.after(values[item.id]),
                  ),
          ),
        );
      }
    }
    flush();
    return out;
  }
}

/// Tiles, or the menu as it looks in the game.
class _ViewSwitch extends StatelessWidget {
  const _ViewSwitch({required this.asInGame, required this.onPick});

  final bool asInGame;
  final ValueChanged<bool> onPick;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    Widget button(bool value, String label, MoeIconData icon) {
      final open = asInGame == value;
      return Semantics(
        selected: open,
        child: IconButton(
          tooltip: label,
          onPressed: () => onPick(value),
          style: IconButton.styleFrom(
            backgroundColor: open ? c.raised : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            fixedSize: const Size.square(40),
          ),
          icon: MoeIcon(
            icon,
            size: 20,
            color: open ? c.text : c.sub,
            lit: open,
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: c.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(false, 'Tiles', MoeIcons.all),
          button(true, 'As in the game', MoeIcons.game),
        ],
      ),
    );
  }
}

/// Mods draw their pictures white on see-through, for the game's dark
/// scenes: they need a dark ground in the light theme too.
const _ground = Color(0xFF2B2733);
const _onGround = Color(0xFFF3EFF7);

class _Busy extends StatelessWidget {
  const _Busy({this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) => Center(
    child: SizedBox.square(
      dimension: 20,
      child: CircularProgressIndicator(strokeWidth: 2, color: color),
    ),
  );
}

/// A button of the menu: a click puts it on its next value.
class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.item,
    required this.value,
    required this.busy,
    required this.picture,
    required this.onTap,
  });

  static const width = 68.0;

  final MenuItem item;
  final double? value;
  final bool busy;
  final Widget? picture;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = MoeColors.of(context);
    final on = item.isOn(value);
    final state = item.stateText(value);
    final small = theme.textTheme.labelSmall;
    return Semantics(
      button: true,
      enabled: onTap != null,
      toggled: item.isSwitch ? on : null,
      label: item.label,
      value: item.isSwitch ? null : state,
      excludeSemantics: true,
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: Column(
          children: [
            Material(
              color: _ground,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: on ?? false ? c.accent : c.line,
                  width: on ?? false ? 3 : 1,
                ),
              ),
              child: InkWell(
                onTap: onTap,
                child: SizedBox.square(
                  dimension: 64,
                  child: busy
                      ? const _Busy(color: _onGround)
                      : Opacity(
                          opacity: on == false ? 0.45 : 1,
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child:
                                picture ??
                                Center(
                                  child: Text(
                                    _initials(item.label),
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(color: _onGround),
                                  ),
                                ),
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              item.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: small?.copyWith(color: c.text),
            ),
            if (state != null)
              Text(state, style: small?.copyWith(color: c.sub)),
          ],
        ),
      ),
    );
  }

  static String _initials(String label) => [
    for (final w in label.split(' ').where((w) => w.isNotEmpty).take(2))
      w.characters.first.toUpperCase(),
  ].join();
}

/// A slider of the menu. The game is told when it is let go.
class _SliderRow extends StatefulWidget {
  const _SliderRow({
    super.key,
    required this.item,
    required this.value,
    required this.busy,
    required this.picture,
    required this.onSet,
  });

  final MenuItem item;
  final double? value;
  final bool busy;
  final Widget? picture;
  final ValueChanged<double>? onSet;

  @override
  State<_SliderRow> createState() => _SliderRowState();
}

class _SliderRowState extends State<_SliderRow> {
  /// The stop it was moved to, until the game has it.
  int? _moved;

  @override
  void didUpdateWidget(_SliderRow old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      _moved = null;
    } else if (old.busy && !widget.busy) {
      // The new value comes a moment after the answer. None: it failed.
      _giveUp?.cancel();
      _giveUp = Timer(const Duration(seconds: 1), () {
        if (mounted) setState(() => _moved = null);
      });
    }
  }

  Timer? _giveUp;

  @override
  void dispose() {
    _giveUp?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = MoeColors.of(context);
    final item = widget.item;
    final last = item.values.length - 1;
    if (last < 1) return const SizedBox.shrink();
    final at = _moved ?? item.indexOf(widget.value).clamp(0, last);
    String percent(num i) => '${(i / last * 100).round()}%';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          if (widget.picture case final picture?) ...[
            ExcludeSemantics(
              child: Container(
                width: 44,
                height: 44,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: _ground,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: picture,
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ExcludeSemantics(
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (widget.busy)
                        const Padding(
                          padding: EdgeInsets.only(right: 8),
                          child: SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      Text(
                        percent(at),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: c.sub,
                        ),
                      ),
                    ],
                  ),
                ),
                MergeSemantics(
                  child: Semantics(
                    label: item.label,
                    child: Slider(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                      value: at.toDouble(),
                      max: last.toDouble(),
                      divisions: last,
                      semanticFormatterCallback: percent,
                      onChanged: widget.onSet == null
                          ? null
                          : (v) {
                              _giveUp?.cancel();
                              setState(() => _moved = v.round());
                            },
                      onChangeEnd: (v) =>
                          widget.onSet?.call(item.values[v.round()]),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
