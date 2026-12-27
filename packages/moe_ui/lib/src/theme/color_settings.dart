import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../icons/moe_icon.dart';
import '../icons/moe_icons.dart';

import 'package:moe_core/moe_core.dart';

import 'moe_colors.dart';
import 'moe_theme.dart';

/// Lets the user change the colors: dark or light, the background, and an
/// accent per game. The same panel in both apps; it changes nothing by
/// itself, [onChanged] gets every new choice.
class ColorSettings extends StatefulWidget {
  const ColorSettings({
    super.key,
    required this.choice,
    required this.onChanged,
    required this.games,
    this.gameId,
  });

  final ThemeChoice choice;
  final ValueChanged<ThemeChoice> onChanged;
  final List<GameDefinition> games;

  /// The game whose accent shows first (the one on screen).
  final String? gameId;

  static const accents = {
    'Pink': 0xEC4899,
    'Coral': 0xF2715A,
    'Amber': 0xE9A820,
    'Green': 0x3FB57F,
    'Sky': 0x3F9BF0,
    'Violet': 0x9B7BF5,
  };

  @override
  State<ColorSettings> createState() => _ColorSettingsState();
}

class _ColorSettingsState extends State<ColorSettings> {
  late String? _gameId = widget.gameId;

  /// What "Use default colors" replaced, until something else changes.
  ThemeChoice? _undo;

  GameDefinition? get _game =>
      widget.games.where((g) => g.id == _gameId).firstOrNull ??
      widget.games.firstOrNull;

  void _change(ThemeChoice next) {
    setState(() => _undo = null);
    widget.onChanged(next);
  }

  void _reset() {
    setState(() => _undo = widget.choice);
    widget.onChanged(const ThemeChoice());
  }

