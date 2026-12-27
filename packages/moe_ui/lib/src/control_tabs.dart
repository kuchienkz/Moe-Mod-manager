import 'package:material_ui/material_ui.dart';

import 'icons/moe_icon.dart';
import 'icons/moe_icons.dart';
import 'theme/moe_colors.dart';

/// The ways to change a mod in the game.
enum ControlTab {
  /// The menu the mod draws in the game.
  menu('Menu', MoeIcons.menu),

  /// Its keys, as the app makes sense of them.
  hotkeys('Hotkeys', MoeIcons.checklist),

  /// Every key, as the mod has them.
  raw('Raw', MoeIcons.script);

  const ControlTab(this.label, this.icon);

  final String label;
  final MoeIconData icon;
}

/// The controls of a mod in tabs. Only the tab that is open says its name.
/// The one last picked stays for the next mod, if that mod has it.
class ControlTabs extends StatefulWidget {
  const ControlTabs({super.key, required this.tabs});

  /// What each tab shows; a mod without a menu has no [ControlTab.menu].
  final Map<ControlTab, WidgetBuilder> tabs;

  @override
  State<ControlTabs> createState() => _ControlTabsState();
}

class _ControlTabsState extends State<ControlTabs> {
  static ControlTab? _picked;

  @override
  Widget build(BuildContext context) {
    final here = [
      for (final t in ControlTab.values)
        if (widget.tabs.containsKey(t)) t,
    ];
    if (here.isEmpty) return const SizedBox.shrink();
    final open = here.contains(_picked) ? _picked! : here.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Bar(
          tabs: here,
          open: open,
          onPick: (t) => setState(() => _picked = t),
        ),
        const SizedBox(height: 14),
        KeyedSubtree(key: ValueKey(open), child: widget.tabs[open]!(context)),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.tabs, required this.open, required this.onPick});

  final List<ControlTab> tabs;
  final ControlTab open;
  final ValueChanged<ControlTab> onPick;

  static const _closed = 64.0;
  static const _gap = 4.0;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth - (_closed + _gap) * (tabs.length - 1);
            return Row(
              children: [
                for (final (i, t) in tabs.indexed) ...[
                  if (i > 0) const SizedBox(width: _gap),
                  AnimatedContainer(
                    duration: Duration(milliseconds: still ? 0 : 220),
                    curve: Curves.easeOutCubic,
                    width: t == open ? wide : _closed,
                    height: 48,
                    child: _TabButton(
                      tab: t,
                      open: t == open,
                      onTap: () => onPick(t),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.tab,
    required this.open,
    required this.onTap,
  });

  final ControlTab tab;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    final color = open ? c.text : c.sub;
    final button = Semantics(
      button: true,
      selected: open,
      label: tab.label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: open ? c.raised : Colors.transparent,
        borderRadius: BorderRadius.circular(13),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              MoeIcon(tab.icon, size: 24, color: color, lit: open),
              if (open)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      tab.label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.fade,
                      style: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(color: color),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return open
        ? button
        : Tooltip(
            message: tab.label,
            excludeFromSemantics: true,
            child: button,
          );
  }
}
