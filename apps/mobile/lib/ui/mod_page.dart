import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_sync/client.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/link.dart';
import '../state/remote.dart';
import '../state/sources.dart';
import 'find_screen.dart';
import 'mod_preview.dart';

/// One mod: preview, switch, and the hotkey pad built from its `[Key*]`
/// sections. Keys work while the PC is online and the game is in front.
class ModPage extends ConsumerWidget {
  const ModPage({
    super.key,
    required this.gameId,
    required this.modId,
    required this.client,
  });

  final String gameId;
  final String modId;
  final SyncClient client;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(linkTickProvider);
    final remote = ref.watch(remoteProvider).value;
    final mod = client.mirror?.games[gameId]?.mods
        .where((m) => m.id == modId)
        .firstOrNull;
    if (mod == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This mod is no longer on the PC.')),
      );
    }
    final game = gameFrom(gameId, client.mirror?.games[gameId]);
    final who = mod.characterId == null
        ? null
        : game?.characterName(mod.characterId!) ?? mod.characterId;
    final theme = Theme.of(context);
    final sources = ref.watch(modSourcesProvider);

    final c = MoeColors.of(context);
    final quiet = theme.textTheme.bodyMedium?.copyWith(color: c.sub);

    Widget body(RemoteControl? remote) {
      final enabled = remote?.shownEnabled(mod) ?? mod.enabled;
      final queued = remote?.isQueued(mod) ?? false;
      final keys = [
        for (final k in mod.keyBindings)
          if (k.keySpec() != null) k,
      ];
      final online = remote?.online ?? false;
      final folderOff = mod.enabled && !mod.active;
      return ListView(
        padding: EdgeInsets.only(
          bottom: 24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Stack(
            children: [
              ColoredBox(
                color: c.raised,
                child: SizedBox(
                  height: 300 + MediaQuery.paddingOf(context).top,
                  width: double.infinity,
                  child: mod.hasPreview
                      ? ModPreview(
                          mod: mod,
                          client: client,
                          width: 768,
                          fit: BoxFit.contain,
                        )
                      : MoeIcon(MoeIcons.picture, size: 64, color: c.sub),
                ),
              ),
              SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _RoundButton(
                        tooltip: 'Back',
                        icon: MoeIcons.back,
                        onPressed: () => Navigator.maybePop(context),
                      ),
                      if (remote != null)
                        _RoundButton(
                          tooltip: 'Remove from the PC',
                          icon: MoeIcons.trash,
                          onPressed: online
                              ? () async {
                                  final gone = await deleteModAsking(
                                    context,
                                    remote,
                                    mod,
                                  );
                                  if (gone && context.mounted) {
                                    Navigator.pop(context);
                                  }
                                }
                              : null,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NamedText(
                        mod.name,
                        characterId: mod.characterId,
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 2),
                      NamedText(
                        [
                          who ?? 'No character',
                          if (queued)
                            '${enabled ? 'on' : 'off'} when the PC is back'
                          else if (folderOff)
                            'its folder is off'
                          else
                            enabled ? 'on' : 'off',
                        ].join(', '),
                        style: quiet,
                      ),
                      if (mod.groupPath case final path? when path != who)
                        NamedText(path, style: quiet),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ModSwitch(
                  name: mod.name,
                  enabled: enabled,
                  folderOff: folderOff,
                  onToggle: remote == null
                      ? null
                      : (v) async {
                          final error = await remote.setEnabled(mod, v);
                          if (error != null && context.mounted) {
                            showError(error, context: context);
                          }
                        },
                ),
              ],
            ),
          ),
          if (game != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: remote != null && online
                    ? () => _setCharacter(context, remote, game, mod)
                    : null,
                icon: const MoeIcon(MoeIcons.character, size: 18),
                label: const Text('Set character…'),
              ),
            ),
          if ((
                mod.source,
                game,
                sourceById(sources, mod.source?.sourceId ?? ''),
              )
              case (final link?, final game?, final source?))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => SourceItemScreen(
                      game: game,
                      client: client,
                      source: source,
                      itemId: link.itemId,
                    ),
                  ),
                ),
                icon: MoeIcon(
                  mod.hasUpdate ? MoeIcons.update : MoeIcons.web,
                  size: 18,
                  color: mod.hasUpdate ? c.info : null,
                ),
                label: Text(
                  mod.hasUpdate
                      ? 'Newer version on ${source.name}'
                      : 'Page on ${source.name}',
                ),
              ),
            ),
          _controls(mod, keys, online: online, remote: remote),
        ],
      );
    }

    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: remote == null
              ? body(null)
              : ListenableBuilder(
                  listenable: remote,
                  builder: (context, _) => body(remote),
                ),
        ),
      ),
    );
  }

  /// Asks which character [mod] is for, and tells the PC.
  Future<void> _setCharacter(
    BuildContext context,
    RemoteControl remote,
    GameDefinition game,
    ModSummary mod,
  ) async {
    final state = client.mirror?.games[gameId];
    var sent = false;
    final picked = await showCharacterPicker(
      context,
      game: game,
      modName: mod.name,
      current: mod.characterId,
      byUser: mod.characterPicked,
      detected: mod.characterId,
      // The PC only says what it uses now.
      knowsDetected: !mod.characterPicked,
      picture: characterPictures(state?.mods ?? const [], client),
      // One step for the PC: adds it and gives it the mod. A PC that does
      // not send its characters cannot.
      add: state?.characters.isEmpty ?? true
          ? null
          : (c) async {
              final error = await remote.setCharacter(
                mod,
                null,
                newCharacter: c.name,
              );
              sent = error == null;
              return (character: c, error: error);
            },
      sheet: true,
    );
    if (picked == null || sent) return;
    final error = await remote.setCharacter(
      mod,
      picked == pickAutomatic ? null : picked,
    );
    if (error != null && context.mounted) showError(error, context: context);
  }

  /// Everything that changes the mod in the game, in tabs.
  Widget _controls(
    ModSummary mod,
    List<KeyBinding> keys, {
    required bool online,
    required RemoteControl? remote,
  }) {
    final pc = client.pc.pcName;
    final live = online && mod.active ? remote : null;
    Widget keyTab({required bool raw}) => _KeySection(
      mod: mod,
      organized: keys,
      raw: raw,
      client: client,
      remote: live,
      note: !online
          ? 'Keys work while $pc is online.'
          : !mod.active
          ? 'Turn the mod on to use its keys.'
          : 'Pressed in the game on the PC. The game must be in front.',
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: mod.menu == null && mod.keyBindings.isEmpty
          ? const Text('This mod has no keys.')
          : ControlTabs(
              tabs: {
                if (mod.menu case final menu?)
                  ControlTab.menu: (_) => _MenuSection(
                    mod: mod,
                    menu: menu,
                    client: client,
                    remote: live,
                    note: !online
                        ? 'Works while $pc is online.'
                        : !mod.active
                        ? 'Turn the mod on to use its menu.'
                        : 'Changes the mod in the game on the PC. The game '
                              'must be in front.',
                  ),
                if (mod.keyBindings.isNotEmpty) ...{
                  ControlTab.hotkeys: (_) => keyTab(raw: false),
                  ControlTab.raw: (_) => keyTab(raw: true),
                },
              },
            ),
    );
  }
}

