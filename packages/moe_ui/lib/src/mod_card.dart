import 'package:material_ui/material_ui.dart';

import 'icons/moe_icon.dart';
import 'icons/moe_icons.dart';

import 'named_text.dart';
import 'theme/moe_colors.dart';

/// One mod in a grid, the same in both apps: its picture, name, a line of
/// facts and its switch. A tap opens the mod; only the switch turns it on
/// or off.
class ModCard extends StatelessWidget {
  const ModCard({
    super.key,
    required this.name,
    required this.facts,
    required this.enabled,
    required this.active,
    required this.onOpen,
    required this.onToggle,
    this.characterId,
    this.picture,
    this.selected = false,
    this.clash,
    this.hasUpdate = false,
    this.waiting = false,
    this.busy = false,
    this.folderOff = false,
    this.path,
    this.onMenu,
  });

  /// Size of a card in a grid, for both apps.
  static const gridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: 220,
    mainAxisSpacing: 12,
    crossAxisSpacing: 12,
    childAspectRatio: 0.7,
  );

  final String name;

  /// The small line under the name ([modFacts]).
  final String facts;
  final String? characterId;

  /// Null: it has none.
  final Widget? picture;

  /// The switch.
  final bool enabled;

  /// Really on in the game: also its folder is. Off mods are dimmed.
  final bool active;

  /// Open next to the grid (PC).
  final bool selected;

  /// What it conflicts with, or null.
  final String? clash;

  /// Its mod page has a newer version.
  final bool hasUpdate;

  /// A change waits until the PC is back.
  final bool waiting;

  /// A change is on its way.
  final bool busy;

  /// The folder it is in is off, so the switch alone does not help.
  final bool folderOff;

  /// Shown when the pointer rests on the name.
  final String? path;

  final VoidCallback onOpen;

  /// Null: it cannot be changed now.
  final ValueChanged<bool>? onToggle;

  /// Right-click, with its global position.
  final ValueChanged<Offset>? onMenu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = MoeColors.of(context);
    final picture = ColoredBox(
      color: c.raised,
      child: this.picture ?? MoeIcon(MoeIcons.picture, size: 40, color: c.sub),
    );
    Widget title = NamedText(
      name,
      characterId: characterId,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleSmall?.copyWith(
        color: active ? c.text : c.sub,
      ),
    );
    if (path case final path?) title = Tooltip(message: path, child: title);

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected
              ? c.text
              : active
              ? c.accent
              : c.line,
          width: 2,
        ),
      ),
      child: Semantics(
        selected: selected,
        child: InkWell(
          onTap: onOpen,
          onSecondaryTapUp: onMenu == null
              ? null
              : (d) => onMenu!(d.globalPosition),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (active)
                      picture
                    else
                      ColorFiltered(colorFilter: _off, child: picture),
                    Positioned(
                      left: 8,
                      top: 8,
                      right: 8,
                      child: _Badges(
                        name: name,
                        clash: clash,
                        waiting: waiting,
                        hasUpdate: hasUpdate,
                      ),
                    ),
                  ],
                ),
              ),
              // The name has the whole width: real ones are long.
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: title,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 6, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: NamedText(
                        facts,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: c.sub,
                        ),
                      ),
                    ),
                    if (busy)
                      const Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ModSwitch(
                      name: name,
                      enabled: enabled,
                      folderOff: folderOff,
                      onToggle: onToggle,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Less color and 70% strength, in one step (cheaper than two layers).
  static const _off = ColorFilter.matrix(<double>[
    0.52756, 0.42912, 0.04332, 0, 0, //
    0.12756, 0.82912, 0.04332, 0, 0,
    0.12756, 0.42912, 0.44332, 0, 0,
    0, 0, 0, 0.7, 0,
  ]);
}

/// What a [ModCard] says over its picture.
class _Badges extends StatefulWidget {
  const _Badges({
    required this.name,
    required this.clash,
    required this.waiting,
    required this.hasUpdate,
  });

  final String name;
  final String? clash;
  final bool waiting, hasUpdate;

  @override
  State<_Badges> createState() => _BadgesState();
}

class _BadgesState extends State<_Badges> {
  /// The conflict came up while this card was showing. Scrolling to a card
  /// that already had one plays nothing.
  bool _newClash = false;

  @override
  void didUpdateWidget(_Badges old) {
    super.didUpdateWidget(old);
    if (widget.name != old.name || widget.clash == null) {
      _newClash = false;
    } else if (old.clash == null) {
      _newClash = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        if (widget.clash case final clash?)
          _Badge(
            icon: MoeIcons.conflict,
            text: 'Conflict',
            color: c.warn,
            tip: clash,
            play: _newClash,
          ),
        if (widget.waiting)
          _Badge(
            icon: MoeIcons.waiting,
            text: 'Waiting',
            color: c.info,
            tip: 'Changes when the PC is back.',
          ),
        if (widget.hasUpdate)
          _Badge(
            icon: MoeIcons.update,
            text: 'Update',
            color: c.info,
            tip: 'Its mod page has a newer version.',
          ),
      ],
    );
  }
}

/// A mod's switch, named after the mod for screen readers.
class ModSwitch extends StatelessWidget {
  const ModSwitch({
    super.key,
    required this.name,
    required this.enabled,
    required this.onToggle,
    this.folderOff = false,
  });

  final String name;
  final bool enabled;
  final bool folderOff;
  final ValueChanged<bool>? onToggle;

  @override
  Widget build(BuildContext context) {
    final control = MergeSemantics(
      child: Semantics(
        label: name,
        child: Switch(value: enabled, onChanged: onToggle),
      ),
    );
    return folderOff
        ? Tooltip(
            message: 'Its folder is off, so the game skips it.',
            child: control,
          )
        : control;
  }
}

/// The small line of a [ModCard]: `Ellen · folder off · 3 keys`. Without
/// any of these, the last part of [folder]: a card has no room for a path.
String modFacts({
  String? character,
  bool folderOff = false,
  int keys = 0,
  String? folder,
}) {
  final parts = [
    ?character,
    if (folderOff) 'folder off',
    if (keys > 0) keys == 1 ? '1 key' : '$keys keys',
  ];
  return parts.isEmpty
      ? folder?.split('/').last ?? 'Mods folder'
      : parts.join(' · ');
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.icon,
    required this.text,
    required this.color,
    required this.tip,
    this.play = false,
  });

  final MoeIconData icon;
  final String text;
  final Color color;
  final String tip;

  /// The icon plays once: this is news.
  final bool play;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: MoeColors.of(context).bg,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(7, 4, 10, 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MoeIcon(icon, size: 16, color: color, play: play),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: color, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
