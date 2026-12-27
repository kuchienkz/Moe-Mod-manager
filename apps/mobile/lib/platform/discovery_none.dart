/// No mDNS in a browser: the page comes from the PC, so its own address
/// is the PC's.
Future<List<String>> findPcOnNetwork(
  String pcId, {
  Duration wait = const Duration(seconds: 5),
}) async => const [];