/// A button that stays readable on any picture.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final MoeIconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: c.bg.withValues(alpha: 0.85),
        disabledBackgroundColor: c.bg.withValues(alpha: 0.6),
        foregroundColor: c.text,
        fixedSize: const Size.square(44),
      ),
      icon: MoeIcon(icon),
    );
  }
}

/// Asks, then removes [mod] on the PC. True once it is gone.
Future<bool> deleteModAsking(
  BuildContext context,
  RemoteControl remote,
  ModSummary mod,
) async {
  final pc = remote.client.pc.pcName;
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: NamedText('Remove ${mod.name}?'),
      content: Text(
        'Its folder goes to the trash on $pc. Undo on the PC brings it back.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  if (go != true || !context.mounted) return false;
  final error = await remote.deleteMod(mod);
  if (!context.mounted) return error == null;
  if (error != null) {
    showError(error, context: context);
    return false;
  }
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: NamedText('${mod.name} removed on $pc.')));
  return true;
}

/// The menu the mod draws in the game, to use from here.
class _MenuSection extends StatefulWidget {
  const _MenuSection({
    required this.mod,
    required this.menu,
    required this.client,
    required this.remote,
    required this.note,
  });

  final ModSummary mod;
  final ModMenu menu;
  final SyncClient client;

  /// Null when it cannot be used now.
  final RemoteControl? remote;
  final String note;

  @override
  State<_MenuSection> createState() => _MenuSectionState();
}

class _MenuSectionState extends State<_MenuSection> {
  /// The item on its way to the PC.
  String? _busy;

  Future<void> _set(MenuItem item, double? value) async {
    final remote = widget.remote;
    if (remote == null || _busy != null) return;
    setState(() => _busy = item.id);
    final error = await remote.setMenuItem(widget.mod, item, value);
    if (!mounted) return;
    setState(() => _busy = null);
    if (error != null) showError(error, context: context);
  }

