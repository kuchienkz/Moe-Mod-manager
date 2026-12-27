import '../mods/mod_folder_name.dart';
import 'game_character.dart';

/// Where a character's name stands in a text ([CharacterMatcher.find]).
typedef NameSpan = ({int start, int end, String id});

/// Finds character names in free text: folder names, ini file names,
/// section names (`TextureOverrideZhuYuanBody`).
///
/// Names longer than 4 letters match anywhere once case, spaces and
/// punctuation are removed (`Ju Fufu` in `JuFufuMicrobikini`). Shorter ones
/// (`Ben`, `Zhao`, `Lucy`) must be a whole word, splitting on punctuation,
/// camelCase and digits, or the whole text, so `Rina` does not match
/// `Katarina`. When one
/// match is part of a longer one (`Anby` in `Soldier0Anby`), only the
/// longer one counts. Names in Chinese, Japanese or Thai match anywhere
/// from 2 letters on.
final class CharacterMatcher {
  CharacterMatcher(Iterable<GameCharacter> characters) {
    for (final c in characters) {
      for (final n in c.allNames) {
        final key = normalize(n);
        if (key.isNotEmpty) _keys.add((key: key, id: c.id));
      }
    }
    // Longest first, so containment checks see the longer key first.
    _keys.sort((a, b) => b.key.length.compareTo(a.key.length));
  }

  final _keys = <({String key, String id})>[];

  static const _shortKey = 4;

  /// Whether [key] is too short to look for inside words. Two Chinese
  /// letters already make a name, and no spaces mark its ends.
  static bool _wholeWord(String key) =>
      key.length <= (_hasUnspaced.hasMatch(key) ? 1 : _shortKey);

  /// Character ids named in [text].
  Set<String> match(String text) {
    final flat = normalize(text);
    if (flat.isEmpty) return const {};
    final words = splitWords(text).toSet();

    final found = <({String key, String id})>[];
    for (final k in _keys) {
      final hit = _wholeWord(k.key)
          ? words.contains(k.key) || flat == k.key
          : flat.contains(k.key);
      if (!hit) continue;
      // Skip if a longer match of another character already covers it.
      if (found.any((f) => f.id != k.id && f.key.contains(k.key))) continue;
      found.add(k);
    }
    return {for (final f in found) f.id};
  }

  late final _byKey = {for (final k in _keys) k.key: k.id};
  static final _word = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);

  /// Where names stand in [text], to show them differently. Stricter than
  /// [match]: a name is made of whole words (`Ju Fufu` in
  /// `JuFufuMicrobikini`, not `Nicole` in `Nicolette`) and starts with a
  /// capital, because some are also plain words (`seed`, `wise`). The
  /// character [known] to be meant is found in lower case too.
  List<NameSpan> find(String text, {String? known}) {
    if (_keys.isEmpty) return const [];
    final cuts = {
      for (final seam in _seams)
        for (final m in seam.allMatches(text)) m.end,
    };
    final words = <({int start, int end, String key})>[];
    for (final m in _word.allMatches(text)) {
      var start = m.start;
      for (var i = m.start + 1; i <= m.end; i++) {
        if (i < m.end && !cuts.contains(i)) continue;
        words.add((
          start: start,
          end: i,
          key: normalize(text.substring(start, i)),
        ));
        start = i;
      }
    }

    final longest = _keys.first.key.length;
    final found = <NameSpan>[];
    for (var i = 0; i < words.length; i++) {
      final first = text.substring(words[i].start, words[i].start + 1);
      final lower = first != first.toUpperCase();
      var key = '';
      NameSpan? best;
      var last = i;
      for (var j = i; j < words.length; j++) {
        key += words[j].key;
        if (key.length > longest) break;
        final id = _byKey[key];
        if (id == null || (lower && id != known)) continue;
        best = (start: words[i].start, end: words[j].end, id: id);
        last = j;
      }
      if (best != null) {
        found.add(best);
        i = last;
      }
    }
    return found;
  }

  /// The character whose folder [path] is (`Characters/Ellen/Summer` ->
  /// `ellen`): the innermost folder that names exactly one.
  String? folderCharacter(String path) {
    for (final seg in path.split('/').reversed) {
      final hit = match(ModFolderName.enabledName(seg));
      if (hit.length == 1) return hit.single;
    }
    return null;
  }

  /// Letters of scripts written without spaces between words.
  static const _unspaced =
      r'\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}'
      r'\p{Script=Thai}';
  static final _hasUnspaced = RegExp('[$_unspaced]', unicode: true);
  static final _notName = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

  /// Places where one word ends and the next begins without a separator.
  static final _seams = [
    for (final (before, after) in [
      (r'\p{Ll}', r'\p{Lu}'),
      (r'\p{Lu}', r'\p{Lu}\p{Ll}'),
      (r'\p{L}', r'\p{N}'),
      (r'\p{N}', r'\p{L}'),
      ('[$_unspaced]', r'\p{Script=Latin}'),
      (r'\p{Script=Latin}', '[$_unspaced]'),
    ])
      RegExp('($before)(?=$after)', unicode: true),
  ];

  /// Lower-case letters (of any script) and digits only.
  static String normalize(String s) => s.toLowerCase().replaceAll(_notName, '');

  /// Lower-case words, split on anything but letters and digits, camelCase,
  /// letter/digit boundaries and between Latin and e.g. Chinese letters:
  /// `ZhaoMicrobikini_v2` -> zhao, microbikini, v, 2.
  static List<String> splitWords(String s) {
    var spaced = s;
    for (final seam in _seams) {
      spaced = spaced.replaceAllMapped(seam, (m) => '${m[1]} ');
    }
    return [
      for (final w in spaced.toLowerCase().split(_notName))
        if (w.isNotEmpty) w,
    ];
  }
}
