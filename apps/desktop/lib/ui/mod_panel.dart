import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/key_states.dart';
import '../state/mod_keys.dart';
import '../state/mod_menus.dart';
import '../state/previews.dart';
import '../state/running_games.dart';
import 'mod_picture.dart';

/// What can be done with a mod, from its panel or by right-click.
enum ModAction {
  toggle,
  character,
  preview,
  looks,
  rebuild,
  item,
  page,
  link,
  unlink,
  open,
  remove,
}

/// The mod picked in the grid, always open next to it: picture, switch,
/// what needs a look, keys, and everything that can be done with it.
class ModPanel extends StatelessWidget {
  const ModPanel({
    super.key,
    required this.gameId,
    required this.mod,
    required this.onToggle,
    required this.onAction,
    required this.onMenu,
    required this.onConflicts,
    this.characterName,
    this.conflictsWith = const [],
    this.hasUpdate = false,
    this.builtPreviewPath,
  });

  static const width = 360.0;

  final String gameId;
  final LibraryMod mod;
  final String? characterName;

  /// Names of active mods this one clashes with.
  final List<String> conflictsWith;
  final bool hasUpdate;
  final String? builtPreviewPath;

  final ValueChanged<bool> onToggle;
  final ValueChanged<ModAction> onAction;

  /// Opens the menu with every action, at a global position.
  final ValueChanged<Offset> onMenu;
  final VoidCallback onConflicts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = MoeColors.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(color: c.sub);
    final state = mod.active
        ? 'on'
        : mod.enabled
        ? 'its folder is off'
        : 'off';

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: 264,
            child: ColoredBox(
              color: c.raised,
              child:
                  modPicture(mod, builtPreviewPath, width: 720, whole: true) ??
                  _NoPicture(onChoose: () => onAction(ModAction.preview)),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NamedText(
                    mod.name,
                    characterId: mod.characterId,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                  NamedText(
                    '${characterName ?? 'No character'}, $state',
                    style: quiet,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ModSwitch(
              name: mod.name,
              enabled: mod.enabled,
              folderOff: !mod.groupEnabled,
              onToggle: onToggle,
            ),
          ],
        ),
        if (conflictsWith.isNotEmpty)
          _Note(
            icon: MoeIcons.conflict,
            color: c.warn,
            text: 'Conflicts with ${conflictsWith.join(', ')}.',
            button: 'Show conflicts',
            onPressed: onConflicts,
          ),
        if (hasUpdate)
          _Note(
            icon: MoeIcons.update,
            color: c.info,
            text: 'Its mod page has a newer version.',
            button: 'Update…',
            onPressed: () => onAction(ModAction.item),
          ),
        const SizedBox(height: 20),
        _Controls(
          gameId: gameId,
          mod: mod,
          onSeeLooks: () => onAction(ModAction.looks),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: () => onAction(
                  mod.source == null ? ModAction.link : ModAction.page,
                ),
                icon: MoeIcon(
                  mod.source == null ? MoeIcons.link : MoeIcons.openOutside,
                  size: 18,
                ),
                label: Text(
                  mod.source == null ? 'Link page…' : 'Mod page',
                  maxLines: 1,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: () => onAction(ModAction.open),
                icon: const MoeIcon(MoeIcons.folder, size: 18),
                label: const Text('Folder', maxLines: 1),
              ),
            ),
            const SizedBox(width: 4),
            Builder(
              builder: (context) => IconButton(
                tooltip: 'More for this mod',
                onPressed: () {
                  final box = context.findRenderObject()! as RenderBox;
                  onMenu(box.localToGlobal(Offset(0, box.size.height)));
                },
                icon: const MoeIcon(MoeIcons.more),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text('In the Mods folder', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        SelectableText(mod.relativePath, style: quiet),
      ],
    );
  }
}

class _NoPicture extends StatelessWidget {
  const _NoPicture({required this.onChoose});

  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      MoeIcon(MoeIcons.picture, size: 56, color: MoeColors.of(context).sub),
      const SizedBox(height: 8),
      TextButton(onPressed: onChoose, child: const Text('Choose a picture…')),
    ],
  );
}

class _Note extends StatelessWidget {
  const _Note({
    required this.icon,
    required this.color,
    required this.text,
    required this.button,
    required this.onPressed,
  });