  Future<void> _pickOwn(GameDefinition game, int now) async {
    final rgb = await showDialog<int>(
      context: context,
      builder: (_) => _PickColorDialog(start: now),
    );
    if (rgb != null && mounted) {
      _change(widget.choice.withAccent(game.id, rgb));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = MoeColors.of(context);
    final choice = widget.choice;
    final game = _game;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(text, style: theme.textTheme.titleSmall),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SegmentedButton<ThemeShade>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: ThemeShade.dark, label: Text('Dark')),
            ButtonSegment(value: ThemeShade.light, label: Text('Light')),
            ButtonSegment(
              value: ThemeShade.system,
              label: Text('Match device'),
            ),
          ],
          selected: {choice.shade},
          onSelectionChanged: (s) => _change(choice.copyWith(shade: s.single)),
        ),
        if (game != null) ...[
          heading('Accent for ${game.name}'),
          if (widget.games.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final g in widget.games)
                    ChoiceChip(
                      tooltip: g.name,
                      showCheckmark: false,
                      avatar: DecoratedBox(
                        decoration: BoxDecoration(
                          color: choice.colors(c.brightness, g).accent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const SizedBox.square(dimension: 18),
                      ),
                      label: Text(g.short),
                      selected: g.id == game.id,
                      onSelected: (_) => setState(() => _gameId = g.id),
                    ),
                ],
              ),
            ),
          ..._accents(theme, c, game),
        ],
        heading('Background'),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Row(
            children: [
              for (final t in BackgroundTint.values)
                Expanded(
                  child: _TintButton(
                    tint: t,
                    selected: t == choice.tint,
                    onTap: () => _change(choice.copyWith(tint: t)),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_undo case final before?)
          TextButton.icon(
            onPressed: () => _change(before),
            icon: const MoeIcon(MoeIcons.undo, size: 18),
            label: const Text('Undo: bring my colors back'),
          )
        else
          TextButton(
            onPressed: choice == const ThemeChoice() ? null : _reset,
            child: const Text('Use default colors'),
          ),
      ],
    );
  }

  List<Widget> _accents(ThemeData theme, MoeColors c, GameDefinition game) {
    final chosen = widget.choice.accentFor(game.id, game.accent);
    final own = !ColorSettings.accents.containsValue(chosen);
    final raw = widget.choice.accentOf(game);
    final shown = widget.choice.colors(c.brightness, game).accent;
    return [
      Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final MapEntry(key: name, value: rgb)
              in ColorSettings.accents.entries)
            _Swatch(
              name: name,
              color: Color(0xFF000000 | rgb),
              selected: rgb == chosen,
              onTap: () => _change(widget.choice.withAccent(game.id, rgb)),
            ),
          OutlinedButton.icon(
            onPressed: () => _pickOwn(game, chosen),
            style: own
                ? OutlinedButton.styleFrom(
                    side: BorderSide(color: c.text, width: 2),
                  )
                : null,
            icon: own
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: raw,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const SizedBox.square(dimension: 18),
                  )
                : const MoeIcon(MoeIcons.palette, size: 18),
            label: const Text('Your own…'),
          ),
        ],
      ),
      if (shown != raw)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            'Shown a little '
            '${shown.computeLuminance() > raw.computeLuminance() ? 'lighter' : 'darker'} '
            'here, so it stands out from the background.',
            style: theme.textTheme.bodySmall?.copyWith(color: c.sub),
          ),
        ),
    ];
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.name,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: name,
        child: Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: selected
                ? BorderSide(color: c.text, width: 2)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox.square(
              dimension: 48,
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: selected
                      ? const MoeIcon(
                          MoeIcons.check,
                          size: 20,
                          color: Colors.black,
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small picture of the app in [tint].
class _TintButton extends StatelessWidget {
  const _TintButton({
    required this.tint,
    required this.selected,
    required this.onTap,
  });

  final BackgroundTint tint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    final look = MoeColors.from(brightness: c.brightness, tint: tint);
    final name = switch (tint) {
      BackgroundTint.ink => 'Ink',
      BackgroundTint.graphite => 'Graphite',
      BackgroundTint.plum => 'Plum',
      BackgroundTint.forest => 'Forest',
      BackgroundTint.cocoa => 'Cocoa',
    };
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            children: [
              Container(
                height: 52,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: look.bg,
                  borderRadius: BorderRadius.circular(12),
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selected ? c.text : c.line,
                    width: 2,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: ColoredBox(
                        color: look.rail,
                        child: const SizedBox.expand(),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: FractionallySizedBox(
                        widthFactor: 0.6,
                        heightFactor: 0.46,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: look.raised,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: selected ? c.text : c.sub),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Any color, by sliders or by its code. Pops with `0xRRGGBB`.
class _PickColorDialog extends StatefulWidget {
  const _PickColorDialog({required this.start});

  final int start;

  @override
  State<_PickColorDialog> createState() => _PickColorDialogState();
}

class _PickColorDialogState extends State<_PickColorDialog> {
  late HSVColor _hsv = HSVColor.fromColor(Color(0xFF000000 | widget.start));
  late final _code = TextEditingController(
    text: ThemeChoice.formatRgb(widget.start),
  );
  late int _rgb = widget.start;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _slide(HSVColor next) => setState(() {
    _hsv = next;
    _rgb = next.toColor().toARGB32() & 0xFFFFFF;
    _code.text = ThemeChoice.formatRgb(_rgb);
  });

  void _type(String text) => setState(() {
    final rgb = ThemeChoice.parseRgb(text);
    if (rgb == null) return;
    _rgb = rgb;
    _hsv = HSVColor.fromColor(Color(0xFF000000 | rgb));
  });

  @override
  Widget build(BuildContext context) {
    final bad = ThemeChoice.parseRgb(_code.text) == null;
    Widget slider(
      String label,
      double value,
      double max,
      ValueChanged<double> onChanged,
    ) => Row(
      children: [
        SizedBox(width: 84, child: Text(label)),
        Expanded(
          child: Slider(
            value: value,
            max: max,
            onChanged: onChanged,
            semanticFormatterCallback: (v) =>
                max == 360 ? '${v.round()}°' : '${(v * 100).round()}%',
          ),
        ),
      ],
    );

    return AlertDialog(
      scrollable: true,
      title: const Text('Your own color'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: Color(0xFF000000 | _rgb),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const SizedBox(height: 56, width: double.infinity),
            ),
            const SizedBox(height: 12),
            slider('Hue', _hsv.hue, 360, (v) => _slide(_hsv.withHue(v))),
            slider(
              'Strength',
              _hsv.saturation,
              1,
              (v) => _slide(_hsv.withSaturation(v)),
            ),
            slider(
              'Brightness',
              _hsv.value,
              1,
              (v) => _slide(_hsv.withValue(v)),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _code,
              onChanged: _type,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[#0-9a-fA-F]')),
                LengthLimitingTextInputFormatter(7),
              ],
              decoration: InputDecoration(
                labelText: 'Color code',
                border: const OutlineInputBorder(),
                errorText: bad ? 'Six digits or letters A to F' : null,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: bad ? null : () => Navigator.pop(context, _rgb),
          child: const Text('Use this color'),
        ),
      ],
    );
  }
}
