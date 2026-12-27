import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:moe_core/moe_core.dart';
import 'package:path/path.dart' as p;

import 'ids.dart';
import 'library_mod.dart';
import 'mod_scanner.dart' show installWorkDirName;

/// A folder rename, both paths relative to the game's Mods folder,
/// `/`-separated.
final class Rename {
  const Rename(this.from, this.to);

  final String from;
  final String to;

  Rename get inverse => Rename(to, from);

  List<String> toJson() => [from, to];

  factory Rename.fromJson(List<Object?> json) =>
      Rename(json[0]! as String, json[1]! as String);
}

enum OpStatus { pending, done, failed, undone }

/// One journaled change. A batch (profile, "disable all") is one record with
/// many renames, so it is undone in one step.
final class OpRecord {
  OpRecord({
    required this.opId,
    required this.gameId,
    required this.label,
    required this.at,
    required this.renames,
    this.undoes,
    this.status = OpStatus.pending,
    this.error,
  });

  final String opId;
  final String gameId;
  final String label;
  final DateTime at;
  final List<Rename> renames;

  /// Set on undo records: the op this one reverses.
  final String? undoes;

  OpStatus status;
  String? error;

  bool get isUndo => undoes != null;

  /// Undoing this op throws files away: it installed something from the
  /// work folder's stage, and undo sends it back there, which is cleared.
  bool get undoDiscards =>
      renames.any((r) => r.from.startsWith('$installWorkDirName/stage/'));
}

/// A change that could not be made. Nothing on disk changed.
final class ModOpException implements Exception {
  const ModOpException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The only code that renames mod folders.
///
/// Each op is written to an append-only JSON-lines journal before it runs
/// (`begin`) and after (`end`). If a rename in a batch fails, the ones
/// already done are reversed. An op found without `end` at startup (crash,
/// power loss) is rolled back. Ops run one at a time.
final class ModOps {
  ModOps._(this._journal, this._rootOf, this._ops);

  /// Opens (or creates) the journal and rolls back interrupted ops.
  /// [rootOf] gives the Mods folder for a game id, or null if unknown.
  static Future<ModOps> open(
    File journal, {
    required String? Function(String gameId) rootOf,
    int keep = 500,
  }) async {
    await journal.parent.create(recursive: true);
    final ops = await _load(journal);
    // A crash can leave a torn last line; start new lines after it.
    if (await journal.exists() && await journal.length() > 0) {
      final raf = await journal.open();
      try {
        await raf.setPosition(await raf.length() - 1);
        if ((await raf.read(1)).first != 0x0A) {
          await journal.writeAsString('\n', mode: FileMode.append, flush: true);
        }
      } finally {
        await raf.close();
      }
    }
    final self = ModOps._(journal, rootOf, ops);
    await self._recover();
    if (ops.length > keep) await self._compact(keep);
    return self;
  }

  final File _journal;
  final String? Function(String gameId) _rootOf;
  final List<OpRecord> _ops; // Oldest first.
  Future<void> _tail = Future.value();

  /// Newest first.
  List<OpRecord> get history => _ops.reversed.toList(growable: false);

  /// The op [undo] would reverse: the newest done, not-yet-undone, non-undo
  /// op, optionally for one game.
  OpRecord? undoable({String? gameId}) {
    for (final op in _ops.reversed) {
      if (gameId != null && op.gameId != gameId) continue;
      if (op.status == OpStatus.done && !op.isUndo) return op;
    }
    return null;
  }

  /// Sets each mod's own enabled state by renaming its folder. Mods already
  /// in the asked state are left alone. Returns null if nothing had to
  /// change. Throws [ModOpException] if anything failed (and was reversed).
  Future<OpRecord?> setEnabled({
    required String gameId,
    required List<({LibraryMod mod, bool enabled})> changes,
    String? label,
  }) {
    return _serial(() async {
      final root = _requireRoot(gameId);
      final renames = <Rename>[];
      for (final c in changes) {
        if (c.mod.enabled == c.enabled) continue;
        final parent = p.posix.dirname(c.mod.relativePath);
        final newName = ModFolderName.forState(
          c.mod.folderName,
          enabled: c.enabled,
        );
        final to = parent == '.' ? newName : '$parent/$newName';
        renames.add(Rename(c.mod.relativePath, to));
      }
      if (renames.isEmpty) return null;

      final name = changes.length == 1
          ? changes.single.mod.name
          : '${renames.length} mods';
      final verb = changes.every((c) => c.enabled) ? 'Enable' : 'Disable';
      final allSame =
          changes.every((c) => c.enabled) || changes.every((c) => !c.enabled);
      return _run(
        root,
        OpRecord(
          opId: newUuid(),
          gameId: gameId,
          label: label ?? (allSame ? '$verb $name' : 'Change $name'),
          at: DateTime.now(),
          renames: renames,
        ),
      );
    });
  }

