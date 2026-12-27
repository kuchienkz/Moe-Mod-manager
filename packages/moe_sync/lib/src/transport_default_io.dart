import 'transport.dart';
import 'transport_io.dart';

SyncTransport defaultTransport(String fingerprint) => IoTransport(fingerprint);
