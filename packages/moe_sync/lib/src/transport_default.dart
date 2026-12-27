import 'transport.dart';

/// The transport for this platform. [fingerprint]: the PC certificate to
/// pin (ignored in a browser, which checks certificates itself).
SyncTransport defaultTransport(String fingerprint) =>
    throw UnsupportedError('No transport on this platform.');
