import 'dart:convert';
import 'dart:io';

import 'identity.dart';
import 'web_cert.dart';

/// A phone allowed to connect.
final class PairedDevice {
  const PairedDevice({
    required this.id,
    required this.name,
    required this.secret,
    required this.pairedAt,
    this.lastSeen,
    this.kind = DeviceKind.phone,
  });

  final String id;
  final String name;

  /// Shared secret for the HMAC login. Never sent again after pairing.
  final String secret;
  final DateTime pairedAt;
  final DateTime? lastSeen;

  /// The phone app, or a browser (the web remote).
  final DeviceKind kind;

  PairedDevice seenNow() => PairedDevice(
    id: id,
    name: name,
    secret: secret,
    pairedAt: pairedAt,
    lastSeen: DateTime.now(),
    kind: kind,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'secret': secret,
    'pairedAt': pairedAt.toUtc().toIso8601String(),
    if (lastSeen != null) 'lastSeen': lastSeen!.toUtc().toIso8601String(),
    if (kind != DeviceKind.phone) 'kind': kind.name,
  };

  factory PairedDevice.fromJson(Map<String, Object?> json) => PairedDevice(
    id: json['id']! as String,
    name: json['name']! as String,
    secret: json['secret']! as String,
    pairedAt: DateTime.parse(json['pairedAt']! as String).toLocal(),
    lastSeen: switch (json['lastSeen']) {
      final String s => DateTime.parse(s).toLocal(),
      _ => null,
    },
    kind: DeviceKind.values.asNameMap()[json['kind']] ?? DeviceKind.phone,
  );
}

enum DeviceKind { phone, browser }

/// What the desktop keeps for the LAN link: its id, TLS identity and the
/// paired phones. Stored as `sync.json` in the app data folder.
final class DesktopSyncConfig {
  const DesktopSyncConfig({
    required this.pcId,
    required this.identity,
    this.devices = const [],
    this.webKey,
    this.webCert,
  });

  final String pcId;
  final ServerIdentity identity;
  final List<PairedDevice> devices;

  /// The web remote link's key (`#pair=<key>`): opening the link pairs a
  /// browser. Kept until "New link". Null until the web remote is used.
  final String? webKey;

  /// The web remote's certificate in HTTPS mode, made on first use and
  /// again when the LAN addresses change ([WebCertificate.fits]).
  final WebCertificate? webCert;

  DesktopSyncConfig copyWith({
    List<PairedDevice>? devices,
    String? webKey,
    WebCertificate? webCert,
  }) => DesktopSyncConfig(
    pcId: pcId,
    identity: identity,
    devices: devices ?? this.devices,
    webKey: webKey ?? this.webKey,
    webCert: webCert ?? this.webCert,
  );

  /// Loads [file], or makes a new identity and saves it.
  static Future<DesktopSyncConfig> loadOrCreate(File file) async {
    if (await file.exists()) {
      try {
        final j = jsonDecode(await file.readAsString()) as Map<String, Object?>;
        return DesktopSyncConfig(
          pcId: j['pcId']! as String,
          identity: ServerIdentity.fromJson(
            j['identity']! as Map<String, Object?>,
          ),
          devices: [
            for (final d in (j['devices'] as List?) ?? const [])
              PairedDevice.fromJson(d as Map<String, Object?>),
          ],
          webKey: j['webKey'] as String?,
          webCert: _webCert(j['webCert']),
        );
      } on FormatException {
        // Damaged: start over below. Phones must pair again.
      } on TypeError {
        // Same.
      }
    }
    final fresh = DesktopSyncConfig(
      pcId: randomToken(12),
      identity: ServerIdentity.generate(),
    );
    await fresh.save(file);
    return fresh;
  }

  // A damaged certificate is made again; it does not cost the pairings.
  static WebCertificate? _webCert(Object? json) {
    if (json is! Map<String, Object?>) return null;
    try {
      return WebCertificate.fromJson(json);
    } on Object {
      return null;
    }
  }

  Future<void> save(File file) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'pcId': pcId,
        'identity': identity.toJson(),
        'devices': [for (final d in devices) d.toJson()],
        'webKey': ?webKey,
        'webCert': ?webCert?.toJson(),
      }),
      flush: true,
    );
    await tmp.rename(file.path);
  }
}