  final MoeIconData icon;
  final Color color;
  final String text;
  final String button;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
    decoration: BoxDecoration(
      color: MoeColors.of(context).card,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MoeIcon(icon, size: 20, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NamedText(text),
              Transform.translate(
                offset: const Offset(-12, 0),
                child: TextButton(onPressed: onPressed, child: Text(button)),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

void _showKeyResult(BuildContext context, KeyResult r, String fallback) {
  if (r.status == CommandStatus.applied) return;
  if (r.report case final report?) {
    showError(report, context: context);
  } else {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(r.message ?? fallback)));
  }
}

/// Everything that changes [mod] in the game, in tabs.
class _Controls extends ConsumerWidget {
  const _Controls({
    required this.gameId,
    required this.mod,
    required this.onSeeLooks,
  });

  final String gameId;
  final LibraryMod mod;
  final VoidCallback onSeeLooks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasMenu = ref.watch(
      modMenusProvider(gameId).select((s) => s.containsKey(mod.id)),
    );
    if (!hasMenu && mod.keyBindings.isEmpty) {
      return Text(
        'This mod has no keys.',
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: MoeColors.of(context).sub),
      );
    }
    Widget keys({required bool raw}) =>
        _Keys(gameId: gameId, mod: mod, raw: raw, onSeeLooks: onSeeLooks);
    return ControlTabs(
      tabs: {
        if (hasMenu) ControlTab.menu: (_) => _Menu(gameId: gameId, mod: mod),
        if (mod.keyBindings.isNotEmpty) ...{
          ControlTab.hotkeys: (_) => keys(raw: false),
          ControlTab.raw: (_) => keys(raw: true),
        },
      },
    );
  }
}

/// The menu [mod] draws in the game, to use from here.
class _Menu extends ConsumerStatefulWidget {
  const _Menu({required this.gameId, required this.mod});

  final String gameId;
  final LibraryMod mod;

  @override
  ConsumerState<_Menu> createState() => _MenuState();
}

class _MenuState extends ConsumerState<_Menu> {
  /// The item being changed.
  String? _busy;

  Future<void> _set(MenuItem item, double? value) async {
    if (_busy != null) return;
    setState(() => _busy = item.id);
    final r = await ref
        .read(modMenusProvider(widget.gameId).notifier)
        .set(widget.mod.id, item.id, value, toFront: true);
    if (!mounted) return;
    setState(() => _busy = null);
    _showKeyResult(context, r, 'The menu was not changed.');
  }

  @override
  Widget build(BuildContext context) {
    final mod = widget.mod;
    final info = ref.watch(
      modMenusProvider(widget.gameId).select((s) => s[mod.id]),
    );
    if (info == null) return const SizedBox.shrink();
    final running = ref.watch(
      runningGamesProvider.select((s) => s.contains(widget.gameId)),
    );
    return MenuPad(
      menu: info.menu,
      values: info.values,
      busy: _busy,
      note: !mod.enabled
          ? 'Turn the mod on to use its menu.'
          : !mod.active
          ? 'Its folder is off, so its menu does nothing.'
          : !running
          ? 'Start the game to use it from here.'
          : 'Switches to the game and changes it there.',
      onSet: running && mod.active ? _set : null,
      inGame: (_) => _inGame(info, running && mod.active ? _set : null),
      picture: (item) => switch (info.icons[item.id]) {
        null => const SizedBox.shrink(),
        final path => Image.file(
          File(path),
          fit: BoxFit.contain,
          cacheWidth: 128,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      },
    );
  }

  /// The menu as the game draws it.
  Widget _inGame(
    ModMenuInfo info,
    void Function(MenuItem item, double? value)? onSet,
  ) {
    final menus = ref.read(modMenusProvider(widget.gameId).notifier);
    final view = menus.viewOf(widget.mod.id);
    if (view == null) return const Text('This menu cannot be shown.');
    return MenuCanvas(
      view: view,
      menu: info.menu,
      values: info.values,
      busy: _busy,
      onSet: onSet,
      picture: (texture, _) => _MenuTexture(
        key: ValueKey('${widget.mod.id}|${info.stamp}|$texture'),
        path: menus.textureOf(widget.mod.id, texture),
      ),
    );
  }
}

/// A picture of the menu, once it is ready.
class _MenuTexture extends StatefulWidget {
  const _MenuTexture({super.key, required this.path});

  final Future<String?> path;

  @override
  State<_MenuTexture> createState() => _MenuTextureState();
}

class _MenuTextureState extends State<_MenuTexture> {
  late final _path = widget.path;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _path,
    builder: (_, path) => path.data == null
        ? const SizedBox.shrink()
        : Image.file(
            File(path.data!),
            fit: BoxFit.fill,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
  );
}

/// The looks and hotkeys of [mod], or ([raw]) every key as the mod has it.
/// The buttons bring the game to the front and press the key there.
class _Keys extends ConsumerStatefulWidget {
  const _Keys({
    required this.gameId,
    required this.mod,
    required this.raw,
    required this.onSeeLooks,
  });

