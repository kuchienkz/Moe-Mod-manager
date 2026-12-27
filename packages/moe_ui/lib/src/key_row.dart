import 'package:material_ui/material_ui.dart';

import 'icons/moe_icon.dart';
import 'icons/moe_icons.dart';

import 'package:moe_core/moe_core.dart';

import 'theme/moe_colors.dart';

/// A hotkey of a mod: its key, its name, and a control that presses it: a
/// switch for on/off keys, back and next for keys with looks, else a
/// button.
class KeyRow extends StatelessWidget {
  const KeyRow({
    super.key,
    required this.binding,
    required this.current,
    required this.enabled,
    required this.onPress,
    required this.onSelect,
    this.onPick,
    this.busy = false,
    this.picture,
  }) : title = null,
       pressOnly = false;

  /// One key as the mod has it ([rawKeysOf]): its section name, and just a
  /// button if it is half of a Previous/Next pair. [onPress] and [onSelect]
  /// are for [RawKey.pressAs].
  KeyRow.raw({
    super.key,
    required RawKey raw,
    required this.current,
    required this.enabled,
    required this.onPress,
    required this.onSelect,
    this.onPick,
    this.busy = false,
  }) : binding = raw.key,
       title = raw.key.section,
       pressOnly = raw.pressAs.previous != null,
       picture = null;

  /// If it has no [KeyBinding.keySpec] (a mouse button), it cannot be used.
  final KeyBinding binding;

  /// Instead of [KeyBinding.label].
  final String? title;

  /// No switch or looks, only the key.
  final bool pressOnly;

  /// The look it is on now (-1: none of them); null if unknown.
  final int? current;

  /// Keys can be pressed now.
  final bool enabled;
  final void Function({bool reverse}) onPress;
  final ValueChanged<int> onSelect;

  /// Shows every look to pick from.
  final VoidCallback? onPick;

  /// A press is on its way.
  final bool busy;

  /// The look it is on.
  final Widget? picture;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = MoeColors.of(context);
    final b = binding;
    final spec = b.keySpec();
    final n = b.lookCount;
    final now = current;
    final can = enabled && !busy && spec != null;
    final name = title ?? b.label;
    final type = b.type.toLowerCase();
    // A merged Previous/Next pair: show both keys.
    final back = b.backSection != null ? b.keySpec(reverse: true) : null;

    final Widget control;
    if (!pressOnly && b.isOnOff) {
      control = MergeSemantics(
        child: Semantics(
          label: name,
          child: Switch(
            value: now == b.onIndex,
            onChanged: can
                ? (v) => onSelect(
                    v ? b.onIndex : (type == 'toggle' ? -1 : 1 - b.onIndex),
                  )
                : null,
          ),
        ),
      );
    } else if (!pressOnly && type == 'cycle' && n > 1) {
      final known = now != null && now >= 0;
      final text = known ? '${now + 1} of $n' : '$n looks';
      control = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: back == null ? 'Back' : 'Previous (${back.label})',
            onPressed: can && (known || b.hasBack)
                ? () => known
                      ? onSelect((now - 1 + n) % n)
                      : onPress(reverse: true)
                : null,
            icon: const MoeIcon(MoeIcons.left),
          ),
          if (onPick == null)
            Text(text, style: theme.textTheme.bodyMedium)
          else
            Tooltip(
              message: 'Pick a look',
              child: TextButton(
                onPressed: can ? onPick : null,
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                child: Text(text),
              ),
            ),
          IconButton(
            tooltip: spec == null ? 'Next' : 'Next (${spec.label})',
            onPressed: can ? onPress : null,
            icon: const MoeIcon(MoeIcons.right),
          ),
        ],
      );
    } else {
      control = OutlinedButton(
        onPressed: can ? onPress : null,
        child: const Text('Press'),
      );
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          if (picture case final picture?) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox.square(dimension: 48, child: picture),
            ),
            const SizedBox(width: 10),
          ],
          KeyCap(
            spec == null
                ? b.keys.firstOrNull ?? '?'
                : back == null
                ? spec.label
                : '${back.label} / ${spec.label}',
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
                if (spec == null)
                  Text(
                    'Not a keyboard key',
                    style: theme.textTheme.bodySmall?.copyWith(color: c.sub),
                  )
                else if (type == 'hold')
                  Text(
                    'Hold key, sent as a tap',
                    style: theme.textTheme.bodySmall?.copyWith(color: c.sub),
                  ),
              ],
            ),
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          const SizedBox(width: 8),
          control,
        ],
      ),
    );
  }
}

