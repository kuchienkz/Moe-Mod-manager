import 'package:material_ui/material_ui.dart';

import 'icons/moe_icon.dart';
import 'icons/moe_icons.dart';

import 'package:moe_protocol/moe_protocol.dart';

import 'named_text.dart';
import 'theme/moe_colors.dart';

/// `4 need attention`.
String attentionLabel(int n) =>
    n == 1 ? '1 needs attention' : '$n need attention';

/// What a button of an [AttentionCard] does. Null [run]: not now.
typedef AttentionAction = ({String label, VoidCallback? run});

/// One [Attention] with its picture and what can be done about it. The
/// first action is the suggested one.
class AttentionCard extends StatelessWidget {
  const AttentionCard({
    super.key,
    required this.item,
    required this.actions,
    this.picture,
  });

  final Attention item;
  final List<AttentionAction> actions;
  final Widget? picture;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = MoeColors.of(context);
    final tone = switch (item) {
      ConflictAttention() => c.warn,
      InstallAttention() || UpdateAttention() => c.info,
      DuplicateAttention() => c.text,
    };
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 560;
        final buttons = Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, a) in actions.indexed)
              i == 0 && actions.length > 1
                  ? FilledButton.tonal(
                      onPressed: a.run,
                      child: NamedText(a.label),
                    )
                  : OutlinedButton(onPressed: a.run, child: NamedText(a.label)),
          ],
        );
        final words = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NamedText(item.title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 2),
            Text(
              item.kind,
              style: theme.textTheme.labelLarge?.copyWith(color: tone),
            ),
            NamedText(
              item.text,
              style: theme.textTheme.bodyMedium?.copyWith(color: c.sub),
            ),
            if (wide) ...[const SizedBox(height: 14), buttons],
          ],
        );
        return DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.line)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: ColoredBox(
                          color: c.raised,
                          child: SizedBox(
                            width: wide ? 96 : 72,
                            height: wide ? 112 : 84,
                            child:
                                picture ??
                                MoeIcon(
                                  item is InstallAttention
                                      ? MoeIcons.downloads
                                      : MoeIcons.picture,
                                  color: c.sub,
                                ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: wide ? 20 : 14),
                    Expanded(child: words),
                  ],
                ),
                if (!wide && actions.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  buttons,
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
