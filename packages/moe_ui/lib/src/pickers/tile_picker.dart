import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';

import '../icons/moe_icon.dart';
import '../icons/moe_icons.dart';
import '../named_text.dart';
import '../search_box.dart';
import '../theme/moe_colors.dart';

/// One tile of a [TilePicker].
final class PickTile<T> {
  const PickTile({
    required this.value,
    required this.name,
    required this.terms,
    this.detail,
    this.picture,
    this.icon = MoeIcons.character,
    this.selected = false,
  });

  final T value;
  final String name;

  /// What a search finds it by.
  final Iterable<String> terms;

  /// A quiet second line.
  final String? detail;

  /// Shown in place of [icon].
  final WidgetBuilder? picture;
  final MoeIconData icon;

  /// The answer now.
  final bool selected;
}

/// An answer below the tiles, always shown.
final class PickChoice<T> {
  const PickChoice({
    required this.value,
    required this.title,
    required this.text,
    required this.selected,
  });

  final T value;
  final String title;
  final String text;
  final bool selected;
}

/// A button that asks for something new. [onPressed] gets the text of a
/// search that found nothing (likely the name), else ''; what it returns
/// is the answer, unless null.
final class PickAction<T> {
  const PickAction({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final MoeIconData icon;
  final String label;
  final Future<T?> Function(BuildContext context, String name) onPressed;
}

/// Shows [picker] as a dialog (PC), or as a sheet from the bottom if it is
/// a [TilePicker.sheet] (phone). Null if cancelled.
Future<T?> showTilePicker<T extends Object>(
  BuildContext context,
  TilePicker<T> picker,
) => picker.sheet
    ? showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 640),
        builder: (_) => picker,
      )
    : showDialog<T>(context: context, builder: (_) => picker);

/// Picks a character, or a place for a mod: tiles with pictures and a
/// search. Pops the answer. Open it with [showTilePicker].
class TilePicker<T extends Object> extends StatefulWidget {
  const TilePicker({
    super.key,
    required this.title,
    required this.hint,
    required this.nothing,
    required this.tiles,
    this.first,
    this.moreTitle = '',
    this.more = const [],
    this.choices = const [],
    this.actions = const [],
    this.marked = true,
    this.sheet = false,
  });

  final String title;

  /// In the empty search box.
  final String hint;

  /// Said when a search finds nothing.
  final String nothing;

  /// An answer above the tiles, away while searching.
  final PickChoice<T>? first;
  final List<PickTile<T>> tiles;

  /// Tiles below the others, under [moreTitle].
  final List<PickTile<T>> more;
  final String moreTitle;
  final List<PickChoice<T>> choices;
  final List<PickAction<T>> actions;

  /// The selected tile also gets a check mark.
  final bool marked;

  /// For a phone: smaller tiles, and no keyboard until the search is
  /// tapped.
  final bool sheet;

  @override
  State<TilePicker<T>> createState() => _TilePickerState<T>();
}

class _TilePickerState<T extends Object> extends State<TilePicker<T>> {
  static const _gap = 8.0;

  final _query = TextEditingController();
  ScrollController? _scroll;

  @override
  void dispose() {
    _query.dispose();
    _scroll?.dispose();
    super.dispose();
  }

  void _search() {
    setState(() {});
    if (_scroll case final s? when s.hasClients) s.jumpTo(0);
  }

