import 'package:material_ui/material_ui.dart';

import 'icons/moe_icon.dart';
import 'icons/moe_icons.dart';

import 'package:moe_core/moe_core.dart';

import 'theme/moe_colors.dart';

/// A game in the [GameMenu].
typedef GameEntry = ({
  GameDefinition game,

  /// Its state in a few words: `Running, 7 mods on`.
  String note,

  /// Its accent and what is written on it.
  MoeColors colors,
});

/// `Running, 7 mods on` for a [GameEntry].
String gameNote({required bool running, required int on}) =>
    '${running ? 'Running, ' : ''}$on mod${on == 1 ? '' : 's'} on';

/// The game on screen, and a menu to switch to another.
class GameMenu extends StatelessWidget {
  const GameMenu({
    super.key,
    required this.games,
    required this.gameId,
    required this.onChanged,
    this.compact = false,
    this.status,
    this.footer,
  });

  final List<GameEntry> games;

  /// The game on screen.
  final String? gameId;
  final ValueChanged<String> onChanged;

  /// Only the short name (the PC's narrow rail).
  final bool compact;

  /// Second line of the button, when not [compact].
  final String? status;

  /// A quiet line under the games.
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = MoeColors.of(context);
    final now = games.where((e) => e.game.id == gameId).firstOrNull;
    final small = theme.textTheme.bodySmall?.copyWith(color: c.sub);

    return PopupMenuButton<String>(
      tooltip: 'Switch game',
      position: PopupMenuPosition.under,
      offset: const Offset(0, 8),
      constraints: const BoxConstraints(minWidth: 300, maxWidth: 360),
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final e in games)
          PopupMenuItem(
            value: e.game.id,
            height: 60,
            child: Semantics(
              selected: e.game.id == gameId,
              child: Row(
                children: [
                  _Tile(e),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.game.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        ),
                        Text(e.note, style: small),
                      ],
                    ),
                  ),
                  if (e.game.id == gameId)
                    MoeIcon(MoeIcons.check, size: 20, color: c.text),
                ],
              ),
            ),
          ),
        if (footer case final footer?) ...[
          const PopupMenuDivider(),
          PopupMenuItem(
            enabled: false,
            height: 40,
            child: Text(footer, style: small),
          ),
        ],
      ],
      child: Container(
        constraints: BoxConstraints(minHeight: compact ? 48 : 54),
        padding: compact
            ? const EdgeInsets.only(left: 10, right: 4)
            : const EdgeInsets.only(left: 14, right: 10),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.line),
        ),
        child: Row(
          children: [
            Expanded(
              child: compact
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        now?.game.short ?? '',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          now?.game.name ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        ),
                        if (status case final status?)
                          Text(
                            status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: small,
                          ),
                      ],
                    ),
            ),
            MoeIcon(MoeIcons.down, size: 20, color: c.sub),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.entry);

  final GameEntry entry;

  @override
  Widget build(BuildContext context) => Container(
    width: 44,
    height: 44,
    alignment: Alignment.center,
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: entry.colors.accent,
      borderRadius: BorderRadius.circular(12),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        entry.game.short,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: entry.colors.onAccent,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}
