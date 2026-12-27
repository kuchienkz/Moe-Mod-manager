import 'dart:convert';

import 'package:moe_protocol/moe_protocol.dart';
import 'package:test/test.dart';

void main() {
  final created = DateTime.utc(2026, 12, 11, 10);

  test('every command kind survives a JSON round trip', () {
    final commands = <Command>[
      SetModEnabled(
        cmdId: 'a',
        createdAt: created,
        baseRev: 7,
        gameId: 'zzz',
        modId: 'm1',
        enabled: true,
        force: true,
      ),
      ReloadMods(cmdId: 'b', createdAt: created, gameId: 'genshin'),
      PressModKey(
        cmdId: 'c',
        createdAt: created,
        gameId: 'zzz',
        modId: 'm1',
        section: 'KeySwap',
        reverse: true,
      ),
      ApplyProfile(
        cmdId: 'd',
        createdAt: created,
        gameId: 'zzz',
        profileId: 'p1',
      ),
      TurnAllOff(cmdId: 'e', createdAt: created, gameId: 'zzz'),
      InstallFromSource(
        cmdId: 'f',
        createdAt: created,
        gameId: 'zzz',
        sourceId: 'gamebanana',
        itemId: '534571',
        fileId: '1339957',
        title: 'Corin Noelle',
      ),
      InstallFromSource(
        cmdId: 'g',
        createdAt: created,
        gameId: 'zzz',
        sourceId: 'gamebanana',
        itemId: '534571',
        folder: 'Characters/Corin',
        newCharacter: 'Corin',
      ),
      DeleteMod(cmdId: 'h', createdAt: created, gameId: 'zzz', modId: 'm1'),
      SetCharacter(
        cmdId: 'i',
        createdAt: created,
        gameId: 'zzz',
        modId: 'm1',
        character: 'ellen',
      ),
      SetCharacter(
        cmdId: 'j',
        createdAt: created,
        gameId: 'zzz',
        modId: 'm1',
        newCharacter: 'New One',
      ),
    ];

    for (final c in commands) {
      final again = Command.fromJson(c.toJson());
      expect(again.runtimeType, c.runtimeType);
      expect(again.toJson(), c.toJson());
    }
  });

  test('only state-changing commands are deferrable', () {
    final set = SetModEnabled(
      cmdId: 'a',
      createdAt: created,
      gameId: 'zzz',
      modId: 'm1',
      enabled: false,
    );
    expect(set.deferrable, isTrue);
    expect(set.coalesceKey, 'mod.setEnabled:zzz:m1');
    expect(
      PressModKey(
        cmdId: 'b',
        createdAt: created,
        gameId: 'zzz',
        modId: 'm1',
        section: 'K',
      ).deferrable,
      isFalse,
    );
  });

  test('unknown command kind is a FormatException', () {
    expect(
      () => Command.fromJson({
        'cmdId': 'x',
        'kind': 'nope',
        'createdAt': created.toIso8601String(),
        'args': <String, Object?>{},
      }),
      throwsFormatException,
    );
  });

  test('envelope and result round trip', () {
    const e = Envelope(type: MessageType.hello, id: '1', payload: {'a': 1});
    expect(Envelope.fromJson(e.toJson()).toJson(), e.toJson());

    const r = CommandResult(
      cmdId: 'a',
      status: CommandStatus.conflict,
      message: 'changed on PC',
    );
    final again = CommandResult.fromJson(r.toJson());
    expect(again.status, CommandStatus.conflict);
    expect(again.isDone, isFalse);
    expect(again.detail, isNull);

    const failed = CommandResult(
      cmdId: 'b',
      status: CommandStatus.failed,
      message: 'File in use',
      detail: {
        'where': 'Rename',
        'stack': ['#0 main'],
      },
    );
    final back = CommandResult.fromJson(
      jsonDecode(jsonEncode(failed.toJson())) as Map<String, Object?>,
    );
    expect(back.detail?['where'], 'Rename');
    expect(back.detail?['stack'], ['#0 main']);
  });
}
