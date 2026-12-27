import 'package:moe_core/moe_core.dart';

import '../library_mod.dart';
import 'install_safety.dart';
import 'installer.dart';

/// What to do with a prepared install nobody watches (sent from the
/// phone).
sealed class RemoteDecision {
  const RemoteDecision();
}

final class RemoteGo extends RemoteDecision {
  const RemoteGo(this.choice);
  final InstallChoice choice;
}

final class RemoteWait extends RemoteDecision {
  const RemoteWait(this.reason);
  final String reason;
}

/// Nothing to install: the very same files are there already.
final class RemoteSkip extends RemoteDecision {
  const RemoteSkip(this.reason, {this.linkTo});
  final String reason;

  /// The copy already installed, to link to the page.
  final LibraryMod? linkTo;
}

/// Safe choices for an install nobody watches. Replaces only a mod from the
/// same page; never takes risky files; a taken name gets a number. With
/// [careful], anything a person should look at makes it wait instead.
/// [folder] (from the phone) is where a new mod goes instead of the
/// suggested folder; an update stays where the mod it replaces is.
/// A new mod goes in off: turning it on is the user's call (it may clash
/// with the mod now on); an update keeps the state of the one it replaces.
RemoteDecision decideRemoteInstall({
  required InstallPlan plan,
  required String title,
  required SourceLink link,
  required List<LibraryMod> library,
  required bool careful,
  String? folder,
}) {
  final replace = plan.replacesSameSource ? plan.replaces : null;
  if (plan.copyOf.isNotEmpty && replace == null) {
    final have = plan.copyOf.first;
    return RemoteSkip('Already installed as ${have.name}.', linkTo: have);
  }
  if (careful) {
    if (plan.riskyFiles.isNotEmpty) {
      return RemoteWait(
        'It has ${plan.riskyFiles.length} file(s) that can run programs. '
        'Decide at the PC.',
      );
    }
    if (plan.unusualRunLines.isNotEmpty) {
      return const RemoteWait('It has unusual "run =" lines. Look at the PC.');
    }
    if (plan.replaces != null && replace == null) {
      return RemoteWait(
        'It may be another version of ${plan.replaces!.name}. Decide at the PC.',
      );
    }
  }

  final parent = replace == null && folder != null
      ? folder
      : plan.suggestedParent;
  var name = InstallSafety.folderName(title);
  final taken = {
    for (final m in library)
      if ((m.groupRelativePath ?? '') == parent && m.id != replace?.id)
        m.name.toLowerCase(),
  };
  if (taken.contains(name.toLowerCase())) {
    if (careful) {
      return RemoteWait(
        'A mod named $name is already there. Decide at the PC.',
      );
    }
    var n = 2;
    while (taken.contains('$name ($n)'.toLowerCase())) {
      n++;
    }
    name = '$name ($n)';
  }
  return RemoteGo(
    InstallChoice(
      name: name,
      parent: parent,
      replace: replace != null,
      enabled: replace?.enabled ?? false,
      source: link,
    ),
  );
}
