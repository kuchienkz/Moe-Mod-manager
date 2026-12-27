import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/shell.dart';

/// Widest a page of text and rows gets.
const pageWidth = 960.0;

/// Keeps [child] to [pageWidth], in the middle, with room at the sides.
class PageColumn extends StatelessWidget {
  const PageColumn({super.key, required this.child, this.width = pageWidth});

  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width + 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: SizedBox(width: double.infinity, child: child),
      ),
    ),
  );
}

/// A page's title, what it is for, and a way back to [back] if it was
/// opened from there.
class PageHeading extends ConsumerWidget {
  const PageHeading({
    super.key,
    required this.title,
    this.text,
    this.back,
    this.action,
  });

  final String title;
  final String? text;
  final PcPage? back;
  final Widget? action;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final sub = MoeColors.of(context).sub;
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (back case final back?)
            Transform.translate(
              offset: const Offset(-12, 0),
              child: TextButton.icon(
                onPressed: () => ref.read(pcPageProvider.notifier).show(back),
                icon: const MoeIcon(MoeIcons.back, size: 18),
                label: Text(back == PcPage.settings ? 'Settings' : 'Mods'),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (text case final text?) ...[
                      const SizedBox(height: 4),
                      Text(
                        text,
                        style: theme.textTheme.bodyMedium?.copyWith(color: sub),
                      ),
                    ],
                  ],
                ),
              ),
              if (action case final action?) ...[
                const SizedBox(width: 16),
                action,
              ],
            ],
          ),
        ],
      ),
    );
  }
}
