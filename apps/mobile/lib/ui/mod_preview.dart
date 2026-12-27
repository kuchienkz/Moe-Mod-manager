import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_sync/client.dart';

/// Loads the preview from the PC once per mod revision; keeps showing the
/// last one while offline.
class ModPreview extends StatefulWidget {
  const ModPreview({
    super.key,
    required this.mod,
    required this.client,
    this.width = 384,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });

  final ModSummary mod;

  /// Width asked from the PC, in pixels.
  final int width;
  final BoxFit fit;
  final Alignment alignment;
  final SyncClient client;

  @override
  State<ModPreview> createState() => _ModPreviewState();
}

class _ModPreviewState extends State<ModPreview> {
  Uint8List? _bytes;
  int? _loadedRev;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ModPreview old) {
    super.didUpdateWidget(old);
    if (_loadedRev != widget.mod.rev ||
        (_bytes == null && widget.client.status == LinkStatus.online)) {
      _load();
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    final rev = widget.mod.rev;
    final bytes = await widget.client.preview(
      widget.mod.gameId,
      widget.mod.id,
      width: widget.width,
    );
    _loading = false;
    if (!mounted) return;
    setState(() {
      if (bytes != null) {
        _bytes = Uint8List.fromList(bytes);
        _loadedRev = rev;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) {
      return ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: const MoeIcon(MoeIcons.picture),
      );
    }
    return Image.memory(
      bytes,
      fit: widget.fit,
      alignment: widget.alignment,
      gaplessPlayback: true,
    );
  }
}

/// A small picture for a group of [mods]: of one that is on, if it has one.
WidgetBuilder? groupPicture(Iterable<ModSummary> mods, SyncClient client) {
  final mod =
      mods.where((m) => m.active && m.hasPreview).firstOrNull ??
      mods.where((m) => m.hasPreview).firstOrNull;
  return mod == null
      ? null
      : (_) => ModPreview(
          key: ValueKey(mod.id),
          mod: mod,
          client: client,
          width: 160,
          alignment: const Alignment(0, -0.92),
        );
}

/// Gives a character's id the picture of one of its [mods].
WidgetBuilder? Function(String characterId) characterPictures(
  List<ModSummary> mods,
  SyncClient client,
) =>
    (id) => groupPicture(mods.where((m) => m.characterId == id), client);

/// The PC's picture of one key look ([ModSummary.looks]); loads again when
/// the PC rebuilds the pictures. Index -1, or a look with no picture of its
/// own, shows the key's default look.
class LookPicture extends StatelessWidget {
  const LookPicture({
    super.key,
    required this.mod,
    required this.client,
    required this.section,
    required this.index,
    this.width = 160,
  });

  final ModSummary mod;
  final SyncClient client;
  final String section;
  final int index;
  final int width;

  @override
  Widget build(BuildContext context) {
    final look = mod.lookOf(section, index);
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: _PcPicture(
        client: client,
        wanted: look == null
            ? null
            : '${mod.id}|${mod.looksStamp}|${look.section}|${look.index}',
        load: () => client.look(
          mod.gameId,
          mod.id,
          look!.section,
          look.index,
          width: width,
        ),
        missing: MoeIcon(MoeIcons.picture, color: scheme.outline),
      ),
    );
  }
}

/// The PC's picture of an item of a mod's in-game menu.
class MenuPicture extends StatelessWidget {
  const MenuPicture({
    super.key,
    required this.mod,
    required this.client,
    required this.item,
  });

  final ModSummary mod;
  final SyncClient client;
  final MenuItem item;

  @override
  Widget build(BuildContext context) => _PcPicture(
    client: client,
    wanted: item.hasIcon ? '${mod.id}|${mod.menuStamp}|${item.id}' : null,
    load: () => client.menuPicture(mod.gameId, mod.id, item.id),
    missing: const SizedBox.shrink(),
  );
}

/// A mod's menu as the game draws it, from the PC: asked again when the menu
/// changed.
class MenuInGame extends StatefulWidget {
  const MenuInGame({
    super.key,
    required this.mod,
    required this.menu,
    required this.client,
    required this.busy,
    required this.onSet,
  });

