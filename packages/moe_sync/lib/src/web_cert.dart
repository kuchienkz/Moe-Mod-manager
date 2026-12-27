import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';

import 'tokens.dart';

/// The web remote's own TLS certificate (HTTPS mode): self-signed P-256,
/// with this PC's LAN addresses as IP names (SANs), so a browser that
/// accepts it once sees an address that matches. The phones keep the
/// pinned certificate of [ServerIdentity] on their own port.
///
/// Browsers still warn the first time: nobody vouches for a self-signed
/// certificate. It is made again when an address is missing from it or it
/// is close to expiry, and then the browser warns again.
///
/// Apple's rules for TLS server certificates apply even to one the user
/// accepts: an `extendedKeyUsage` of serverAuth, IP or DNS names in the
/// SAN, and at most 825 days of validity.
final class WebCertificate {
  const WebCertificate({
    required this.certPem,
    required this.keyPem,
    required this.ips,
    required this.notAfter,
  });

  final String certPem;
  final String keyPem;

  /// The IPv4 addresses in the certificate.
  final List<String> ips;
  final DateTime notAfter;

  /// Days of validity (under Apple's 825).
  static const validDays = 800;

  /// Made again this long before it expires.
  static const renewBefore = Duration(days: 30);

  static const _name = 'Moe Mod Manager (web remote)';

  /// Makes a certificate for [ips] (IPv4) plus `localhost`.
  factory WebCertificate.generate(List<String> ips, {DateTime? now}) {
    final at = (now ?? DateTime.now()).toUtc();
    final notBefore = at.subtract(const Duration(days: 1));
    final notAfter = at.add(const Duration(days: validDays));
    final pair = CryptoUtils.generateEcKeyPair();
    final priv = pair.privateKey as ECPrivateKey;
    final pub = pair.publicKey as ECPublicKey;
    final spki = CryptoUtils.getBytesFromPEMString(
      CryptoUtils.encodeEcPublicKeyToPem(pub),
    );
    final addresses = {
      for (final ip in ips)
        if (InternetAddress.tryParse(ip)?.type == InternetAddressType.IPv4) ip,
    }.toList();

    final r = Random.secure();
    final serial = [for (var i = 0; i < 16; i++) r.nextInt(256)];
    serial[0] = (serial[0] & 0x7f) | 0x01; // Positive, no leading zero.

    final name = _seq([
      _set([
        _seq([_oid('2.5.4.3'), _tlv(0x0c, utf8.encode(_name))]),
      ]),
    ]);
    final sigAlg = _seq([_oid('1.2.840.10045.4.3.2')]); // ecdsa-with-SHA256
    final tbs = _seq([
      _tlv(0xa0, _int([2])), // v3
      _int(serial),
      sigAlg,
      name,
      _seq([_utcTime(notBefore), _utcTime(notAfter)]),
      name,
      spki,
      _tlv(
        0xa3,
        _seq([
          // subjectAltName
          _ext(
            '2.5.29.17',
            _seq([
              _tlv(0x82, ascii.encode('localhost')),
              for (final ip in addresses)
                _tlv(0x87, InternetAddress(ip).rawAddress),
            ]),
          ),
          // basicConstraints: not a CA (critical)
          _ext('2.5.29.19', _seq([]), critical: true),
          // keyUsage: digitalSignature (critical)
          _ext('2.5.29.15', _tlv(0x03, [0x07, 0x80]), critical: true),
          // extendedKeyUsage: serverAuth
          _ext('2.5.29.37', _seq([_oid('1.3.6.1.5.5.7.3.1')])),
        ]),
      ),
    ]);
    final sig = base64.decode(
      CryptoUtils.ecSignatureToBase64(
        CryptoUtils.ecSign(priv, tbs, algorithmName: 'SHA-256/ECDSA'),
      ),
    );
    final der = _seq([
      tbs,
      sigAlg,
      _tlv(0x03, [0, ...sig]),
    ]);
    return WebCertificate(
      certPem: _pem('CERTIFICATE', der),
      keyPem: CryptoUtils.encodeEcPrivateKeyToPem(priv),
      ips: addresses,
      notAfter: notAfter,
    );
  }

  /// Whether this certificate still serves [lanIps] at [now]: every
  /// address in it, and not close to expiry.
  bool fits(Iterable<String> lanIps, {DateTime? now}) =>
      lanIps.every(ips.contains) &&
      (now ?? DateTime.now()).toUtc().isBefore(notAfter.subtract(renewBefore));

  Uint8List get certDer => CryptoUtils.getBytesFromPEMString(certPem);

  /// SHA-256 of the certificate, hex: what a browser shows in its details.
  String get fingerprint => certFingerprint(certDer);

  SecurityContext get securityContext => SecurityContext()
    ..useCertificateChainBytes(utf8.encode(certPem))
    ..usePrivateKeyBytes(utf8.encode(keyPem));

  Map<String, Object?> toJson() => {
    'cert': certPem,
    'key': keyPem,
    'ips': ips,
    'notAfter': notAfter.toUtc().toIso8601String(),
  };

  factory WebCertificate.fromJson(Map<String, Object?> json) => WebCertificate(
    certPem: json['cert']! as String,
    keyPem: json['key']! as String,
    ips: [...(json['ips']! as List).cast<String>()],
    notAfter: DateTime.parse(json['notAfter']! as String),
  );

  // --- DER --------------------------------------------------------------

  static Uint8List _tlv(int tag, List<int> value) {
    final n = value.length;
    final len = n < 0x80
        ? [n]
        : n < 0x100
        ? [0x81, n]
        : n < 0x10000
        ? [0x82, n >> 8, n & 0xff]
        : [0x83, n >> 16, (n >> 8) & 0xff, n & 0xff];
    return Uint8List.fromList([tag, ...len, ...value]);
  }

  static Uint8List _seq(List<List<int>> items) =>
      _tlv(0x30, [for (final i in items) ...i]);

  static Uint8List _set(List<List<int>> items) =>
      _tlv(0x31, [for (final i in items) ...i]);

  static Uint8List _int(List<int> bigEndian) => _tlv(0x02, bigEndian);

  static Uint8List _oid(String dotted) {
    final arcs = dotted.split('.').map(int.parse).toList();
    final out = <int>[arcs[0] * 40 + arcs[1]];
    for (final arc in arcs.skip(2)) {
      final bytes = <int>[arc & 0x7f];
      for (var v = arc >> 7; v > 0; v >>= 7) {
        bytes.insert(0, (v & 0x7f) | 0x80);
      }
      out.addAll(bytes);
    }
    return _tlv(0x06, out);
  }

  static Uint8List _utcTime(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    final u = t.toUtc();
    return _tlv(
      0x17,
      ascii.encode(
        '${two(u.year % 100)}${two(u.month)}${two(u.day)}'
        '${two(u.hour)}${two(u.minute)}${two(u.second)}Z',
      ),
    );
  }

  static Uint8List _ext(String oid, List<int> value, {bool critical = false}) =>
      _seq([
        _oid(oid),
        if (critical) _tlv(0x01, [0xff]),
        _tlv(0x04, value),
      ]);

  static String _pem(String label, List<int> der) {
    final b64 = base64.encode(der);
    final lines = [
      for (var i = 0; i < b64.length; i += 64)
        b64.substring(i, min(i + 64, b64.length)),
    ];
    return '-----BEGIN $label-----\n${lines.join('\n')}\n-----END $label-----\n';
  }
}
