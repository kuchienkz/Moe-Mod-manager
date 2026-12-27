import 'package:moe_core/moe_core.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sources/moe_sources.dart';

import 'demo_pictures.dart';

/// What the demo shows: a made-up game, its characters and mods, and a
/// made-up mod site. Plain data; the pretend PC (`demo_pc_io.dart`) and
/// the demo mod source (`demo_source.dart`) both read it. No real game,
/// character or mod is named.
abstract final class DemoLibrary {
  static const gameId = 'demo';
  static const sourceId = 'demo';
  static const pcName = 'Demo PC';
  static const pcId = 'demo-pc';

  static const characters = [
    GameCharacter('mira', 'Mira'),
    GameCharacter('juno', 'Juno'),
    GameCharacter('pip', 'Pip'),
    GameCharacter('tavi', 'Tavi'),
    GameCharacter('rook', 'Rook'),
    GameCharacter('nell', 'Nell'),
  ];

  static const game = GameDefinition(
    id: gameId,
    name: 'Demo Garden',
    short: 'Demo',
    importer: 'Demo',
    executables: [],
    categories: ['character', 'other'],
    characters: characters,
    accent: 0x14B8A6,
  );

  /// The mod with key looks drawn as pictures, and its key's section.
  static const lookMod = 'pip-raincoat';
  static const lookSection = 'KeyColor';
  static const lookCount = 3;

  /// The picture of [modId]'s look [index] (-1: its own picture).
  static int pictureOf(String modId, [int index = -1]) =>
      modId.codeUnits.fold(0, (a, c) => (a * 31 + c) % 997) + 3 * (index + 1);

  static ModSummary _mod(
    String id,
    String who,
    String name, {
    bool on = false,
    String ini = '',
    Map<String, int> keyState = const {},
    List<LookSummary> looks = const [],
    ModMenu? menu,
  }) {
    final character = characters.firstWhere((c) => c.id == who);
    return ModSummary(
      id: id,
      gameId: gameId,
      name: name,
      relativePath: 'Characters/${character.name}/$name',
      groupPath: 'Characters/${character.name}',
      category: 'character',
      characterId: who,
      enabled: on,
      rev: 1,
      hasPreview: true,
      keyBindings: ini.isEmpty
          ? const []
          : [
              for (final k in MigotoIni.parse(ini).keyBindings)
                k.inFile('$name.ini'),
            ],
      keyState: keyState,
      looks: looks,
      looksStamp: looks.isEmpty ? null : 1,
      menu: menu,
      menuState: menu == null ? const {} : menuDefaults,
    );
  }

  static const _jacketIni = '''
[KeyJacket]
key = 1
type = cycle
\$jacket = 0,1

[KeyHat]
key = 2
type = toggle
\$hat = 0,1
''';

  static const _colorIni = '''
[KeyColor]
key = 3
back = shift 3
type = cycle
\$color = 0,1,2
''';

  /// The mod with an in-game menu.
  static const menuMod = 'tavi-explorer';

  static const _menu = ModMenu(
    file: 'ExplorerGear.ini',
    openKeys: ['no_modifiers H'],
    items: [
      MenuItem(
        id: 'hat',
        label: 'Hat',
        kind: MenuItemKind.button,
        values: [0, 1],
        off: [0],
        group: 'Outfit',
      ),
      MenuItem(
        id: 'scarf',
        label: 'Scarf',
        kind: MenuItemKind.button,
        values: [0, 1],
        off: [0],
        group: 'Outfit',
      ),
      MenuItem(
        id: 'gloves',
        label: 'Gloves',
        kind: MenuItemKind.button,
        values: [0, 1],
        off: [0],
        group: 'Outfit',
      ),
      MenuItem(
        id: 'boots',
        label: 'Boots',
        kind: MenuItemKind.button,
        values: [0, 1, 2],
        group: 'Outfit',
      ),
      MenuItem(
        id: 'glow',
        label: 'Lantern glow',
        kind: MenuItemKind.slider,
        values: [0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1],
        group: 'Extras',
        section: 1,
      ),
      MenuItem(
        id: menuReset,
        label: 'Reset',
        kind: MenuItemKind.action,
        group: 'Extras',
        section: 1,
        row: 1,
      ),
    ],
  );

  /// The menu's action: puts everything back to [menuDefaults].
  static const menuReset = 'action:0';
  static const menuDefaults = <String, double>{
    'hat': 1,
    'scarf': 0,
    'gloves': 1,
    'boots': 0,
    'glow': 0.6,
  };

