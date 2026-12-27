import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

final _random = Random.secure();

/// [length] random bytes, URL-safe base64 without padding.
String randomToken([int length = 32]) => base64Url
    .encode(List.generate(length, (_) => _random.nextInt(256)))
    .replaceAll('=', '');

/// `HMAC-SHA256(secret, nonce)`, hex. The phone's answer to a challenge.
String answerChallenge(String secret, String nonce) =>
    Hmac(sha256, utf8.encode(secret)).convert(utf8.encode(nonce)).toString();

/// Compares in constant time, so timing does not leak how much matched.
bool sameSecret(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

/// Lower-case hex SHA-256 of a DER certificate: what the phone pins.
String certFingerprint(List<int> der) => sha256.convert(der).toString();