  /// Runs [renames] as one journaled op (install, update, move). Missing
  /// parent folders of the targets are created. Undo reverses it like any
  /// other op. Throws [ModOpException] if anything failed (and was reversed).
  Future<OpRecord> apply({
    required String gameId,
    required String label,
    required List<Rename> renames,
  }) {
    return _serial(() async {
      final root = _requireRoot(gameId);
      return _run(
        root,
        OpRecord(
          opId: newUuid(),
          gameId: gameId,
          label: label,
          at: DateTime.now(),
          renames: renames,
        ),
      );
    });
  }

  /// Reverses [undoable]. Returns null if there is nothing to undo.
  Future<OpRecord?> undo({String? gameId}) {
    return _serial(() async {
      final target = undoable(gameId: gameId);
      if (target == null) return null;
      final root = _requireRoot(target.gameId);
      final record = OpRecord(
        opId: newUuid(),
        gameId: target.gameId,
        label: 'Undo: ${target.label}',
        at: DateTime.now(),
        renames: [for (final r in target.renames.reversed) r.inverse],
        undoes: target.opId,
      );
      final done = await _run(root, record);
      target.status = OpStatus.undone;
      return done;
    });
  }

  /// Counts up when a change starts and again when it ends. A scan that saw
  /// two different numbers may have read folders half renamed.
  int get changeCount => _changeCount;
  int _changeCount = 0;

  /// Completes when the changes asked for so far are done.
  Future<void> get idle => _tail;

  Future<OpRecord> _run(String root, OpRecord op) async {
    _changeCount++;
    try {
      return await _carryOut(root, op);
    } finally {
      _changeCount++;
    }
  }

  Future<OpRecord> _carryOut(String root, OpRecord op) async {
    // Check everything first, so a doomed batch never starts. A rename may
    // use a path an earlier one in the batch moved away (update = old out,
    // new in). Windows paths ignore case.
    // A rename may also move what an earlier one made (a case-only rename
    // goes through a temporary name).
    final freed = <String>{};
    final made = <String>{};
    for (final r in op.renames) {
      if (!made.contains(r.from.toLowerCase()) &&
          !await Directory(_abs(root, r.from)).exists()) {
        throw ModOpException('Folder not found: ${r.from}. Rescan and retry.');
      }
      if (!freed.contains(r.to.toLowerCase()) &&
          await FileSystemEntity.type(_abs(root, r.to)) !=
              FileSystemEntityType.notFound) {
        throw ModOpException('A folder named ${r.to} already exists.');
      }
      freed.add(r.from.toLowerCase());
      made.add(r.to.toLowerCase());
    }

    _ops.add(op);
    await _append({
      'e': 'begin',
      'opId': op.opId,
      'gameId': op.gameId,
      'label': op.label,
      'at': op.at.toUtc().toIso8601String(),
      'renames': [for (final r in op.renames) r.toJson()],
      if (op.undoes != null) 'undoes': op.undoes,
    });

    final done = <Rename>[];
    try {
      for (final r in op.renames) {
        final to = _abs(root, r.to);
        await Directory(p.dirname(to)).create(recursive: true);
        await _move(Directory(_abs(root, r.from)), to);
        done.add(r);
      }
    } on FileSystemException catch (e) {
      await _rollBack(root, done);
      final message = _explain(e, op);
      op
        ..status = OpStatus.failed
        ..error = message;
      await _append({
        'e': 'end',
        'opId': op.opId,
        'ok': false,
        'error': message,
      });
      throw ModOpException(message);
    }

    op.status = OpStatus.done;
    await _append({'e': 'end', 'opId': op.opId, 'ok': true});
    return op;
  }

  /// 5: access denied, 32: sharing violation (a file open elsewhere).
  static bool _inUse(FileSystemException e) =>
      e.osError?.errorCode == 5 || e.osError?.errorCode == 32;

  /// Renames [dir]. Windows refuses while any file in it is open, and the
  /// app itself reads them (a rescan after the last change, pictures), so
  /// this tries for a short while before it gives up.
  static Future<void> _move(Directory dir, String to) async {
    for (final wait in const [50, 100, 200, 400, 800]) {
      try {
        await dir.rename(to);
        return;
      } on FileSystemException catch (e) {
        if (!_inUse(e)) rethrow;
      }
      await Future<void>.delayed(Duration(milliseconds: wait));
    }
    await dir.rename(to);
  }