  Future<void> _act(PickAction<T> action, String name) async {
    final answer = await action.onPressed(context, name);
    if (answer != null && mounted) Navigator.pop(context, answer);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = MoeColors.of(context);
    final q = CharacterMatcher.normalize(_query.text);
    List<PickTile<T>> found(List<PickTile<T>> all) => [
      for (final t in all)
        if (q.isEmpty ||
            t.terms.any((n) => CharacterMatcher.normalize(n).contains(q)))
          t,
    ];
    final tiles = found(widget.tiles);
    final more = found(widget.more);
    final nothing = tiles.isEmpty && more.isEmpty;

    final scaler = MediaQuery.textScalerOf(context);
    final twoLines = [
      ...widget.tiles,
      ...widget.more,
    ].any((t) => t.detail != null);
    final tileHeight = math.max(60.0, scaler.scale(twoLines ? 36 : 20) + 24);
    final titleHeight = scaler.scale(20) + 24;

    // Little room (a small window, or the keyboard is up): the answers
    // below the tiles scroll with them. Very little: so do the buttons.
    final height = MediaQuery.heightOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final sheetHeight = height * 0.85;
    final room = (widget.sheet ? sheetHeight : height - 48) - keyboard;
    final unit = scaler.scale(16) / 16;
    final tight = room < unit * (widget.sheet ? 460 : 552);
    final tiny = room < unit * 300;

    Widget choice(PickChoice<T> o) => _Choice(
      title: o.title,
      text: o.text,
      selected: o.selected,
      onTap: () => Navigator.pop(context, o.value),
    );
    final others = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 16, bottom: 8),
          child: Divider(height: 1),
        ),
        for (final o in widget.choices) choice(o),
      ],
    );
    final buttons = Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 8,
        runSpacing: 8,
        children: [
          Wrap(
            children: [
              for (final a in widget.actions)
                TextButton.icon(
                  onPressed: () => _act(a, nothing ? _query.text.trim() : ''),
                  icon: MoeIcon(a.icon, size: 18),
                  label: Text(a.label),
                ),
            ],
          ),
          // A sheet is swiped away.
          if (!widget.sheet)
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
        ],
      ),
    );

    final list = LayoutBuilder(
      builder: (context, box) {
        final columns = widget.sheet
            ? (box.maxWidth / (unit * 150)).floor().clamp(1, 3)
            : box.maxWidth >= 400
            ? 2
            : 1;
        _scroll ??= ScrollController(
          initialScrollOffset: _start(
            columns: columns,
            rowHeight: tileHeight + _gap,
            titleHeight: titleHeight,
            view: box.maxHeight,
          ),
        );
        Widget grid(List<PickTile<T>> list) => SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisExtent: tileHeight,
            mainAxisSpacing: _gap,
            crossAxisSpacing: _gap,
          ),
          itemCount: list.length,
          itemBuilder: (context, i) => _Tile(
            key: ValueKey(list[i].value),
            tile: list[i],
            marked: widget.marked && !widget.sheet,
            onTap: () => Navigator.pop(context, list[i].value),
          ),
        );
        return CustomScrollView(
          controller: _scroll,
          shrinkWrap: !widget.sheet,
          slivers: [
            if (nothing)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    widget.nothing,
                    style: text.bodyMedium?.copyWith(color: c.sub),
                  ),
                ),
              ),
            if (tiles.isNotEmpty) grid(tiles),
            if (more.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Container(
                  height: titleHeight,
                  alignment: AlignmentDirectional.bottomStart,
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    widget.moreTitle,
                    style: text.titleSmall?.copyWith(color: c.sub),
                  ),
                ),
              ),
              grid(more),
            ],
            if (tight) SliverToBoxAdapter(child: others),
            if (tiny) SliverToBoxAdapter(child: buttons),
          ],
        );
      },
    );

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!tiny) ...[
          NamedText(
            widget.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
        ],
        SearchBox(
          controller: _query,
          hint: widget.hint,
          autofocus: !widget.sheet,
          onChanged: (_) => _search(),
          onClear: _search,
          onSubmitted: (_) {
            if ([...tiles, ...more] case [final only]) {
              Navigator.pop(context, only.value);
            }
          },
        ),
        const SizedBox(height: 14),
        if (widget.first case final o? when q.isEmpty && !tiny) ...[
          choice(o),
          const SizedBox(height: 8),
        ],
        if (widget.sheet) Expanded(child: list) else Flexible(child: list),
        if (!tight) others,
        if (!tiny) buttons,
      ],
    );
    if (widget.sheet) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          12 + math.max(keyboard, MediaQuery.paddingOf(context).bottom),
        ),
        child: SizedBox(height: math.max(0, room - 48), child: content),
      );
    }
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
        child: Padding(padding: const EdgeInsets.all(24), child: content),
      ),
    );
  }

  /// Where to open: the selected tile in the middle of [view], as far as
  /// the list allows.
  double _start({
    required int columns,
    required double rowHeight,
    required double titleHeight,
    required double view,
  }) {
    double heightOf(List<PickTile<T>> list) =>
        list.isEmpty ? 0 : (list.length / columns).ceil() * rowHeight - _gap;
    final moreTop = heightOf(widget.tiles) + titleHeight;
    final end = widget.more.isEmpty
        ? heightOf(widget.tiles)
        : moreTop + heightOf(widget.more);

    var top = 0.0;
    final at = widget.tiles.indexWhere((t) => t.selected);
    final atMore = widget.more.indexWhere((t) => t.selected);
    if (at >= 0) {
      top = (at ~/ columns) * rowHeight;
    } else if (atMore >= 0) {
      top = moreTop + (atMore ~/ columns) * rowHeight;
    } else {
      return 0;
    }
    return (top - (view - rowHeight) / 2).clamp(0.0, math.max(0.0, end - view));
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.tile,
    required this.marked,
    required this.onTap,
  });

  final PickTile<Object> tile;
  final bool marked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: tile.selected,
        child: Material(
          color: c.bg,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: tile.selected
                ? BorderSide(color: c.text, width: 2)
                : BorderSide.none,
          ),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: ColoredBox(
                        color: c.raised,
                        child: SizedBox.square(
                          dimension: 44,
                          child:
                              tile.picture?.call(context) ??
                              MoeIcon(tile.icon, size: 22, color: c.sub),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tile.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleSmall,
                        ),
                        if (tile.detail case final d?)
                          Text(
                            d,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(color: c.sub),
                          ),
                      ],
                    ),
                  ),
                  if (tile.selected && marked)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: MoeIcon(MoeIcons.check, size: 20, color: c.text),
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

/// One of the answers that is not a tile.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.title,
    required this.text,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final c = MoeColors.of(context);
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.titleSmall),
                      NamedText(
                        text,
                        style: theme.bodySmall?.copyWith(color: c.sub),
                      ),
                    ],
                  ),
                ),
                if (selected) MoeIcon(MoeIcons.check, size: 20, color: c.text),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
