/// LAN link between the Moe Mod Manager desktop and phone: TLS identity,
/// pairing, the desktop server and the phone client. Uses dart:io.
library;

export 'src/desktop_config.dart';
export 'client.dart';
export 'src/identity.dart' show ServerIdentity, pinnedClient;
export 'src/transport_io.dart';
export 'src/sync_server.dart';
export 'src/web_cert.dart';
export 'src/web_files.dart';