  @override
  Widget build(BuildContext context) => MenuPad(
    menu: widget.menu,
    values: widget.mod.menuState,
    note: widget.note,
    busy: _busy,
    onSet: widget.remote == null ? null : _set,
    picture: (item) =>
        MenuPicture(mod: widget.mod, client: widget.client, item: item),
    inGame: (_) => MenuInGame(
      mod: widget.mod,
      menu: widget.menu,
      client: widget.client,
      busy: _busy,
      onSet: widget.remote == null ? null : _set,
    ),
  );
}

/// The look [section] of [mod] is on, as the PC says; null if unknown.
int? _lookNow(ModSummary mod, String section) {
  final s = section.toLowerCase();
  for (final e in mod.keyState.entries) {
    if (e.key.toLowerCase() == s) return e.value;
  }
  return null;
}

/// The mod's keys. Organized: the main key's looks as pictures, then what
/// the app made of the keys. Raw: a tile for every `[Key*]` section, as and
/// in the order the ini files have them.
class _KeySection extends StatefulWidget {
  const _KeySection({
    required this.mod,
    required this.organized,
    required this.raw,
    required this.client,
    required this.remote,
    required this.note,
  });

  final ModSummary mod;
  final List<KeyBinding> organized;
  final bool raw;
  final SyncClient client;

  /// Null when keys cannot be pressed now.
  final RemoteControl? remote;

  /// Says when the keys work.
  final String note;

  @override
  State<_KeySection> createState() => _KeySectionState();
}

class _KeySectionState extends State<_KeySection> {
  /// The key with a press on its way: its section, as shown.
  String? _busy;

  Future<void> _run(
    String key,
    Future<ErrorReport?> Function(RemoteControl r) send,
  ) async {
    final remote = widget.remote;
    if (remote == null || _busy != null) return;
    setState(() => _busy = key);
    final error = await send(remote);
    if (!mounted) return;
    setState(() => _busy = null);
    if (error != null) showError(error, context: context);
  }

  void _press(KeyBinding b, {bool reverse = false}) =>
      _run(b.section, (r) => r.pressKey(widget.mod, b, reverse: reverse));

  void _select(KeyBinding b, int index) =>
      _run(b.section, (r) => r.selectLook(widget.mod, b, index));

  Widget _look(KeyBinding b, int index, {int width = 160}) => LookPicture(
    mod: widget.mod,
    client: widget.client,
    section: b.section,
    index: index,
    width: width,
  );

  Future<void> _pick(KeyBinding b, int? current) async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxWidth: 640,
        maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      ),
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(b.label, style: Theme.of(sheet).textTheme.titleMedium),
          ),
          Flexible(
            child: LookGrid(
              binding: b,
              current: current,
              picture: (i) => _look(b, i, width: 256),
              onPick: (i) => Navigator.pop(sheet, i),
            ),
          ),
        ],
      ),
    );
    if (picked != null && picked != current && mounted) _select(b, picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mod = widget.mod;
    final looks = mod.looks;
    bool has(String section, [int? index]) {
      final s = section.toLowerCase();
      return looks.any(
        (l) =>
            l.section.toLowerCase() == s && (index == null || l.index == index),
      );
    }

    final main = widget.raw ? null : mainLookKey(widget.organized, has);
    final can = widget.remote != null && _busy == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (main != null) ...[
          LookStrip(
            count: main.lookCount,
            current: _lookNow(mod, main.section),
            picture: (i) => _look(main, i, width: 256),
            onPick: can ? (i) => _select(main, i) : null,
            height: 104,
          ),
          const SizedBox(height: 14),
        ],
        Text(
          widget.note,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: MoeColors.of(context).sub,
          ),
        ),
        const SizedBox(height: 8),
        if (widget.raw)
          for (final r in rawKeysOf(mod.keyBindings))
            KeyRow.raw(
              raw: r,
              current: _lookNow(mod, r.pressAs.section),
              enabled: can,
              busy: _busy == r.key.section,
              onPress: ({bool reverse = false}) => _run(
                r.key.section,
                (c) =>
                    c.pressKey(mod, r.pressAs, reverse: r.reverse || reverse),
              ),
              onSelect: (i) => _select(r.pressAs, i),
              onPick: () => _pick(r.pressAs, _lookNow(mod, r.pressAs.section)),
            )
        else if (widget.organized.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('No keyboard keys found. Raw shows all of them.'),
          )
        else
          for (final k in widget.organized)
            KeyRow(
              binding: k,
              current: _lookNow(mod, k.section),
              enabled: can,
              busy: _busy == k.section,
              picture: k != main && has(k.section)
                  ? _look(k, _lookNow(mod, k.section) ?? -1)
                  : null,
              onPress: ({bool reverse = false}) => _press(k, reverse: reverse),
              onSelect: (i) => _select(k, i),
              onPick: () => _pick(k, _lookNow(mod, k.section)),
            ),
      ],
    );
  }
}
