import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_ui/moe_ui.dart';
import 'package:path/path.dart' as p;

/// The cover picked in the install dialog: a picture from the mod's page,
/// or with a null [image] the built 3D picture.
final class InstallCover {
  const InstallCover(this.image);

  final Uri? image;
}

/// Asks where and how to install [plan]. [onInstall] does the install and
/// returns an error message (shown in the dialog), or null to close it.
/// With [images] (the pictures on the mod's page), the dialog asks which
/// becomes the cover, the first by default, or the built 3D picture; else
/// [onInstall] gets no cover. It also gets the character made with "New
/// character…" if the mod goes in that one's folder. Returns true if the mod was installed.
Future<bool> showInstallDialog(
  BuildContext context, {
  required GameDefinition game,
  required InstallPlan plan,
  required List<LibraryMod> library,
  required Future<ErrorReport?> Function(
    InstallChoice choice,
    InstallCover? cover,
    GameCharacter? newCharacter,
  )
  onInstall,
  List<Uri> images = const [],
  SourceLink? link,
  String? sourceName,
  String? name,
  String? parent,
  SourceLink? Function(String url)? parseLink,
  List<String> sharedFolders = const [],
  GameCharacter? newCharacter,
  WidgetBuilder? Function(String characterId)? picture,
}) async {
  final done = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _InstallDialog(
      game: game,
      plan: plan,
      library: library,
      onInstall: onInstall,
      link: link,
      sourceName: sourceName,
      name: name,
      parent: parent,
      parseLink: parseLink,
      sharedFolders: sharedFolders,
      newCharacter: newCharacter,
      images: images,
      picture: picture,
    ),
  );
  return done ?? false;
}

class _InstallDialog extends StatefulWidget {
  const _InstallDialog({
    required this.game,
    required this.plan,
    required this.library,
    required this.onInstall,
    this.link,
    this.sourceName,
    this.name,
    this.parent,
    this.parseLink,
    this.sharedFolders = const [],
    this.newCharacter,
    this.images = const [],
    this.picture,
  });

  final GameDefinition game;
  final InstallPlan plan;
  final List<LibraryMod> library;
  final Future<ErrorReport?> Function(
    InstallChoice choice,
    InstallCover? cover,
    GameCharacter? newCharacter,
  )
  onInstall;

  /// Pictures on the mod's page, offered as the cover.
  final List<Uri> images;

  /// Where the archive was downloaded from.
  final SourceLink? link;
  final String? sourceName;

  /// Folder name to suggest instead of the archive's, e.g. the title of
  /// the mod's page.
  final String? name;

  /// Folder to suggest instead of the plan's, e.g. one picked on the
  /// phone. Not used for an update, which stays where the old mod is.
  final String? parent;

  /// Reads a pasted mod page link; null hides the field.
  final SourceLink? Function(String url)? parseLink;

  /// Folders from the shared list (`Characters/<Name>`), offered even
  /// before they exist.
  final List<String> sharedFolders;

  /// A character to add if the mod goes in its folder, picked before the
  /// dialog opened (on the phone).
  final GameCharacter? newCharacter;

  /// Shows one of a character's mods, if one has a picture.
  final WidgetBuilder? Function(String characterId)? picture;

  @override
  State<_InstallDialog> createState() => _InstallDialogState();
}

class _InstallDialogState extends State<_InstallDialog> {
  /// The source's title if there is one, else the name from the archive.
  late final String _suggested = widget.name ?? widget.plan.suggestedName;
  late final _name = TextEditingController(text: _suggested);
  final _page = TextEditingController();
  late final String _suggestedParent = widget.plan.replaces == null
      ? widget.parent ?? widget.plan.suggestedParent
      : widget.plan.suggestedParent;
  late String _parent = _suggestedParent;
  late bool _replace = widget.plan.replaces != null;
  late bool _enabled = widget.plan.replaces?.enabled ?? true;
  bool _includeRisky = false;

  /// Index into the page's pictures; one past the end is the 3D picture.
  int _cover = 0;
  bool _busy = false;
  ErrorReport? _error;

  @override
  void dispose() {
    _name.dispose();
    _page.dispose();
    super.dispose();
  }

  /// Folders made with "New folder…" in this dialog.
  final _made = <String>[];

  /// Characters made with "New character…" here, by lowercase folder.
  late final _madeCharacters = <String, GameCharacter>{
    for (final c in [?widget.newCharacter])
      MasterFolders.characterFolder(c.name).toLowerCase(): c,
  };

