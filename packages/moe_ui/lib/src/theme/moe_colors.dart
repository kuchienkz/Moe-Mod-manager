import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';

/// Every color the apps draw with, worked out from the user's choice.
///
/// The accent marks what is on, the main button and progress; everything
/// else is quiet. Widgets read `Theme.of(context).colorScheme` for the
/// usual roles and [MoeColors.of] for the rest, never a fixed color.
@immutable
final class MoeColors extends ThemeExtension<MoeColors> {
  const MoeColors({
    required this.brightness,
    required this.bg,
    required this.rail,
    required this.card,
    required this.raised,
    required this.line,
    required this.text,
    required this.sub,
    required this.accent,
    required this.onAccent,
    required this.track,
    required this.knob,
    required this.ok,
    required this.warn,
    required this.info,
    required this.error,
    required this.toast,
    required this.onToast,
    required this.toastLink,
  });

  /// The colors for [brightness], [tint] and [accent]. The accent is made
  /// lighter or darker when it would not stand out, and small text always
  /// keeps a contrast of 4.5:1.
  factory MoeColors.from({
    required Brightness brightness,
    BackgroundTint tint = BackgroundTint.ink,
    Color accent = const Color(0xFF000000 | ThemeChoice.defaultAccent),
  }) {
    final base = brightness == Brightness.dark ? _dark : _light;
    Color turn(Color c) => _turn(c, tint);
    final bg = turn(base.bg);
    final card = turn(base.card);
    final raised = turn(base.raised);
    // Text sits on all three; the raised one is the hardest.
    Color readable(Color c) => fit(c, raised, 4.5);
    final (shown, onShown) = _accent(accent, card, bg, brightness);
    return MoeColors(
      brightness: brightness,
      bg: bg,
      rail: turn(base.rail),
      card: card,
      raised: raised,
      line: turn(base.line),
      text: turn(base.text),
      sub: readable(turn(base.sub)),
      accent: shown,
      onAccent: onShown,
      track: turn(base.track),
      knob: base.knob,
      ok: readable(base.ok),
      warn: readable(base.warn),
      info: readable(base.info),
      error: readable(base.error),
      toast: base.toast,
      onToast: base.onToast,
      toastLink: fit(accent, base.toast, 4.5),
    );
  }