  /// Reverses [done] renames, newest first, skipping any already reversed.
  Future<void> _rollBack(String root, List<Rename> done) async {
    for (final r in done.reversed) {
      final to = Directory(_abs(root, r.to));
      final from = _abs(root, r.from);
      if (await to.exists() &&
          await FileSystemEntity.type(from) == FileSystemEntityType.notFound) {
        try {
          await Directory(p.dirname(from)).create(recursive: true);
          await _move(to, from);
        } on FileSystemException {
          // Best effort; the journal keeps the record for the user.
        }
      }
    }
  }

  Future<void> _recover() async {
    for (final op in _ops) {
      if (op.status != OpStatus.pending) continue;
      final root = _rootOf(op.gameId);
      final String message;
      if (root == null) {
        message = 'Interrupted; Mods folder unknown, not rolled back.';
      } else {
        await _rollBack(root, op.renames);
        message = 'Interrupted; rolled back.';
      }
      op
        ..status = OpStatus.failed
        ..error = message;
      await _append({
        'e': 'end',
        'opId': op.opId,
        'ok': false,
        'error': message,
      });
    }
  }

  String _explain(FileSystemException e, OpRecord op) {
    // Only the first letter: the label holds mod names.
    final what = op.label.isEmpty
        ? 'change the mods'
        : op.label[0].toLowerCase() + op.label.substring(1);
    if (_inUse(e)) {
      return 'Could not $what: a file in the folder is in '
          'use or protected. Close Explorer windows or tools using it and '
          'retry.';
    }
    return 'Could not $what: ${e.message}'
        '${e.osError == null ? '' : ' (${e.osError!.message.trim()})'}';
  }

  String _requireRoot(String gameId) {
    final root = _rootOf(gameId);
    if (root == null) {
      throw ModOpException('No Mods folder set for $gameId.');
    }
    return root;
  }

  String _abs(String root, String rel) => p.joinAll([root, ...rel.split('/')]);

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _append(Map<String, Object?> line) => _journal.writeAsString(
    '${jsonEncode(line)}\n',
    mode: FileMode.append,
    flush: true,
  );

  Future<void> _compact(int keep) async {
    final kept = _ops.sublist(_ops.length - keep);
    final buffer = StringBuffer();
    for (final op in kept) {
      buffer.writeln(
        jsonEncode({
          'e': 'begin',
          'opId': op.opId,
          'gameId': op.gameId,
          'label': op.label,
          'at': op.at.toUtc().toIso8601String(),
          'renames': [for (final r in op.renames) r.toJson()],
          if (op.undoes != null) 'undoes': op.undoes,
        }),
      );
      buffer.writeln(
        jsonEncode({
          'e': 'end',
          'opId': op.opId,
          'ok': op.status != OpStatus.failed,
          if (op.error != null) 'error': op.error,
        }),
      );
    }
    final tmp = File('${_journal.path}.tmp');
    await tmp.writeAsString(buffer.toString(), flush: true);
    await tmp.rename(_journal.path);
    _ops
      ..clear()
      ..addAll(kept);
  }

  static Future<List<OpRecord>> _load(File journal) async {
    if (!await journal.exists()) return [];
    final ops = <String, OpRecord>{};
    for (final line in await journal.readAsLines()) {
      if (line.trim().isEmpty) continue;
      final Map<String, Object?> j;
      try {
        j = jsonDecode(line) as Map<String, Object?>;
      } on FormatException {
        continue; // Torn last line after a crash.
      }
      final opId = j['opId'] as String?;
      if (opId == null) continue;
      if (j['e'] == 'begin') {
        ops[opId] = OpRecord(
          opId: opId,
          gameId: j['gameId']! as String,
          label: j['label']! as String,
          at: DateTime.parse(j['at']! as String).toLocal(),
          renames: [
            for (final r in j['renames']! as List)
              Rename.fromJson(r as List<Object?>),
          ],
          undoes: j['undoes'] as String?,
        );
      } else if (j['e'] == 'end') {
        final op = ops[opId];
        if (op == null) continue;
        op.status = j['ok'] == true ? OpStatus.done : OpStatus.failed;
        op.error = j['error'] as String?;
      }
    }
    final list = ops.values.toList();
    final byId = {for (final op in list) op.opId: op};
    for (final op in list) {
      if (op.isUndo && op.status == OpStatus.done) {
        byId[op.undoes]?.status = OpStatus.undone;
      }
    }
    return list;
  }
}