  /// Folders that hold mods now, lowercase.
  late final _existing = foldersInUse([
    for (final m in widget.library) m.groupRelativePath,
  ]);

  /// Folders mods can go in: the top, every folder that holds mods, the
  /// shared list, folders made here, and the suggestion. Case ignored.
  List<String> get _folders {
    final byKey = <String, String>{};
    for (final f in [
      ...widget.sharedFolders,
      '',
      widget.plan.suggestedParent,
      _suggestedParent,
      for (final m in widget.library) ?m.groupRelativePath,
      ..._made,
    ]) {
      byKey[f.toLowerCase()] = f;
    }
    return byKey.values.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  bool _isNew(String folder) =>
      folder.isNotEmpty && !_existing.contains(folder.toLowerCase());

  /// Asks where the mod goes. A folder or character made on the way is only
  /// added when the mod goes in.
  Future<void> _pickPlace() async {
    final place = await showPlacePicker(
      context,
      modName: _name.text.trim(),
      game: widget.game.withCharacters([..._madeCharacters.values]),
      folders: _folders,
      modFolders: [for (final m in widget.library) m.groupRelativePath],
      current: _parent,
      picture: widget.picture,
    );
    if (place == null || !mounted) return;
    final path = place.folder!;
    if (place.made case final character?) {
      _madeCharacters[path.toLowerCase()] = character;
    }
    final known = _folders
        .where((f) => f.toLowerCase() == path.toLowerCase())
        .firstOrNull;
    setState(() {
      if (known == null) _made.add(path);
      _parent = known ?? path;
    });
  }

  Future<void> _install() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = ErrorReport('Give the mod a name.'));
      return;
    }
    var link = widget.link;
    final pasted = _page.text.trim();
    if (link == null && pasted.isNotEmpty) {
      link = widget.parseLink?.call(pasted);
      if (link == null) {
        setState(() => _error = ErrorReport('That is not a mod page link.'));
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onInstall(
      InstallChoice(
        name: name,
        parent: _parent,
        replace: _replace,
        includeRisky: _includeRisky,
        enabled: _enabled,
        source: link,
      ),
      widget.images.isEmpty
          ? null
          : InstallCover(
              _cover < widget.images.length ? widget.images[_cover] : null,
            ),
      _madeCharacters[_parent.toLowerCase()],
    );
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final character = plan.characterId == null
        ? null
        : widget.game.characterName(plan.characterId!);
    final mb = (plan.totalBytes / (1 << 20)).toStringAsFixed(
      plan.totalBytes < 10 << 20 ? 1 : 0,
    );

    return AlertDialog(
      title: Text(plan.replaces != null ? 'Update mod' : 'Install mod'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NamedText(
                p.basename(plan.source),
                style: theme.textTheme.titleSmall,
              ),
              if (widget.link case final l?)
                Text(
                  'From ${widget.sourceName ?? l.sourceId}, item ${l.itemId}',
                  style: small,
                ),
              NamedText(
                '${plan.fileCount} files · $mb MB · '
                '${plan.mods.length == 1 ? '1 mod' : '${plan.mods.length} mods'}'
                '${character == null ? '' : ' · looks like $character'}',
                style: small,
              ),
              if (plan.mods.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: NamedText(
                    plan.mods.map((m) => m.name).join(', '),
                    style: small,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: 'Folder name',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: _busy ? null : _pickPlace,
                borderRadius: BorderRadius.circular(4),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Put it in',
                    enabled: !_busy,
                    border: const OutlineInputBorder(),
                    suffixIcon: const Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: MoeIcon(MoeIcons.down, size: 20),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          folderLabel(_parent),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (_isNew(_parent)) Text(' new', style: small),
                    ],
                  ),
                ),
              ),
              if (plan.replaces case final old?) ...[
                const SizedBox(height: 12),
                NamedText(
                  plan.replacesSameSource
                      ? 'Installed before from the same page: ${old.name}'
                            '${old.groupRelativePath == null ? '' : ' (in ${old.groupRelativePath})'}.'
                      : plan.replacesOtherVersion
                      ? 'Looks like another version of ${old.name}'
                            '${old.groupRelativePath == null ? '' : ' (in ${old.groupRelativePath})'}.'
                      : 'A mod named ${old.name} is already installed'
                            '${old.groupRelativePath == null ? '' : ' in ${old.groupRelativePath}'}.',
                ),
                RadioGroup<bool>(
                  groupValue: _replace,
                  onChanged: (v) {
                    if (_busy || v == null) return;
                    setState(() {
                      _replace = v;
                      if (plan.replacesOtherVersion ||
                          plan.replacesSameSource) {
                        // Different names already; nothing to change.
                      } else if (!v && _name.text.trim() == _suggested) {
                        _name.text = '$_suggested (new)';
                      } else if (v) {
                        _name.text = _suggested;
                      }
                    });
                  },
                  child: const Column(
                    children: [
                      RadioListTile(
                        value: true,
                        dense: true,
                        title: Text('Replace it'),
                        subtitle: Text('Undo brings the old one back.'),
                      ),
                      RadioListTile(
                        value: false,
                        dense: true,
                        title: Text('Keep both'),
                      ),
                    ],
                  ),
                ),
              ],
              if (widget.link == null &&
                  widget.parseLink != null &&
                  !(_replace && plan.replaces?.source != null)) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _page,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: 'Mod page (optional)',
                    hintText: 'https://gamebanana.com/mods/…',
                    helperText:
                        'Paste the page you got it from, for '
                        'update checks.',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Turn on'),
                value: _enabled,
                onChanged: _busy ? null : (v) => setState(() => _enabled = v),
              ),
              if (plan.copyOf.isNotEmpty)
                _Note(
                  icon: MoeIcons.copy,
                  color: theme.colorScheme.error,
                  text:
                      'Already installed: ${plan.copyOf.map((m) => m.relativePath).join(', ')} '
                      'has the very same files.',
                ),
              if (plan.clashesWith.isNotEmpty)
                _Note(
                  icon: MoeIcons.conflict,
                  color: theme.colorScheme.tertiary,
                  text:
                      'Replaces the same parts as ${plan.clashesWith.join(', ')} '
                      '(on). Only one shows in game.',
                ),
              if (plan.riskyFiles.isNotEmpty) ...[
                _Note(
                  icon: MoeIcons.shield,
                  color: theme.colorScheme.error,
                  text:
                      '${plan.riskyFiles.length} file(s) can run programs. '
                      'Mods do not need them, so they are left out: '
                      '${plan.riskyFiles.take(5).join(', ')}'
                      '${plan.riskyFiles.length > 5 ? '…' : ''}',
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Install them anyway (I trust this mod)'),
                  value: _includeRisky,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _includeRisky = v ?? false),
                ),
              ],
              if (plan.unusualRunLines.isNotEmpty)
                _Note(
                  icon: MoeIcons.script,
                  color: theme.colorScheme.tertiary,
                  text:
                      'Unusual "run =" lines, worth a look:\n'
                      '${plan.unusualRunLines.take(4).join('\n')}',
                ),
              if (widget.images.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Cover picture', style: theme.textTheme.titleSmall),
                Text(
                  'Saved as the mod\'s preview. The 3D picture is built '
                  'from the mod\'s files.',
                  style: small,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 96,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: widget.images.length + 1,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => _CoverTile(
                      image: i < widget.images.length ? widget.images[i] : null,
                      selected: _cover == i,
                      onTap: _busy ? null : () => setState(() => _cover = i),
                    ),
                  ),
                ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: ErrorNotice(_error!),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _install,
          child: _busy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(_replace && plan.replaces != null ? 'Update' : 'Install'),
        ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.color, required this.text});

  final MoeIconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MoeIcon(icon, size: 20, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

/// Shows a spinner while [work] runs. The dialog cannot be dismissed.
/// It is removed by itself when [work] ends, even if other dialogs opened
/// or closed meanwhile.
Future<T> withProgress<T>(
  BuildContext context,
  String message,
  Future<T> Function() work,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 20),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    ),
  );
  unawaited(navigator.push(route));
  try {
    return await work();
  } finally {
    if (route.isActive) navigator.removeRoute(route);
  }
}

/// One choice of cover in the install dialog: a page picture, or with a
/// null [image] the built 3D picture.
class _CoverTile extends StatelessWidget {
  const _CoverTile({
    required this.image,
    required this.selected,
    required this.onTap,
  });

  final Uri? image;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final image = this.image;
    return Tooltip(
      message: image == null ? 'Build a 3D picture' : 'Use this picture',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 96,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 3 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: image == null
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    MoeIcon(MoeIcons.cube, color: scheme.onSurfaceVariant),
                    const SizedBox(height: 4),
                    Text(
                      '3D picture',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                )
              : Image.network(
                  image.toString(),
                  fit: BoxFit.cover,
                  cacheWidth: 192,
                  errorBuilder: (_, _, _) => MoeIcon(
                    MoeIcons.pictureBroken,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
        ),
      ),
    );
  }
}
