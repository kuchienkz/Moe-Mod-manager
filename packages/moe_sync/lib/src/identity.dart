import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';

import 'tokens.dart';

export 'tokens.dart';

/// The desktop's TLS identity: a self-signed P-256 certificate. Made once
/// and kept; the phone pins its fingerprint at pairing time, so it must
/// not change.
final class ServerIdentity {
  const ServerIdentity({required this.certPem, required this.keyPem});

  final String certPem;
  final String keyPem;

  /// Makes a new identity, valid for 20 years.
  factory ServerIdentity.generate({String name = 'Moe Mod Manager'}) {
    final pair = CryptoUtils.generateEcKeyPair();
    final priv = pair.privateKey as ECPrivateKey;
    final pub = pair.publicKey as ECPublicKey;
    final csr = X509Utils.generateEccCsrPem({'CN': name}, priv, pub);
    return ServerIdentity(
      certPem: X509Utils.generateSelfSignedCertificate(
        priv,
        csr,
        365 * 20,
        serialNumber: '${Random.secure().nextInt(1 << 31) + 1}',
      ),
      keyPem: CryptoUtils.encodeEcPrivateKeyToPem(priv),
    );
  }

  Uint8List get certDer => CryptoUtils.getBytesFromPEMString(certPem);

  String get fingerprint => certFingerprint(certDer);

  SecurityContext get securityContext => SecurityContext()
    ..useCertificateChainBytes(utf8.encode(certPem))
    ..usePrivateKeyBytes(utf8.encode(keyPem));

  Map<String, Object?> toJson() => {'cert': certPem, 'key': keyPem};

  factory ServerIdentity.fromJson(Map<String, Object?> json) => ServerIdentity(
    certPem: json['cert']! as String,
    keyPem: json['key']! as String,
  );
}

/// An [HttpClient] that trusts exactly one certificate: the one whose
/// SHA-256 is [fingerprint]. Anything else (another PC, a proxy, an
/// attacker on public Wi-Fi) is refused.
HttpClient pinnedClient(String fingerprint) => HttpClient()
  ..connectionTimeout = const Duration(seconds: 5)
  ..badCertificateCallback = (cert, host, port) =>
      sameSecret(certFingerprint(cert.der), fingerprint);