  /// The theme's colors. Without one of ours (a bare `MaterialApp` in a
  /// test), the default ones for its brightness.
  static MoeColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<MoeColors>() ??
        MoeColors.from(brightness: theme.brightness);
  }

  final Brightness brightness;

  /// The page, the navigation rail, cards, and what lies on cards
  /// (selected items, tags, empty pictures).
  final Color bg, rail, card, raised;
  final Color line;
  final Color text, sub;

  /// The game's color and what is written on it.
  final Color accent, onAccent;

  /// A switch that is off.
  final Color track, knob;

  /// Fixed meanings, whatever the accent: fine, needs a look, news
  /// (updates, links), failed.
  final Color ok, warn, info, error;

  /// Messages at the bottom, and their button.
  final Color toast, onToast, toastLink;

  /// A quiet fill in the color of [c], for notes and tags. [text] is
  /// readable on it.
  Color soft(Color c) =>
      _mix(card, c, brightness == Brightness.dark ? 0.22 : 0.16);

  static const _dark = MoeColors(
    brightness: Brightness.dark,
    bg: Color(0xFF0F172A),
    rail: Color(0xFF0B1120),
    card: Color(0xFF192134),
    raised: Color(0xFF26314C),
    line: Color(0xFF2E3A57),
    text: Color(0xFFF1F4FA),
    sub: Color(0xFFA3AEC4),
    accent: Color(0xFFEC4899),
    onAccent: Color(0xFF1F0512),
    track: Color(0xFF46536F),
    knob: Color(0xFFE3E8F3),
    ok: Color(0xFF4CC38A),
    warn: Color(0xFFFBBF24),
    info: Color(0xFF8FC1FF),
    error: Color(0xFFFF8A80),
    toast: Color(0xFFF1F4FA),
    onToast: Color(0xFF151B2C),
    toastLink: Color(0xFFA81C62),
  );

  static const _light = MoeColors(
    brightness: Brightness.light,
    bg: Color(0xFFF3F5FA),
    rail: Color(0xFFE6EAF3),
    card: Color(0xFFFFFFFF),
    raised: Color(0xFFD9DFED),
    line: Color(0xFFCBD3E3),
    text: Color(0xFF151B2C),
    sub: Color(0xFF525C75),
    accent: Color(0xFFEC4899),
    onAccent: Color(0xFF1F0512),
    track: Color(0xFF8A95AD),
    knob: Color(0xFFFFFFFF),
    ok: Color(0xFF18794E),
    warn: Color(0xFF8A5200),
    info: Color(0xFF1D5FAE),
    error: Color(0xFFB3261E),
    toast: Color(0xFF151B2C),
    onToast: Color(0xFFF1F4FA),
    toastLink: Color(0xFFF78CC0),
  );

  @override
  MoeColors copyWith({Color? accent, Color? onAccent}) => MoeColors(
    brightness: brightness,
    bg: bg,
    rail: rail,
    card: card,
    raised: raised,
    line: line,
    text: text,
    sub: sub,
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    track: track,
    knob: knob,
    ok: ok,
    warn: warn,
    info: info,
    error: error,
    toast: toast,
    onToast: onToast,
    toastLink: toastLink,
  );

  @override
  MoeColors lerp(MoeColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return MoeColors(
      brightness: t < 0.5 ? brightness : other.brightness,
      bg: l(bg, other.bg),
      rail: l(rail, other.rail),
      card: l(card, other.card),
      raised: l(raised, other.raised),
      line: l(line, other.line),
      text: l(text, other.text),
      sub: l(sub, other.sub),
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      track: l(track, other.track),
      knob: l(knob, other.knob),
      ok: l(ok, other.ok),
      warn: l(warn, other.warn),
      info: l(info, other.info),
      error: l(error, other.error),
      toast: l(toast, other.toast),
      onToast: l(onToast, other.onToast),
      toastLink: l(toastLink, other.toastLink),
    );
  }

  /// WCAG contrast between two opaque colors, 1 to 21.
  static double contrast(Color a, Color b) {
    final (x, y) = (a.computeLuminance(), b.computeLuminance());
    return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
  }

  /// [c], moved towards white or black just until it reaches [min]
  /// contrast on [on].
  static Color fit(Color c, Color on, double min) {
    final to = on.computeLuminance() > 0.35 ? _black : _white;
    var out = c;
    for (var i = 1; i <= 20 && contrast(out, on) < min; i++) {
      out = _mix(c, to, i / 20);
    }
    return out;
  }

  static const _white = Color(0xFFFFFFFF);
  static const _black = Color(0xFF000000);

  /// The accent as shown (3:1 on cards and the page) and the color to
  /// write on it (4.5:1).
  static (Color, Color) _accent(
    Color accent,
    Color card,
    Color bg,
    Brightness brightness,
  ) {
    var shown = fit(fit(accent, card, 3), bg, 3);
    Color ink() => _mix(shown, _black, 0.87);
    // Middle tones carry neither dark nor white text well: step away.
    for (
      var i = 0;
      i < 20 && contrast(_white, shown) < 4.5 && contrast(ink(), shown) < 4.5;
      i++
    ) {
      shown = _mix(
        shown,
        brightness == Brightness.dark ? _white : _black,
        0.06,
      );
    }
    return (shown, contrast(ink(), shown) >= 4.5 ? ink() : _white);
  }

  /// Rounded to what the screen shows, so contrasts are the real ones.
  static Color _mix(Color a, Color b, double t) =>
      Color(Color.lerp(a, b, t)!.toARGB32());

  static Color _turn(Color c, BackgroundTint tint) {
    final (by, keep) = switch (tint) {
      BackgroundTint.ink => (0.0, 1.0),
      BackgroundTint.graphite => (0.0, 0.14),
      BackgroundTint.plum => (62.0, 0.62),
      BackgroundTint.forest => (300.0, 0.55),
      BackgroundTint.cocoa => (162.0, 0.42),
    };
    if (tint == BackgroundTint.ink) return c;
    final hsl = HSLColor.fromColor(c);
    return Color(
      hsl
          .withHue((hsl.hue + by) % 360)
          .withSaturation(hsl.saturation * keep)
          .toColor()
          .toARGB32(),
    );
  }
}