/// A key as it looks on a keyboard.
class KeyCap extends StatelessWidget {
  const KeyCap(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 30, maxWidth: 110),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: c.line),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelMedium,
      ),
    );
  }
}

/// The key whose looks are worth showing as pictures at the top: the one
/// that steps through the most looks with a picture of their own. Null if
/// none does.
KeyBinding? mainLookKey(
  Iterable<KeyBinding> keys,
  bool Function(String section, int index) hasPicture,
) {
  KeyBinding? best;
  var most = 1;
  for (final k in keys) {
    if (k.type.toLowerCase() != 'cycle' || k.isOnOff || k.keySpec() == null) {
      continue;
    }
    var n = 0;
    for (var i = 0; i < k.lookCount; i++) {
      if (hasPicture(k.section, i)) n++;
    }
    if (n > most) {
      best = k;
      most = n;
    }
  }
  return best;
}

/// Pictures of a key's looks in a row; the one it is on has a ring.
class LookStrip extends StatelessWidget {
  const LookStrip({
    super.key,
    required this.count,
    required this.current,
    required this.picture,
    required this.onPick,
    this.height = 92,
  });

  final int count;
  final int? current;
  final Widget Function(int index) picture;

  /// Null: looks cannot be changed now.
  final ValueChanged<int>? onPick;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: LayoutBuilder(
      builder: (context, box) {
        const gap = 10.0;
        // Three fill the row; with more, a part of the next one shows.
        final width = count <= 3
            ? (box.maxWidth - gap * 2) / 3
            : (box.maxWidth - gap * 3) / 3.4;
        return ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: count,
          separatorBuilder: (_, _) => const SizedBox(width: gap),
          itemBuilder: (_, i) => SizedBox(
            width: width,
            child: LookButton(
              index: i,
              selected: i == current,
              onTap: onPick == null ? null : () => onPick!(i),
              child: picture(i),
            ),
          ),
        );
      },
    ),
  );
}

/// One look to pick.
class LookButton extends StatelessWidget {
  const LookButton({
    super.key,
    required this.index,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final int index;
  final bool selected;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: 'Look ${index + 1}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: c.raised,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? c.text : Colors.transparent,
            width: 2,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(3), child: child),
        ),
      ),
    );
  }
}

/// Every look of [binding] with its picture, to pick one. Goes in a
/// bottom sheet or a dialog.
class LookGrid extends StatelessWidget {
  const LookGrid({
    super.key,
    required this.binding,
    required this.current,
    required this.picture,
    required this.onPick,
  });

  final KeyBinding binding;
  final int? current;
  final Widget Function(int index) picture;
  final ValueChanged<int> onPick;

  static String _number(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: MoeColors.of(context).sub);
    return GridView.builder(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 150,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.8,
      ),
      itemCount: binding.lookCount,
      itemBuilder: (context, i) => Column(
        children: [
          Expanded(
            child: LookButton(
              index: i,
              selected: i == current,
              onTap: () => onPick(i),
              child: SizedBox.expand(child: picture(i)),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${i + 1} · '
            '${binding.valuesAt(i)?.values.map(_number).join(', ') ?? '?'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: small,
          ),
        ],
      ),
    );
  }
}
