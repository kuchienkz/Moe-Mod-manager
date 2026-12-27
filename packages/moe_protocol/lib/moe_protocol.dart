/// Desktop <-> mobile sync protocol. Transport-agnostic: the same messages
/// travel over LAN WebSocket now and could travel over a relay later.
library;

export 'src/attention.dart';
export 'src/command_result.dart';
export 'src/commands.dart';
export 'src/downloads.dart';
export 'src/envelope.dart';
export 'src/library_state.dart';
export 'src/pairing.dart';
