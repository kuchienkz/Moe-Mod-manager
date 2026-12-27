import 'package:path/path.dart' as p;

/// Checks for files that come from the internet.
abstract final class InstallSafety {
  /// Most bytes an archive may unpack to, and most entries. Real mods are
  /// a few hundred MB; this stops archive bombs.
  static const maxBytes = 16 * 1024 * 1024 * 1024;
  static const maxEntries = 100000;

  /// File types that run code. A mod is textures, buffers and `.ini`
  /// files; none of these belong in one.
  static const riskyExtensions = {
    '.exe', '.dll', '.sys', '.com', '.scr', '.cpl', '.msi', '.msp', //
    '.bat', '.cmd', '.ps1', '.psm1', '.vbs', '.vbe', '.js', '.jse', '.wsf',
    '.wsh', '.hta', '.lnk', '.url', '.reg', '.jar', '.py', '.pyw', '.asi',
  };

  static const _reserved = {
    'con', 'prn', 'aux', 'nul', //
    'com1', 'com2', 'com3', 'com4', 'com5', 'com6', 'com7', 'com8', 'com9',
    'lpt1', 'lpt2', 'lpt3', 'lpt4', 'lpt5', 'lpt6', 'lpt7', 'lpt8', 'lpt9',
  };

  /// The entry's path as `/`-separated segments, or null if it could land
  /// outside the folder it is unpacked into: absolute, drive-relative,
  /// `..`, alternate data streams, device names.
  static String? safeEntryPath(String raw) {
    final path = raw.replaceAll(r'\', '/');
    if (path.startsWith('/') || path.contains(':')) return null;
    final parts = [
      for (final s in path.split('/'))
        if (s.isNotEmpty && s != '.') s,
    ];
    if (parts.isEmpty) return null;
    for (final s in parts) {
      if (s == '..') return null;
      final stem = s.split('.').first.trim().toLowerCase();
      if (_reserved.contains(stem)) return null;
    }
    return parts.join('/');
  }

  static bool isRisky(String path) =>
      riskyExtensions.contains(p.extension(path).toLowerCase());

  /// Archive clutter that is never part of a mod.
  static bool isJunk(String name) {
    final n = name.toLowerCase();
    return n == '__macosx' ||
        n == '.ds_store' ||
        n == 'thumbs.db' ||
        n == 'desktop.ini';
  }

  static final _run = RegExp(r'^\s*run\s*=\s*(.+?)\s*$', caseSensitive: false);
  static final _knownRun = RegExp(
    r'^(commandlist|customshader|builtincommandlist|builtincustomshader)',
    caseSensitive: false,
  );

  /// `run =` lines that call something other than 3DMigoto command lists
  /// and shaders, as `line number: text`. Shown for review, not blocked.
  static List<String> unusualRunLines(String ini) {
    final found = <String>[];
    final lines = ini.split(RegExp(r'\r?\n'));
    for (var i = 0; i < lines.length; i++) {
      final m = _run.firstMatch(lines[i]);
      if (m != null && !_knownRun.hasMatch(m.group(1)!)) {
        found.add('${i + 1}: ${lines[i].trim()}');
      }
    }
    return found;
  }

  /// [name] made safe as a Windows folder name.
  static String folderName(String name) {
    var n = name
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .trim()
        .replaceAll(RegExp(r'[. ]+$'), '');
    if (n.isEmpty || _reserved.contains(n.split('.').first.toLowerCase())) {
      n = 'Mod${n.isEmpty ? '' : ' $n'}';
    }
    return n;
  }
}
