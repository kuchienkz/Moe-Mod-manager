import 'package:moe_sync/client.dart';

/// No pretend PC in a browser: the web remote is served by a real PC.
final class DemoPc {
  DemoPc._();

  PairedPc get pc => throw UnsupportedError('No demo in a browser.');

  static Future<DemoPc> start({Object? pictures}) =>
      throw UnsupportedError('No demo in a browser.');

  Future<void> stop() async {}
}
