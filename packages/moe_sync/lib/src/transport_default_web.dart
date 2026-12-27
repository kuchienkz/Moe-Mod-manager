import 'transport.dart';
import 'transport_web.dart';

SyncTransport defaultTransport(String fingerprint) => BrowserTransport();
