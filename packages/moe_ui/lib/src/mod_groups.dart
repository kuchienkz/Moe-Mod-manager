import 'package:material_ui/material_ui.dart';

import 'icons/moe_icon.dart';
import 'icons/moe_icons.dart';

import 'named_text.dart';
import 'theme/moe_colors.dart';

/// Mods that belong together: one character's, or one folder's.
final class ModGroup {
  const ModGroup({
    required this.id,
    required this.title,
    required this.on,
    required this.total,
    this.picture,
  });

  final String id;
  final String title;

  /// Mods that are on, of [total].
  final int on;
  final int total;

  /// A small picture of one of them.
  final WidgetBuilder? picture;
}

/// Pick a group from a list, with "All" on top (PC).
class GroupList extends StatelessWidget {
  const GroupList({
    super.key,
    required this.groups,
    required this.selected,
    required this.onChanged,
    required this.on,
    required this.total,
  });

  final List<ModGroup> groups;

  /// Null: all.
  final String? selected;
  final ValueChanged<String?> onChanged;

  /// Of all mods.
  final int on;
  final int total;

  @override
  Widget build(BuildContext context) => ListView.builder(
    padding: const EdgeInsets.only(bottom: 8),
    itemExtent: 58,
    itemCount: groups.length + 1,
    itemBuilder: (context, i) {
      if (i == 0) {
        return _Row(
          title: 'All',
          count: '$on/$total',
          selected: selected == null,
          onTap: () => onChanged(null),
        );
      }
      final g = groups[i - 1];
      return _Row(
        key: ValueKey(g.id),
        title: g.title,
        count: '${g.on}/${g.total}',
        picture: g.picture ?? _noPicture,
        selected: selected == g.id,
        onTap: () => onChanged(g.id),
      );
    },
  );
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.title,
    required this.count,
    required this.selected,
    required this.onTap,
    this.picture,
  });

  final String title;
  final String count;
  final bool selected;
  final VoidCallback onTap;
  final WidgetBuilder? picture;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: MergeSemantics(
        child: Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: selected ? c.raised : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    _Thumb(size: 40, radius: 10, picture: picture),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall?.copyWith(
                          color: selected ? c.text : c.sub,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      count,
                      semanticsLabel: count.replaceFirst('/', ' of '),
                      style: text.bodySmall?.copyWith(
                        color: c.sub,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pick a group from a row that scrolls sideways (phone, narrow windows).
class GroupStrip extends StatelessWidget {
  const GroupStrip({
    super.key,
    required this.groups,
    required this.selected,
    required this.onChanged,
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
  });

  final List<ModGroup> groups;

  /// Null: all.
  final String? selected;
  final ValueChanged<String?> onChanged;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final label = Theme.of(context).textTheme.labelMedium;
    final line = MediaQuery.textScalerOf(context)
        .scale((label?.fontSize ?? 12) * (label?.height ?? 1.4));
    return SizedBox(
      height: 70 + line,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemExtent: 74,
        itemCount: groups.length + 1,
        itemBuilder: (context, i) {
          final g = i == 0 ? null : groups[i - 1];
          return _Item(
            key: ValueKey(g?.id),
            title: g?.title ?? 'All',
            picture: g == null ? null : g.picture ?? _noPicture,
            selected: selected == g?.id,
            onTap: () => onChanged(g?.id),
          );
        },
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({
    super.key,
    required this.title,
    required this.picture,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final WidgetBuilder? picture;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: selected ? c.text : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: _Thumb(size: 52, radius: 14, picture: picture),
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: selected ? c.text : c.sub,
                    fontWeight: selected ? FontWeight.w600 : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// [picture] in a rounded square; without one, the sign for "all".
class _Thumb extends StatelessWidget {
  const _Thumb({required this.size, required this.radius, this.picture});

  final double size;
  final double radius;
  final WidgetBuilder? picture;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ColoredBox(
          color: c.raised,
          child: SizedBox.square(
            dimension: size,
            child:
                picture?.call(context) ??
                MoeIcon(MoeIcons.all, size: 22, color: c.sub),
          ),
        ),
      ),
    );
  }
}

Widget _noPicture(BuildContext context) =>
    MoeIcon(MoeIcons.character, size: 22, color: MoeColors.of(context).sub);

/// The heading over a group's cards: `Ellen  1 of 4 on`.
class GroupHeading extends StatelessWidget {
  const GroupHeading({
    super.key,
    required this.title,
    required this.on,
    required this.total,
    this.note,
  });

  final String title;
  final int on;
  final int total;

  /// After the count, e.g. the folder above.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final small = text.bodySmall?.copyWith(color: MoeColors.of(context).sub);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Flexible(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text('$on of $total on', style: small),
          if (note case final note?) ...[
            const SizedBox(width: 10),
            Flexible(
              child: NamedText(
                note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: small,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
