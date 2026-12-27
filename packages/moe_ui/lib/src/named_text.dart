import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';

import 'theme/moe_colors.dart';

/// The characters whose names stand out in every [NamedText] below: those
/// of the game on screen. Each app puts one above its pages.
class CharacterNames extends InheritedWidget {
  CharacterNames({super.key, required this.characters, required super.child});

  final List<GameCharacter> characters;

  /// Built once, on the first text that needs it.
  late final CharacterMatcher _matcher = CharacterMatcher(characters);

  static CharacterMatcher? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CharacterNames>()?._matcher;

  @override
  bool updateShouldNotify(CharacterNames old) =>
      !identical(old.characters, characters);
}

/// A [Text] with the character names in it in bold. Use it for any text
/// that can hold one: mod names, folders, messages.
class NamedText extends StatelessWidget {
  const NamedText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.characterId,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  /// The character this text is about, if known: found in lower case too
  /// (`ellen_bikini`).
  final String? characterId;

  @override
  Widget build(BuildContext context) {
    final names =
        CharacterNames._of(context)?.find(text, known: characterId) ??
        const <NameSpan>[];
    if (names.isEmpty) {
      return Text(text, style: style, maxLines: maxLines, overflow: overflow);
    }
    // In quiet text a name also gets the main text color.
    final c = MoeColors.of(context);
    final quiet =
        (style?.color ?? DefaultTextStyle.of(context).style.color) == c.sub;
    final bold = TextStyle(
      fontWeight: FontWeight.w700,
      color: quiet ? c.text : null,
    );
    var at = 0;
    return Text.rich(
      TextSpan(
        children: [
          for (final n in names) ...[
            if (n.start > at) TextSpan(text: text.substring(at, n.start)),
            TextSpan(text: text.substring(n.start, at = n.end), style: bold),
          ],
          if (at < text.length) TextSpan(text: text.substring(at)),
        ],
      ),
      style: style,
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}