  /// The library the pretend PC starts with. Two Mira mods are both on,
  /// so "Needs attention" has a clash to show.
  static List<ModSummary> mods() => [
    _mod('mira-summer', 'mira', 'Summer Dress', on: true, ini: _jacketIni),
    _mod('mira-knight', 'mira', 'Knight Armor', on: true),
    _mod('mira-cozy', 'mira', 'Cozy Sweater'),
    _mod('juno-lab', 'juno', 'Lab Coat', on: true),
    _mod('juno-garden', 'juno', 'Garden Apron'),
    _mod(
      lookMod,
      'pip',
      'Raincoat',
      on: true,
      ini: _colorIni,
      keyState: const {lookSection: 0},
      looks: [
        for (var i = 0; i < lookCount; i++)
          LookSummary(section: lookSection, index: i, isDefault: i == 0),
      ],
    ),
    _mod('tavi-festival', 'tavi', 'Festival Robe'),
    _mod(menuMod, 'tavi', 'Explorer Gear', on: true, menu: _menu),
    _mod('rook-tux', 'rook', 'Night Suit'),
    _mod('nell-star', 'nell', 'Starlight Cape', on: true, ini: _jacketIni),
  ];

  /// Profiles: names and the mods each turns on.
  static const profiles = {
    'everyday': (
      'Everyday',
      ['mira-cozy', 'juno-garden', 'pip-raincoat', 'tavi-explorer'],
    ),
    'party': (
      'Party night',
      ['mira-summer', 'tavi-festival', 'rook-tux', 'nell-star'],
    ),
  };

  static final _start = DateTime(2026, 12, 1);

  /// The made-up mod site: one entry per item.
  static final List<SourceItem> catalog = [
    for (final (i, (who, name, author)) in const [
      ('mira', 'Rainy Day Hoodie', 'Lumi'),
      ('mira', 'Tea Party Dress', 'Kesto'),
      ('juno', 'Starry Pajamas', 'Lumi'),
      ('juno', 'Field Researcher', 'Orbo'),
      ('pip', 'Sunflower Overalls', 'Kesto'),
      ('pip', 'Tiny Captain', 'Mossy'),
      ('tavi', 'Snow Lantern Coat', 'Orbo'),
      ('tavi', 'Beach Day', 'Mossy'),
      ('rook', 'Librarian Vest', 'Lumi'),
      ('rook', 'Autumn Scarf', 'Kesto'),
      ('nell', 'Moon Garden Gown', 'Orbo'),
      ('nell', 'Street Painter', 'Mossy'),
      ('mira', 'Winter Mittens', 'Orbo'),
      ('juno', 'Picnic Basket', 'Kesto'),
      ('pip', 'Kite Flyer', 'Lumi'),
      ('tavi', 'Night Market', 'Mossy'),
    ].indexed)
      _item(i, who, name, author),
  ];

  static SourceItem _item(int i, String who, String name, String author) {
    final id = '${101 + i}';
    final character = characters.firstWhere((c) => c.id == who).name;
    final updated = _start.add(Duration(days: 20 - i));
    final seed = 40 + i * 3;
    return SourceItem(
      sourceId: sourceId,
      id: id,
      name: '$character $name',
      pageUrl: Uri(scheme: 'demo', path: 'mod/$id'),
      author: author,
      thumbnailUrl: DemoPicture.uri(seed),
      category: character,
      likes: 240 - i * 13,
      views: 5200 - i * 290,
      updatedAt: updated,
      gameId: gameId,
      images: [DemoPicture.uri(seed), DemoPicture.uri(seed + 1)],
      description:
          'A made-up mod for the demo. Nothing is downloaded: the demo '
          'PC pretends to install it.',
      version: '1.${i % 3}',
      downloads: 900 - i * 40,
      files: [
        SourceFile(
          id: '${id}2',
          name: '${name.replaceAll(' ', '')}_v1.${i % 3}.zip',
          downloadUrl: Uri(scheme: 'demo', path: 'file/${id}2'),
          size: 2400000 + i * 130000,
          addedAt: updated,
          version: '1.${i % 3}',
          scanResult: 'clean',
        ),
        SourceFile(
          id: '${id}1',
          name: '${name.replaceAll(' ', '')}_v1.0.zip',
          downloadUrl: Uri(scheme: 'demo', path: 'file/${id}1'),
          size: 2300000 + i * 120000,
          addedAt: updated.subtract(const Duration(days: 30)),
          version: '1.0',
          scanResult: 'clean',
        ),
      ],
    );
  }

  static SourceItem? itemById(String id) =>
      catalog.where((i) => i.id == id).firstOrNull;

  /// One finished download, so the Downloads page is not empty.
  static List<DownloadInfo> downloads() => [
    DownloadInfo(
      id: 'demo-dl-1',
      origin: DownloadOrigin.pc,
      title: 'Nell Starlight Cape',
      sourceId: sourceId,
      itemId: '100',
      status: DownloadStatus.done,
      at: _start,
      fileName: 'StarlightCape_v1.0.zip',
    ),
  ];
}
