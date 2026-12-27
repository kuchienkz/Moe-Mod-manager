/// What the desktop's pairing QR code holds:
/// `moe://pair?h=<ip>,<ip>&p=<port>&fp=<sha256 of cert>&t=<token>&id=<pcId>&n=<pc name>`.
///
/// [hosts] lists every LAN address of the PC; the phone tries each. The
/// token is single-use and expires after a few minutes.
final class PairingLink {
  const PairingLink({
    required this.hosts,
    required this.port,
    required this.fingerprint,
    required this.token,
    required this.pcId,
    required this.pcName,
  });

  final List<String> hosts;
  final int port;

  /// Lower-case hex SHA-256 of the desktop's TLS certificate (DER).
  final String fingerprint;
  final String token;
  final String pcId;
  final String pcName;

  Uri toUri() => Uri(
    scheme: 'moe',
    host: 'pair',
    queryParameters: {
      'h': hosts.join(','),
      'p': '$port',
      'fp': fingerprint,
      't': token,
      'id': pcId,
      'n': pcName,
    },
  );

  @override
  String toString() => toUri().toString();

  /// Null if [text] is not a pairing link.
  static PairingLink? tryParse(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null || uri.scheme != 'moe' || uri.host != 'pair') return null;
    final q = uri.queryParameters;
    final hosts = [
      for (final h in (q['h'] ?? '').split(','))
        if (h.trim().isNotEmpty) h.trim(),
    ];
    final port = int.tryParse(q['p'] ?? '');
    final fp = q['fp'];
    final token = q['t'];
    final id = q['id'];
    if (hosts.isEmpty ||
        port == null ||
        fp == null ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(fp) ||
        token == null ||
        token.isEmpty ||
        id == null ||
        id.isEmpty) {
      return null;
    }
    return PairingLink(
      hosts: hosts,
      port: port,
      fingerprint: fp,
      token: token,
      pcId: id,
      pcName: q['n'] ?? 'PC',
    );
  }
}
