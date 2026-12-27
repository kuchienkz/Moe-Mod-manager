import '../ini/key_spec.dart';

/// The menu a mod draws in the game (opened with a hotkey, used with the
/// mouse), as the apps show it: its buttons and sliders, in its own order.
/// Read from the mod's ini by `MenuReader`.
final class ModMenu {
  const ModMenu({
    required this.file,
    required this.items,
    this.openKeys = const [],
  });

  /// The ini file, relative to the mod folder (`/`-separated).
  final String file;

  /// Raw key specs that open it in the game.
  final List<String> openKeys;

  final List<MenuItem> items;

  /// The key to press in the game to see it, e.g. `H`.
  String? get openLabel {
    for (final k in openKeys) {
      if (KeySpec.tryParse(k) case final spec?) return spec.label;
    }
    // Only modifiers, such as `CTRL ALT`.
    final words = [
      for (final w in openKeys.firstOrNull?.split(RegExp(r'\s+')) ?? const [])
        if (w.isNotEmpty && !w.toLowerCase().startsWith('no_'))
          w[0].toUpperCase() + w.substring(1).toLowerCase(),
    ];
    return words.isEmpty ? null : words.join('+');
  }

  MenuItem? item(String id) {
    for (final i in items) {
      if (i.id == id) return i;
    }
    return null;
  }

  /// The items by [MenuItem.section], each section's rows in order.
  List<MenuSection> get sections {
    final out = <MenuSection>[];
    int? section, row;
    for (final i in items) {
      if (i.section != section) {
        out.add(MenuSection(i.group, []));
        row = null;
      }
      if (i.row != row) out.last.rows.add([]);
      out.last.rows.last.add(i);
      (section, row) = (i.section, i.row);
    }
    return out;
  }

  Map<String, Object?> toJson() => {
    'file': file,
    if (openKeys.isNotEmpty) 'openKeys': openKeys,
    'items': [for (final i in items) i.toJson()],
  };

  factory ModMenu.fromJson(Map<String, Object?> json) => ModMenu(
    file: json['file']! as String,
    openKeys: (json['openKeys'] as List?)?.cast<String>() ?? const [],
    items: [
      for (final i in json['items']! as List)
        MenuItem.fromJson((i as Map).cast<String, Object?>()),
    ],
  );
}

/// Items the mod shows together, with the name it gives them if known.
final class MenuSection {
  const MenuSection(this.title, this.rows);
  final String? title;
  final List<List<MenuItem>> rows;
}

enum MenuItemKind {
  /// Steps through [MenuItem.values].
  button,

  /// Any value from the first to the last of [MenuItem.values].
  slider,

  /// Does something once (such as "undress"); has no value of its own.
  action,
}

final class MenuItem {
  const MenuItem({
    required this.id,
    required this.label,
    required this.kind,
    this.values = const [],
    this.off = const [],
    this.group,
    this.section = 0,
    this.row = 0,
    this.hasIcon = false,
  });

  /// The variable it changes (no `$`), or `action:n`.
  final String id;

  /// A readable name, from the variable or its picture.
  final String label;
  final MenuItemKind kind;

  /// The values it can have: every one in click order for a button, the
  /// stops for a slider, none for an action.
  final List<double> values;

  /// The [values] the menu draws as switched off. Empty when it does not
  /// tell on from off.
  final List<double> off;

  /// The heading the mod's author put above it.
  final String? group;

  /// Items with the same number stand together.
  final int section;
  final int row;

  /// It has a picture, served by the PC.
  final bool hasIcon;

  MenuItem withIcon(bool hasIcon) => hasIcon == this.hasIcon
      ? this
      : MenuItem(
          id: id,
          label: label,
          kind: kind,
          values: values,
          off: off,
          group: group,
          section: section,
          row: row,
          hasIcon: hasIcon,
        );

  /// Two values, one of them drawn as off.
  bool get isSwitch =>
      kind == MenuItemKind.button && values.length == 2 && off.length == 1;

  /// Whether [value] is an "on" one; null when the menu does not tell.
  bool? isOn(double? value) =>
      value == null || off.isEmpty ? null : !off.contains(value);

  /// Where [value] is in [values] (the nearest, for a slider); -1: nowhere.
  int indexOf(double? value) {
    if (value == null || values.isEmpty) return -1;
    var best = 0;
    for (var i = 1; i < values.length; i++) {
      if ((values[i] - value).abs() < (values[best] - value).abs()) best = i;
    }
    if (kind == MenuItemKind.slider) return best;
    return (values[best] - value).abs() < 1e-4 ? best : -1;
  }

  /// The value one click after [value].
  double after(double? value) => values[(indexOf(value) + 1) % values.length];

  /// [value] in words: "On", "2 of 3", "50%". Null for an action, or a
  /// switch the app cannot tell about.
  String? stateText(double? value) {
    final at = indexOf(value);
    if (kind == MenuItemKind.slider) {
      return at < 0 || values.length < 2
          ? null
          : '${(at / (values.length - 1) * 100).round()}%';
    }
    if (kind == MenuItemKind.action) return null;
    if (isSwitch) {
      return switch (isOn(value)) {
        true => 'On',
        false => 'Off',
        null => null,
      };
    }
    return at < 0 ? '${values.length} looks' : '${at + 1} of ${values.length}';
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'kind': kind.name,
    if (values.isNotEmpty) 'values': values,
    if (off.isNotEmpty) 'off': off,
    'group': ?group,
    if (section != 0) 'section': section,
    if (row != 0) 'row': row,
    if (hasIcon) 'icon': true,
  };

  static List<double> _doubles(Object? json) => [
    for (final v in (json as List?) ?? const []) (v as num).toDouble(),
  ];

  factory MenuItem.fromJson(Map<String, Object?> json) => MenuItem(
    id: json['id']! as String,
    label: json['label']! as String,
    kind: MenuItemKind.values.asNameMap()[json['kind']] ?? MenuItemKind.action,
    values: _doubles(json['values']),
    off: _doubles(json['off']),
    group: json['group'] as String?,
    section: (json['section'] as int?) ?? 0,
    row: (json['row'] as int?) ?? 0,
    hasIcon: (json['icon'] as bool?) ?? false,
  );
}
