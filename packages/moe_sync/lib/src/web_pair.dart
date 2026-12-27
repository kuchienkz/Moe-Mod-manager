import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as c;
import 'package:cryptography/cryptography.dart'
    show KeyPairType, SimplePublicKey;
import 'package:cryptography/dart.dart';

import 'tokens.dart';

/// Browser pairing. Pure Dart, so it
/// works on plain-HTTP pages, where browsers turn WebCrypto off.
///
/// 1. The PC shows a link `.../web/#pair=<token>` (QR) and a 6-digit code.
///    The link's `#` part never leaves the browser.
/// 2. The browser makes an X25519 key pair and posts its public key with
///    a proof: `HMAC(pairing secret, "browser|" + deviceId + "|" + key)`,
///    where the pairing secret is the token or the code. The secret
///    itself is not sent.
/// 3. The PC checks the proof, answers with its public key and its own
///    proof over both keys. Both sides derive the device secret with HKDF
///    from the shared key, salted with the pairing secret.
///
/// A listener learns nothing that logs in later. An attacker who can
/// change traffic cannot swap keys without the pairing secret; with the
/// short code they could guess it offline, and with plain HTTP they
/// could change the page itself, so HTTPS is the remedy for hostile
/// networks.
abstract final class WebPairing {
  /// The PC's answer path.
  static const path = '/v1/web-pair';

  /// The link fragment key: `#pair=<token>`.
  static const fragmentKey = 'pair';

  /// Wrong codes allowed per pairing.
  static const maxCodeTries = 5;

  static const _info = 'moe-web-pair-v1';

  /// A new X25519 key pair: (private seed, public key), base64url.
  static Future<({List<int> seed, String publicKey})> newKeys() async {
    final r = Random.secure();
    final seed = List<int>.generate(32, (_) => r.nextInt(256));
    final pair = await const DartX25519().newKeyPairFromSeed(seed);
    final pub = await pair.extractPublicKey();
    return (seed: seed, publicKey: _b64(pub.bytes));
  }

  /// The browser's proof that it knows [pairingSecret].
  static String browserProof(
    String pairingSecret,
    String deviceId,
    String publicKey,
  ) => _mac(pairingSecret, 'browser|$deviceId|$publicKey');

  /// The PC's proof over both keys, checked by the browser.
  static String pcProof(
    String pairingSecret,
    String browserKey,
    String pcKey,
  ) => _mac(pairingSecret, 'pc|$browserKey|$pcKey');

  /// The device secret both sides derive.
  static Future<String> deviceSecret({
    required List<int> mySeed,
    required String theirPublicKey,
    required String pairingSecret,
    required String deviceId,
  }) async {
    const x = DartX25519();
    final mine = await x.newKeyPairFromSeed(mySeed);
    final shared = await x.sharedSecretKey(
      keyPair: mine,
      remotePublicKey: SimplePublicKey(
        _unb64(theirPublicKey),
        type: KeyPairType.x25519,
      ),
    );
    final key =
        await DartHkdf(
          hmac: DartHmac(const DartSha256()),
          outputLength: 32,
        ).deriveKey(
          secretKey: shared,
          nonce: utf8.encode(pairingSecret),
          info: utf8.encode('$_info|$deviceId'),
        );
    return _b64(await key.extractBytes());
  }

  /// A random 6-digit code.
  static String newCode() =>
      Random.secure().nextInt(1000000).toString().padLeft(6, '0');

  static String _mac(String key, String text) =>
      c.Hmac(c.sha256, utf8.encode(key)).convert(utf8.encode(text)).toString();

  static String _b64(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static List<int> _unb64(String s) =>
      base64Url.decode(s.padRight((s.length + 3) ~/ 4 * 4, '='));

  /// Compares proofs in constant time.
  static bool sameProof(String a, String b) => sameSecret(a, b);
}
