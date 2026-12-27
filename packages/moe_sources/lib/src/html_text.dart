/// Turns a source's HTML description into plain text: line breaks for
/// block ends, bullets for list items, entities decoded, tags dropped.
String htmlToText(String html) {
  var s = html
      .replaceAll(
        RegExp(
          r'<\s*(script|style)[^>]*>.*?<\s*/\s*\1\s*>',
          caseSensitive: false,
          dotAll: true,
        ),
        '',
      )
      .replaceAll(RegExp(r'<\s*br\s*/?\s*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<\s*li[^>]*>', caseSensitive: false), '\n• ')
      .replaceAll(
        RegExp(
          r'<\s*/?\s*(p|div|ul|ol|h[1-6]|blockquote|tr)(\s[^>]*)?>',
          caseSensitive: false,
        ),
        '\n',
      )
      .replaceAll(RegExp(r'<[^>]*>'), '');
  s = _decodeEntities(s);
  s = s
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'[ \t ]+'), ' ').trim())
      .join('\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return s.trim();
}

const _named = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
  'hellip': '…',
  'mdash': '—',
  'ndash': '–',
  'rsquo': '’',
  'lsquo': '‘',
  'rdquo': '”',
  'ldquo': '“',
};

String _decodeEntities(String s) =>
    s.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);'), (m) {
      final e = m[1]!;
      if (e.startsWith('#x') || e.startsWith('#X')) {
        final n = int.tryParse(e.substring(2), radix: 16);
        return n == null || n > 0x10ffff ? m[0]! : String.fromCharCode(n);
      }
      if (e.startsWith('#')) {
        final n = int.tryParse(e.substring(1));
        return n == null || n > 0x10ffff ? m[0]! : String.fromCharCode(n);
      }
      return _named[e.toLowerCase()] ?? m[0]!;
    });