  final String gameId;
  final LibraryMod mod;
  final bool raw;
  final VoidCallback onSeeLooks;

  @override
  ConsumerState<_Keys> createState() => _KeysState();
}

class _KeysState extends ConsumerState<_Keys> {
  /// The key being pressed: its section, as shown.
  String? _busy;

  Future<void> _run(String section, Future<KeyResult> Function() press) async {
    if (_busy != null) return;
    setState(() => _busy = section);
    final r = await press();
    if (!mounted) return;
    setState(() => _busy = null);
    _showKeyResult(context, r, 'The key was not pressed.');
  }

  /// [shown]: the section on the tile, if it is not [b]'s.
  void _press(KeyBinding b, {bool reverse = false, String? shown}) => _run(
    shown ?? b.section,
    () => ref
        .read(modKeysProvider)
        .press(
          widget.gameId,
          widget.mod.id,
          b.section,
          reverse: reverse,
          toFront: true,
        ),
  );

  void _select(KeyBinding b, int index) => _run(
    b.section,
    () => ref
        .read(modKeysProvider)
        .select(widget.gameId, widget.mod.id, b.section, index, toFront: true),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = MoeColors.of(context);
    final mod = widget.mod;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: c.sub);
    final running = ref.watch(
      runningGamesProvider.select((s) => s.contains(widget.gameId)),
    );
    final built = ref.watch(
      previewsProvider(widget.gameId).select((s) => s.byMod[mod.id]),
    );
    // Rebuild on changes; read through lookOf, which ignores letter case.
    ref.watch(keyStatesProvider(widget.gameId).select((s) => s[mod.id]));
    int? lookOf(KeyBinding b) => ref
        .read(keyStatesProvider(widget.gameId).notifier)
        .lookOf(mod.id, b.section);

    final keys = [
      for (final k in mod.keyBindings)
        if (k.keySpec() != null) k,
    ];
    final canPress = running && mod.active && _busy == null;
    final main = built == null || widget.raw
        ? null
        : mainLookKey(keys, built.hasLook);

    Widget look(KeyBinding b, int i) {
      final path = built?.lookPath(b.section, i);
      return path == null
          ? Center(child: Text('${i + 1}', style: quiet))
          : Image.file(
              File(path),
              fit: BoxFit.contain,
              cacheWidth: 240,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) =>
                  MoeIcon(MoeIcons.pictureBroken, color: c.sub),
            );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (main != null) ...[
          LookStrip(
            count: main.lookCount,
            current: lookOf(main),
            picture: (i) => look(main, i),
            onPick: canPress ? (i) => _select(main, i) : null,
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                !widget.raw && keys.isEmpty
                    ? 'No keyboard keys found. Raw shows all of them.'
                    : !mod.enabled
                    ? 'Turn the mod on to use its keys.'
                    : !mod.active
                    ? 'Its folder is off, so its keys do nothing.'
                    : !running
                    ? 'Start the game to use them from here.'
                    : 'Switches to the game and presses it there.',
                style: quiet,
              ),
            ),
            if (!widget.raw && keys.isNotEmpty)
              TextButton(
                onPressed: widget.onSeeLooks,
                child: const Text('All looks…'),
              ),
          ],
        ),
        const SizedBox(height: 4),
        if (widget.raw)
          for (final r in rawKeysOf(mod.keyBindings))
            KeyRow.raw(
              raw: r,
              current: lookOf(r.pressAs),
              enabled: canPress,
              busy: _busy == r.key.section,
              onPress: ({bool reverse = false}) => _press(
                r.pressAs,
                reverse: r.reverse || reverse,
                shown: r.key.section,
              ),
              onSelect: (i) => _select(r.pressAs, i),
              onPick: () => _pick(r.pressAs, lookOf(r.pressAs), look),
            )
        else
          for (final k in keys)
            KeyRow(
              binding: k,
              current: lookOf(k),
              enabled: canPress,
              busy: _busy == k.section,
              onPress: ({bool reverse = false}) => _press(k, reverse: reverse),
              onSelect: (i) => _select(k, i),
              onPick: () => _pick(k, lookOf(k), look),
            ),
      ],
    );
  }

  Future<void> _pick(
    KeyBinding b,
    int? current,
    Widget Function(KeyBinding b, int i) look,
  ) async {
    final index = await showDialog<int>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(b.label),
        contentPadding: const EdgeInsets.only(top: 16),
        content: SizedBox(
          width: 560,
          child: LookGrid(
            binding: b,
            current: current,
            picture: (i) => look(b, i),
            onPick: (i) => Navigator.pop(dialog, i),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (index != null && mounted) _select(b, index);
  }
}