  final ModSummary mod;
  final ModMenu menu;
  final SyncClient client;
  final String? busy;
  final void Function(MenuItem item, double? value)? onSet;

  @override
  State<MenuInGame> createState() => _MenuInGameState();
}

class _MenuInGameState extends State<MenuInGame> {
  MenuView? _view;

  /// What was asked for last, if the PC could answer.
  String? _asked;
  bool _loading = false;

  /// Changes with everything the picture depends on.
  String get _wanted =>
      '${widget.mod.id}|${widget.mod.menuStamp}|${widget.mod.menuState}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MenuInGame old) {
    super.didUpdateWidget(old);
    if (old.mod.id != widget.mod.id) _view = null;
    if (_asked != _wanted) _load();
  }

  Future<void> _load() async {
    if (widget.client.status != LinkStatus.online) return;
    final wanted = _asked = _wanted;
    _loading = true;
    final view = await widget.client.menuView(widget.mod.gameId, widget.mod.id);
    if (!mounted || wanted != _wanted) return;
    setState(() {
      _loading = false;
      if (view != null) {
        _view = view;
      } else if (widget.client.status != LinkStatus.online) {
        _asked = null; // Asked again once the PC is back.
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final view = _view;
    if (view == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          _loading
              ? 'Loading…'
              : _asked == null
              ? 'The PC is offline.'
              : 'The PC cannot show this menu. Is the app there up to date?',
          textAlign: TextAlign.center,
        ),
      );
    }
    return MenuCanvas(
      view: view,
      menu: widget.menu,
      values: widget.mod.menuState,
      busy: widget.busy,
      onSet: widget.onSet,
      picture: (texture, pixels) => _PcPicture(
        client: widget.client,
        wanted: '${widget.mod.id}|${widget.mod.menuStamp}|$texture|$pixels',
        load: () => widget.client.menuTexture(
          widget.mod.gameId,
          widget.mod.id,
          texture,
          width: pixels,
        ),
        fit: BoxFit.fill,
        missing: const SizedBox.shrink(),
      ),
    );
  }
}

/// Loads a picture from the PC once for each [wanted]; keeps showing the
/// last one while offline.
class _PcPicture extends StatefulWidget {
  const _PcPicture({
    required this.client,
    required this.wanted,
    required this.load,
    required this.missing,
    this.fit = BoxFit.contain,
  });

  final SyncClient client;

  /// What the picture depends on; null: there is none.
  final String? wanted;
  final Future<List<int>?> Function() load;
  final Widget missing;
  final BoxFit fit;

  @override
  State<_PcPicture> createState() => _PcPictureState();
}

class _PcPictureState extends State<_PcPicture> {
  Uint8List? _bytes;
  String? _loaded;
  String? _loading;

  /// The PC does not have this one. Asked again only after it was away.
  String? _refused;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_PcPicture old) {
    super.didUpdateWidget(old);
    final online = widget.client.status == LinkStatus.online;
    if (!online) _refused = null;
    if (_loaded != widget.wanted || (_bytes == null && online)) _load();
  }

  Future<void> _load() async {
    final wanted = widget.wanted;
    if (wanted == null) {
      // Called from initState or didUpdateWidget: build follows.
      _bytes = null;
      _loaded = null;
      return;
    }
    if (_loading == wanted || _refused == wanted) return;
    _loading = wanted;
    final bytes = await widget.load();
    if (_loading == wanted) _loading = null;
    if (!mounted || wanted != widget.wanted) return;
    setState(() {
      if (bytes != null) {
        _bytes = Uint8List.fromList(bytes);
        _loaded = wanted;
      } else if (widget.client.status == LinkStatus.online) {
        _refused = wanted;
      }
    });
  }

  @override
  Widget build(BuildContext context) => switch (_bytes) {
    null => widget.missing,
    final bytes => Image.memory(
      bytes,
      fit: widget.fit,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
    ),
  };
}
