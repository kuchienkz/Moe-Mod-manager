/// The client side of the LAN link, for the phone app and the web remote.
/// No `dart:io` at runtime in a browser: the transport is picked per
/// platform ([SyncTransport]).
library;

export 'src/sync_client.dart';
export 'src/tokens.dart';
export 'src/transport.dart';
export 'src/web_pair.dart';
