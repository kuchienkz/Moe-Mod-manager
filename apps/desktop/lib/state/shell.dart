import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The pages of the window.
enum PcPage {
  mods,
  find,
  downloads,
  settings,

  /// Conflicts, waiting installs, updates and duplicates. Opens from
  /// [mods].
  attention,

  /// Pairing and the phone server. Opens from [settings], as does [tools].
  phone,

  /// Checks for the in-game notice and key presses.
  tools;

  /// The entry of the rail it belongs to.
  PcPage get root => switch (this) {
    attention => mods,
    phone || tools => settings,
    _ => this,
  };

  /// It shows one game's things.
  bool get perGame => switch (this) {
    mods || find || downloads || attention => true,
    settings || phone || tools => false,
  };
}

/// The page on screen.
final pcPageProvider = NotifierProvider<PcPageController, PcPage>(
  PcPageController.new,
);

class PcPageController extends Notifier<PcPage> {
  @override
  PcPage build() => PcPage.mods;

  void show(PcPage page) => state = page;
}
