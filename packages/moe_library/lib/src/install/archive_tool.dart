import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// An install that cannot go ahead. Nothing in the Mods folder changed.
final class InstallException implements Exception {
  const InstallException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One entry of an archive listing, path as stored (either slash).
final class ArchiveEntry {
  const ArchiveEntry(
    this.path, {
    required this.isDir,
    this.size,
    this.encrypted = false,
  });

  final String path;
  final bool isDir;
  final int? size;
  final bool encrypted;
}

/// An external program that lists and unpacks archives. We do not unpack
/// in-process: 7-Zip and bsdtar handle every format mods ship in (zip, 7z,
/// rar), odd encodings and broken archives better than we would.
sealed class ArchiveTool {
  const ArchiveTool(this.executable);

  final String executable;

  String get name;

  Future<List<ArchiveEntry>> list(String archive);

  /// Unpacks everything into [dest], which must exist and be empty.
  Future<void> extract(String archive, String dest);

  /// Finds 7-Zip (or a 7z-compatible build such as NanaZip), else the
  /// bsdtar that ships with Windows 10 1803+. [sevenZip] overrides the
  /// search.
  static Future<ArchiveTool?> find({String? sevenZip}) async {
    if (sevenZip != null && await File(sevenZip).exists()) {
      return SevenZipTool(sevenZip);
    }
    final env = Platform.environment;
    final candidates = [
      for (final dir in (env['PATH'] ?? '').split(';'))
        if (dir.trim().isNotEmpty) p.join(dir.trim(), '7z.exe'),
      for (final key in ['ProgramFiles', 'ProgramFiles(x86)', 'ProgramW6432'])
        if (env[key] case final dir?) p.join(dir, '7-Zip', '7z.exe'),
    ];
    for (final c in candidates) {
      // App execution aliases (NanaZip) are reparse points: exists() on the
      // link itself is what works for them.
      if (await FileSystemEntity.type(c, followLinks: false) !=
          FileSystemEntityType.notFound) {
        return SevenZipTool(c);
      }
    }
    final windir = env['SystemRoot'] ?? env['windir'] ?? r'C:\Windows';
    final tar = p.join(windir, 'System32', 'tar.exe');
    if (await File(tar).exists()) return BsdTarTool(tar);
    return null;
  }
}

final class SevenZipTool extends ArchiveTool {
  const SevenZipTool(super.executable);

  @override
  String get name => '7-Zip';

  // A made-up password: encrypted archives fail at once instead of asking.
  static const _noPassword = '-pmmm-no-password';

  @override
  Future<List<ArchiveEntry>> list(String archive) async {
    final r = await _run(executable, [
      'l',
      '-slt',
      '-sccUTF-8',
      _noPassword,
      '--',
      archive,
    ], utf8);
    if (r.exitCode != 0) throw _failure('read', archive, r);
    final entries = <ArchiveEntry>[];
    final lines = r.stdout.split(RegExp(r'\r?\n'));
    final start = lines.indexWhere((l) => l.startsWith('----------'));
    Map<String, String> block = {};
    void flush() {
      final path = block['Path'];
      if (path != null) {
        entries.add(
          ArchiveEntry(
            path,
            isDir:
                block['Folder'] == '+' ||
                (block['Attributes'] ?? '').startsWith('D'),
            size: int.tryParse(block['Size'] ?? ''),
            encrypted: block['Encrypted'] == '+',
          ),
        );
      }
      block = {};
    }

    for (final line in lines.skip(start < 0 ? lines.length : start + 1)) {
      if (line.trim().isEmpty) {
        flush();
        continue;
      }
      final eq = line.indexOf(' = ');
      if (eq > 0) block[line.substring(0, eq)] = line.substring(eq + 3);
    }
    flush();
    return entries;
  }

  @override
  Future<void> extract(String archive, String dest) async {
    final r = await _run(executable, [
      'x',
      '-y',
      '-bd',
      '-sccUTF-8',
      _noPassword,
      '-o$dest',
      '--',
      archive,
    ], utf8);
    // 1 = warnings (some files skipped); the result is checked afterwards.
    if (r.exitCode > 1) throw _failure('unpack', archive, r);
  }
}

final class BsdTarTool extends ArchiveTool {
  const BsdTarTool(super.executable);

  @override
  String get name => 'Windows tar';

  @override
  Future<List<ArchiveEntry>> list(String archive) async {
    final r = await _run(executable, ['-tf', archive], systemEncoding);
    if (r.exitCode != 0) throw _failure('read', archive, r);
    return [
      for (final line in r.stdout.split(RegExp(r'\r?\n')))
        if (line.isNotEmpty)
          ArchiveEntry(line, isDir: line.endsWith('/') || line.endsWith(r'\')),
    ];
  }

  @override
  Future<void> extract(String archive, String dest) async {
    // bsdtar refuses absolute paths and `..` unless told otherwise (-P).
    final r = await _run(executable, [
      '-xf',
      archive,
      '-C',
      dest,
    ], systemEncoding);
    if (r.exitCode != 0) throw _failure('unpack', archive, r);
  }
}

typedef _Result = ({int exitCode, String stdout, String stderr});

Future<_Result> _run(
  String exe,
  List<String> args,
  Encoding encoding, {
  Duration timeout = const Duration(minutes: 15),
}) async {
  final Process proc;
  try {
    proc = await Process.start(exe, args);
  } on ProcessException catch (e) {
    throw InstallException('Cannot start ${p.basename(exe)}: ${e.message}');
  }
  unawaited(proc.stdin.close()); // Never wait for typed input.
  final out = proc.stdout.transform(encoding.decoder).join();
  final err = proc.stderr.transform(encoding.decoder).join();
  final int code;
  try {
    code = await proc.exitCode.timeout(timeout);
  } on TimeoutException {
    proc.kill();
    throw InstallException(
      '${p.basename(exe)} took longer than ${timeout.inMinutes} minutes.',
    );
  }
  return (exitCode: code, stdout: await out, stderr: await err);
}

InstallException _failure(String verb, String archive, _Result r) {
  final text = '${r.stderr}\n${r.stdout}';
  final name = p.basename(archive);
  if (RegExp(
    r'wrong password|encrypted|passphrase',
    caseSensitive: false,
  ).hasMatch(text)) {
    return InstallException(
      '$name is password-protected. Unpack it yourself, then install the '
      'folder.',
    );
  }
  final detail = text
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where(
        (l) => RegExp(
          r'error|cannot|can not|unsupported|not',
          caseSensitive: false,
        ).hasMatch(l),
      )
      .take(3)
      .join(' ');
  return InstallException(
    'Could not $verb $name'
    '${detail.isEmpty ? ' (exit code ${r.exitCode})' : ': $detail'}',
  );
}
