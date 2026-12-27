import 'package:material_ui/material_ui.dart';

import 'icons/moe_icon.dart';
import 'icons/moe_icons.dart';

import 'theme/moe_colors.dart';

/// One place to go: an icon over its name. The PC stacks them in its left
/// rail, the phone puts them in a row at the bottom.
class NavButton extends StatelessWidget {
  const NavButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge = 0,
    this.working = false,
  });

  final MoeIconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// A number on the icon; 0: none.
  final int badge;

  /// Something is going on there: the icon moves.
  final bool working;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    final color = selected ? c.text : c.sub;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? c.raised : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 60),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Badge(
                    isLabelVisible: badge > 0,
                    label: Text('$badge'),
                    child: MoeIcon(
                      icon,
                      size: 24,
                      color: color,
                      lit: selected || working,
                      loop: working,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium
                        ?.copyWith(color: color),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
